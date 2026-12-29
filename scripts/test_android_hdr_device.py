#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise one explicit Android display path with a local P7/P8 clip.

Requires the normal debug and androidTest APKs on a connected device.
The app's report is evidence about codec selection, not panel signalling.
"""
import argparse
import json
from pathlib import Path
import secrets
import shlex
import subprocess
import sys

TEST = "com.edde746.plezy.exoplayer.HdrDisplayDeviceTest#qualify"
APP = "org.snapetech.pleazyng"
# Android ColorInfo transfer codes, independent of the Dolby profile level.
BASE = {(7, 6): 6, (8, 1): 6, (8, 2): 3, (8, 4): 7}


def validate_pictures(lines, packets, transfer, meter):
    """Inspect the decoded transfer, including a DVB alternative transfer SEI."""
    trc = {6: "smpte2084", 7: "arib-std-b67", 3: "bt709"}[transfer]
    required = {
        "pix_fmt=yuv420p10le", "color_range=tv", "color_transfer=" + trc,
        "color_space=" + ("bt709" if transfer == 3 else "bt2020nc"),
        "color_primaries=" + ("bt709" if transfer == 3 else "bt2020"),
    }
    count = 0
    for line in lines:
        if not line.startswith("frame|"):
            continue
        count += 1
        if not required.issubset(line.strip().split("|")):
            raise ValueError(f"picture {count} does not decode as limited Main 10 {trc}")
        if any(line.count("side_data_type=Dolby Vision " + name) != 1 for name in ("RPU Data", "Metadata")):
            raise ValueError(f"picture {count} requires exactly one RPU and valid parsed metadata")
        if meter and ("SMPTE2094-40" in line or "HDR10+" in line):
            raise ValueError("the generation trial requires a base without authored HDR10+")
    if count != packets:
        raise ValueError(f"decoded {count} pictures for {packets} packets")


def describe(path, meter=False):
    if path.suffix.lower() not in {".mp4", ".mkv"}:
        raise ValueError("expected an MP4 or Matroska clip")
    raw = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v", "-count_packets",
                                   "-show_streams", "-of", "json", str(path.resolve())])
    stream, = json.loads(raw)["streams"]
    config, = [s for s in stream.get("side_data_list", []) if "dv_profile" in s]
    profile, compat = config["dv_profile"], config["dv_bl_signal_compatibility_id"]
    transfer = BASE.get((profile, compat))
    if (stream.get("codec_name") != "hevc" or transfer is None or config.get("bl_present_flag") != 1
            or config.get("rpu_present_flag") != 1 or config.get("el_present_flag") != int(profile == 7)):
        raise ValueError("expected single-track P7 with EL or compatible P8 with RPU and base")
    packets = int(stream["nb_read_packets"])
    if packets <= 0:
        raise ValueError("empty clip")
    # Stream the frame records so a long soak does not accumulate a
    # second copy of every picture's metadata in the host process.
    command = ["ffprobe", "-v", "error", "-err_detect", "crccheck+explode", "-threads", "1",
               "-select_streams", "v:0", "-show_entries",
               "frame=pix_fmt,color_transfer,color_space,color_primaries,color_range:frame_side_data=side_data_type",
               "-of", "compact", str(path.resolve())]
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as process:
        try:
            validate_pictures(process.stdout, packets, transfer, meter)
        except BaseException:
            process.kill()
            raise
        if process.wait():
            raise ValueError("failed decoding the test clip")
    return dict(profile=profile, compatibility=compat, transfer=transfer, packets=packets,
                width=stream["width"], height=stream["height"])


def issues(clip, route, report):
    """Keep a fallback or a dropped picture from passing a stricter trial."""
    failed = []

    def expect(condition, message):
        if not condition:
            failed.append(message)

    count = clip["packets"]
    expect(report.get("route") == route and report.get("ended") is True and not report.get("error"), "playback")
    expect(report.get("sourceProfile") == clip["profile"], "source profile")
    expect(all(report.get(k) == clip[k] for k in ("width", "height")), "resolution")
    expect(bool(report.get("decoder")) and report.get("firstFrameMs", -1) >= 0, "first picture")
    expect(report.get("queued") == count and report.get("rendered") == count, "picture count")
    expect(report.get("dropped") == 0 and report.get("stalls") == 0, "drops or rebuffering")
    if route in ("base", "plus"):
        expect(report.get("mime") == "video/hevc" and report.get("transfer") == clip["transfer"], "base transfer")
        expect(report.get("removedRpu") == count, "RPU removal")
        if clip["profile"] == 7:
            expect(report.get("removedEl", 0) > 0, "EL removal")
        if route == "plus":
            expect(clip["transfer"] == 6 and report.get("generated") == count, "HDR10+ coverage")
            expect(report.get("budgetTrips") == 0, "processing budget")
            expect(report.get("decoderSupportsPlus") is True, "decoder HDR10+ capability")
            expect(4 in report.get("displayTypes", []), "display HDR10+ capability")
        else:
            expect(report.get("generated") == 0, "unexpected dynamic metadata generation")
    else:
        expect(report.get("mime") == "video/dolby-vision" and report.get("decoderSupportsDv") is True,
               "selected Dolby decoder")
        expect(report.get("displayDv") is True, "display Dolby capability")
        if route == "dv81":
            expect(clip["profile"] == 7 and report.get("convertedRpu") == count and report.get("rpuErrors") == 0
                   and report.get("removedEl", 0) > 0,
                   "P7 to 8.1 conversion")
        else:
            expect(report.get("removedRpu") == report.get("convertedRpu") == report.get("removedEl") == 0,
                   "native stream changed")
    return failed


def run(args, clip):
    adb = [args.adb] + (["-s", args.serial] if args.serial else [])
    package = APP + (".dvfel" if args.dvfel else "")
    name = "dvtest-" + secrets.token_hex(8) + args.clip.suffix.lower()
    cache = "cache/" + name
    # Only the random, app-private file is sent to the device or removed.
    # The local filename and media tags are absent from the result.
    shell = adb + ["shell", "-T"]
    try:
        with args.clip.open("rb") as data:
            cmd = shlex.join(["run-as", package, "sh", "-c", "mkdir -p cache && cat > " + cache])
            subprocess.run(shell + [cmd], stdin=data, check=True, timeout=300)
        call = ["am", "instrument", "-w", "-r", "-e", "class", TEST, "-e", "hdrRoute", args.route,
                "-e", "hdrTimeout", str(args.timeout), "-e", "hdrFixture", name,
                package + ".test/androidx.test.runner.AndroidJUnitRunner"]
        result = subprocess.run(shell + [shlex.join(call)], check=True, text=True,
                                stdout=subprocess.PIPE, timeout=args.timeout + 60)
    finally:
        subprocess.run(shell + [shlex.join(["run-as", package, "rm", "-f", cache])], check=True, timeout=30)
    prefix = "INSTRUMENTATION_STATUS: hdrReport="
    reports = [json.loads(line[len(prefix):]) for line in result.stdout.splitlines() if line.startswith(prefix)]
    if len(reports) != 1:
        raise RuntimeError("no unique instrumented result\n" + result.stdout[-1800:])
    report, = reports
    failed = issues(clip, args.route, report)
    if "INSTRUMENTATION_CODE: -1" not in result.stdout or "FAILURES!!!" in result.stdout:
        failed.append("instrumentation")
    print(json.dumps({"clip": clip, "player": report, "failed": failed, "physicalSignal": "unverified"}, indent=2))
    return int(bool(failed))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip", type=Path)
    parser.add_argument("--route", choices=("native", "dv81", "base", "plus"), required=True)
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--serial")
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--dvfel", action="store_true", help="use the separately installed .dvfel debug package")
    parser.add_argument("--inspect", action="store_true", help="inspect clip locally without contacting a device")
    args = parser.parse_args()
    if not 10 <= args.timeout <= 3600:
        parser.error("timeout must be 10 to 3600 seconds")
    clip = describe(args.clip, args.route == "plus")
    if args.route == "dv81" and clip["profile"] != 7:
        parser.error("the 8.1 conversion requires Profile 7 input")
    if args.route == "plus" and clip["transfer"] != 6:
        parser.error("the HDR10+ meter requires a PQ base")
    if args.inspect:
        print(json.dumps(clip))
        return 0
    return run(args, clip)


if __name__ == "__main__":
    sys.exit(main())
