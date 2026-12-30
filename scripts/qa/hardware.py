#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build, serve or check a Pleazyng hardware test kit. No account required."""
import argparse
import hashlib
import http.server
import json
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
# Run each route independently. A negative capability check is a useful result,
# but can never qualify the feature as working.
CASES = {
    "startup": "Cold start, controller/remote navigation, settings persistence and suspend/resume",
    "account": "Pair, relaunch, switch profiles, unlink and verify credentials removed",
    "library": "Plex, Jellyfin and Emby where supported. Search, Watchlist, watched, resume and server choice",
    "av": "Play sync.mp4, seek and pause repeatedly. Log first picture/audio delay and A/V offset",
    "tracks": "Switch audio and caption tracks, toggle subtitles, seek and check sync",
    "network": "Open a direct URL, interrupt networking, reconnect and replay",
    "stream": "Open channels.m3u, switch channels, play HLS and check audio",
    "read": "Open pages.cbz and text.txt, turn pages, close, reopen and verify position",
    "feeds": "Open feed.xml, play the enclosure, seek and resume",
    "multiview": "Add four feeds, change audio focus and layout, remove and re-add a tile",
    "main10": "Play pq.mp4, check 4K24 timing, black and white steps and expected HDR or SDR output",
    "p5": "Profile 5 conversion or safe refusal. Check for green/purple output",
    "p7mel": "Profile 7 MEL, confirm metadata path and compatible base fallback",
    "p7fel": "Profile 7 FEL, verify matched enhancement pictures and difference from base after seek",
    "p81": "Profile 8.1, confirm mapping or HDR10 base",
    "p84": "Profile 8.4, confirm HLG handling or safe fallback",
    "hdr10plus": "Confirm dynamic metadata on receiver or record fallback format",
    "display": "Record receiver mode before, during and after playback and on Back",
    "sustained": "Run representative 4K material for 30 min, record drops, timing, memory and thermal behavior",
}
FEATURES = {
    "watchTogether": "Host, join, reject mismatches, pause, seek, disconnect, rejoin and leave",
    "motionSynthesis": "Toggle smoothing on 24 fps SDR. Check output rate, dropped frames and fallback",
    "localIptvRecording": "Start and stop a TS capture, replay, interrupt network and handle full storage",
    "unattendedDvr": "Schedule on the server, leave the app, verify recording, then cancel another timer",
    "downloads": "Download, interrupt, resume, go offline, play and remove",
    "moonlight": "Launch a Moonlight session. Test picture, gamepad, audio, reconnect and exit",
    "steamRemotePlay": "Launch a Steam session. Test picture, gamepad, audio, reconnect and exit",
    "nativeDolbyVisionHdmi": "Verify actual DV playback with external HDMI capture and matching content",
}
TYPES = {".mkv": "video/x-matroska", ".mp4": "video/mp4", ".ts": "video/mp2t", ".m3u8": "application/vnd.apple.mpegurl",
         ".m3u": "audio/x-mpegurl", ".xml": "application/rss+xml", ".m4a": "audio/mp4",
         ".txt": "text/plain", ".cbz": "application/vnd.comicbook+zip", ".srt": "text/plain"}


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def digest(file):
    with file.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def ffmpeg(directory, *args):
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", *args], cwd=directory, check=True)


def media(folder):
    folder.mkdir()
    # White flash and a short tone at each integer second.
    tone = ["-f", "lavfi", "-i", r"sine=frequency=880:sample_rate=48000:duration=12,volume='if(lt(mod(t,1),0.1),0.5,0)':eval=frame"]
    source = "testsrc2=size=1280x720:rate=24:duration=12,drawbox=color=white:t=fill:enable='lt(mod(t,1),0.1)'"
    ffmpeg(folder, "-f", "lavfi", "-i", source, *tone, "-c:v", "libx264", "-preset", "veryfast",
           "-x264-params", "colorprim=bt709:transfer=bt709:colormatrix=bt709", "-g", "48", "-sc_threshold", "0", "-pix_fmt", "yuv420p", "-color_primaries", "bt709",
           "-color_trc", "bt709", "-colorspace", "bt709", "-c:a", "aac", "-ac", "2",
           "-movflags", "+faststart", "sync.mp4")
    (folder / "sync.srt").write_text("1\n00:00:01,000 --> 00:00:03,000\nOne second\n\n"
                                    "2\n00:00:06,000 --> 00:00:08,000\nSix seconds\n", encoding="utf-8")
    ffmpeg(folder, "-i", "sync.mp4", "-i", "sync.srt", "-map", "0:v", "-map", "0:a", "-map", "0:a",
           "-map", "1:s", "-c", "copy", "-c:a:1", "aac", "-filter:a:1", "volume=0",
           "-metadata:s:a:0", "title=Pulse", "-metadata:s:a:1", "title=Silent", "tracks.mkv")
    ffmpeg(folder, "-i", "sync.mp4", "-vn", "-c", "copy", "pulse.m4a")
    ffmpeg(folder, "-i", "sync.mp4", "-c", "copy", "-f", "mpegts", "channel.ts")
    ffmpeg(folder, "-i", "sync.mp4", "-c", "copy", "-hls_time", "2", "-hls_playlist_type", "vod", "sample.m3u8")
    # Neutral limited-range PQ patches at 0, 1, 10, 100, 203, 400 and 1000 nits.
    # Precompute a single planar image, then repeat it. No SDR-to-PQ relabeling.
    def pq(nits):
        t = (nits / 10000) ** (2610 / 16384)
        return round(64 + 876 * ((3424 / 4096 + 2413 / 128 * t) / (1 + 2392 / 128 * t)) ** (2523 / 32))
    row = b"".join(pq(n).to_bytes(2, "little") * 480 for n in [0, 1, 10, 100, 203, 400, 1000, 0])
    raw = folder / "frame.raw"
    raw.write_bytes(row * 2160 + b"\x00\x02" * (3840 * 1080))
    params = ("pools=2:frame-threads=2:log-level=error:repeat-headers=1:hdr10=1:colorprim=bt2020:"
              "transfer=smpte2084:colormatrix=bt2020nc:master-display="
              "G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400")
    ffmpeg(folder, "-stream_loop", "-1", "-f", "rawvideo", "-pixel_format", "yuv420p10le",
           "-video_size", "3840x2160", "-framerate", "24", "-i", raw.name, *tone, "-t", "8",
           "-c:v", "libx265", "-preset", "ultrafast", "-x265-params", params, "-g", "48",
           "-tag:v", "hvc1", "-c:a", "aac", "-movflags", "+faststart", "pq.mp4")
    raw.unlink()
    (folder / "channels.m3u").write_text("#EXTM3U\n" + "".join(
        f"#EXTINF:-1,Angle {n}\nchannel.ts?angle={n}\n" for n in range(1, 5))
        + "#EXTINF:-1,HLS\nsample.m3u8\n", encoding="utf-8")
    (folder / "feed.xml").write_text('<rss version="2.0"><channel><title>Fixture</title><item>'
        '<title>Pulse</title><enclosure url="pulse.m4a" type="audio/mp4" length="'
        + str((folder / "pulse.m4a").stat().st_size) + '"/></item></channel></rss>', encoding="utf-8")
    (folder / "text.txt").write_text("".join(f"Paragraph {i} — Pleazyng reader test.\n\n" for i in range(1, 301)),
                                     encoding="utf-8")
    with zipfile.ZipFile(folder / "pages.cbz", "w") as book:
        for i, color in enumerate(["red", "green", "blue"], 1):
            ffmpeg(folder, "-f", "lavfi", "-i", f"color={color}:size=480x640", "-frames:v", "1",
                   "-threads", "1", "page.png")
            book.write(folder / "page.png", f"{i:02}.png")
    (folder / "page.png").unlink()
    for name, expected in [("sync.mp4", ("h264", 1280, 720, "bt709", "yuv420p", 288)),
                           ("pq.mp4", ("hevc", 3840, 2160, "smpte2084", "yuv420p10le", 192))]:
        v = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams",
                        "-select_streams", "v:0", "-of", "json", str(folder / name)]))["streams"][0]
        actual = v["codec_name"], v["width"], v["height"], v["color_transfer"], v["pix_fmt"], int(v["nb_frames"])
        if actual != expected:
            raise ValueError((name, expected, actual))
    for name in ["sync.mp4", "tracks.mkv", "channel.ts", "sample.m3u8", "pulse.m4a", "pq.mp4"]:
        ffmpeg(folder, "-xerror", "-i", name, "-enc_time_base:v", "1:90000", "-f", "null", "-")


def reports(catalog):
    for platform in dict.fromkeys([*catalog["platforms"], "freebsd"]):
        cases = dict(CASES)
        for key, feature in catalog["features"].items():
            if platform in feature["platforms"]:
                cases[key] = FEATURES.get(key, feature["label"])
        if platform in ("xboxSeriesS", "xboxSeriesX"):
            cases["modeTest"] = "Test each advertised HDMI mode, then check timed restore and Back"
        yield platform, {"model": "", "firmware": "", "build": "", "distribution": "", "display": "",
                         "platform": platform, "catalog": catalog["revision"],
                         "cases": {k: {"test": v, "status": "untested", "evidence": ""} for k, v in cases.items()}}


def validate(template, report):
    for key in ["model", "firmware", "build", "distribution", "display"]:
        if not isinstance(report.get(key), str) or not report[key].strip():
            raise ValueError(f"Missing device field {key}")
    if any(report[k] != template[k] for k in ["platform", "catalog"]) or report["cases"].keys() != template["cases"].keys():
        raise ValueError("Wrong platform, catalog or case set")
    blockers = []
    for key, case in report["cases"].items():
        if case["test"] != template["cases"][key]["test"] or case["status"] not in (
                "pass", "failed", "blocked", "unsupported", "untested"):
            raise ValueError(f"Invalid case {key}")
        if case["status"] == "untested" or not isinstance(case["evidence"], str) or not case["evidence"].strip():
            raise ValueError(f"Missing result or evidence for {key}")
        if case["status"] != "pass":
            blockers.append(key + "=" + case["status"])
    return blockers


def serve_files(root, manifest, host, port):
    root = root.resolve()
    paths = {}
    for name, sha in manifest["media"].items():
        file = root / "media" / name
        if (not re.fullmatch(r"[a-zA-Z0-9_.-]+", name) or file.suffix not in TYPES or
                file.resolve() != root.resolve() / "media" / name or not file.is_file() or digest(file) != sha):
            raise ValueError(f"Invalid fixture {name}")
        paths["/" + name] = file

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_HEAD(self):
            self.send_file(False)

        def do_GET(self):
            self.send_file(True)

        def send_file(self, body):
            file = paths.get(urlsplit(self.path).path)
            if not file or file.resolve() != file or not file.is_file():
                return self.send_error(404)
            size = file.stat().st_size
            start, end = 0, size - 1
            request = self.headers.get("Range")
            if request is not None:
                match = re.fullmatch(r"bytes=(\d{0,18})-(\d{0,18})", request)
                if not match or not any(match.groups()):
                    return self.send_error(416)
                first, last = match.groups()
                if not first:
                    start = max(0, size - int(last))
                else:
                    start = int(first)
                    if last:
                        end = min(end, int(last))
                if start > end:
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.end_headers()
                    return
            self.send_response(206 if request else 200)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Type", TYPES[file.suffix])
            self.send_header("Content-Length", str(end - start + 1))
            if request:
                self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            self.end_headers()
            if body:
                with file.open("rb") as stream:
                    stream.seek(start)
                    remaining = end - start + 1
                    while remaining:
                        chunk = stream.read(min(remaining, 65536))
                        if not chunk:
                            break
                        self.wfile.write(chunk)
                        remaining -= len(chunk)

    return http.server.ThreadingHTTPServer((host, port), Handler)


def counters(data, expect):
    device = data["platform"]
    common = {"schema", "error", "fel", "rpuOnly", "midpoints"}
    if device == "switch2":
        fields = common | {"decoded", "shown", "dropped", "midpointMisses", "seeks",
                           "rebuffers", "serverConverted", "elapsedMs"}
    elif device == "xbox":
        fields = common | {"width", "height", "profile", "sourceFrames", "overBudget",
                           "peakUs", "gpu", "d3d11va"}
    else:
        raise ValueError("Unknown playback counter source")
    if set(data) != fields | {"platform"} or data["schema"] != 1 or any(
            type(data[k]) is not int or not 0 <= data[k] < 2**63 for k in fields):
        raise ValueError("Invalid counter schema or unexpected fields")
    frames = data["shown"] if device == "switch2" else data["sourceFrames"]
    issues = [k for k in ("error", "overBudget", "dropped", "midpointMisses",
                          "rebuffers", "serverConverted") if data.get(k)]
    if not frames:
        issues.append("no source frames")
    if data["fel"] + data["rpuOnly"] > frames or data["midpoints"] > frames:
        raise ValueError("Inconsistent picture counts")
    if device == "switch2" and frames + data["dropped"] > data["decoded"]:
        raise ValueError("Inconsistent decoded frame count")
    for key in expect:
        if key not in fields or not data[key]:
            issues.append(f"{key} absent")
        elif key in ("fel", "rpuOnly", "gpu", "d3d11va") and data[key] < frames:
            issues.append(f"{key} covered only {data[key]} of {frames} source frames")
    return issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    pack = commands.add_parser("pack")
    pack.add_argument("out", type=Path)
    pack.add_argument("--revision", required=True)
    server = commands.add_parser("serve")
    server.add_argument("--bind", default="127.0.0.1")
    server.add_argument("--port", type=int, default=8068)
    stats = commands.add_parser("counters")
    stats.add_argument("file", type=Path)
    stats.add_argument("--expect", nargs="+", choices=("fel", "rpuOnly", "d3d11va", "gpu", "midpoints"), default=[])
    hdmi = commands.add_parser("hdmi")
    hdmi.add_argument("csv", type=Path)
    hdmi.add_argument("--seconds", type=int, required=True)
    check = commands.add_parser("check")
    check.add_argument("report", type=Path)
    args = parser.parse_args()
    if args.action == "pack":
        root = HERE.parents[1]
        catalog = json.loads((root / "docs/product/capabilities.json").read_text(encoding="utf-8"))
        out = args.out
        out.mkdir()
        media(out / "media")
        (out / "reports").mkdir()
        templates = dict(reports(catalog))
        for platform, data in templates.items():
            write_json(out / "reports" / (platform + ".json"), data)
        shutil.copy2(__file__, out)
        shutil.copy2(root / "scripts/dv_lab.py", out)
        shutil.copy2(root / "scripts/motion/qualify_dolby_motion.py", out)
        shutil.copy2(root / "docs/maintainers/console-hardware.md", out / "README.md")
        write_json(out / "manifest.json", {"revision": args.revision, "catalog": catalog["revision"], "templates": templates,
                   "media": {p.name: digest(p) for p in sorted((out / "media").iterdir())}})
        with serve_files(out.resolve(), json.loads((out / "manifest.json").read_text()), "127.0.0.1", 0):
            pass
    elif args.action == "counters":
        data = json.loads(args.file.read_text(encoding="utf-8-sig"))
        issues = counters(data, args.expect)
        print(json.dumps({"counters": data, "review": issues}, indent=2))
        return 2 if issues else 0
    elif args.action == "hdmi":
        if args.seconds < 2:
            raise ValueError("Specify at least two seconds of measured playback")
        if (HERE / "qualify_dolby_motion.py").is_file():
            from qualify_dolby_motion import hdmi_result
        else:
            sys.path.insert(0, str(HERE.parent / "motion"))
            from qualify_dolby_motion import hdmi_result
        result = hdmi_result(args.csv, args.seconds, 0.5)
        print(json.dumps(result))
        return 0 if result["status"] == "dolby-vsif-observed" else 2
    elif args.action == "serve":
        with serve_files(HERE, json.loads((HERE / "manifest.json").read_text()), args.bind, args.port) as http:
            print(f"Serving fixtures at http://{args.bind}:{http.server_port}/sync.mp4", flush=True)
            http.serve_forever()
    else:
        report = json.loads(args.report.read_text(encoding="utf-8"))
        platform = report["platform"]
        if not re.fullmatch("[A-Za-z0-9]+", platform):
            raise ValueError("Invalid platform")
        template = json.loads((HERE / "manifest.json").read_text(encoding="utf-8"))["templates"][platform]
        blockers = validate(template, report)
        print("Recorded observations only. External hardware evidence requires review.")
        if blockers:
            print("Not passed:", ", ".join(blockers))
            return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, KeyError, ValueError, TypeError, AttributeError) as error:
        sys.exit(f"Cannot complete hardware check — {error}")
