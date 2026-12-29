#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make a local, silent B-frame routing test with one generated RPU per picture.

Only handles the single-track, non-fragmented MP4 written below.
Never re-mux a raw HEVC stream with invented DTS/PTS. Keep the encoder's
composition offsets, edit list, sample order and sync sample index intact.
"""
import argparse
import json
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile

from synthetic_dv_mp4 import attach_samples, require
import synthetic_sdr_rpu


def attach(base, destination, rpu, count, level, compatibility):
    require(rpu.startswith(bytes.fromhex("0000000119")) and b"\x00\x00\x01" not in rpu[4:],
            "expected a single escaped RPU")
    unit = struct.pack(">IH", len(rpu) - 2, 0x7c01) + rpu[4:]
    record = struct.pack(">I4s5B19x", 32, b"dvvC", 1, 0, 8 << 1, (level << 3) | 5, compatibility << 4)
    attach_samples(base, destination, [unit] * count, record)


def verify(path, count, compatibility, transfer, dvb=False):
    result = subprocess.check_output([
        "ffprobe", "-v", "error", "-err_detect", "crccheck+explode", "-threads", "1", "-select_streams", "v:0", "-show_entries",
        "stream=color_transfer,time_base,color_space,color_range,color_primaries,pix_fmt:stream_side_data:"
        "frame=pts,pict_type,color_transfer:frame_side_data=side_data_type",
        "-of", "json", str(path)])
    probe = json.loads(result)
    stream, = probe["streams"]
    record, = [r for r in stream["side_data_list"] if "dv_profile" in r]
    require(record["dv_profile"] == 8 and record["dv_bl_signal_compatibility_id"] == compatibility
            and stream["color_transfer"] == transfer and stream["color_range"] == "tv"
            and stream["color_primaries"] == ("bt709" if compatibility == 2 else "bt2020")
            and stream["color_space"] == ("bt709" if compatibility == 2 else "bt2020nc")
            and stream["pix_fmt"] == "yuv420p10le", "wrong compatible base")
    frames = probe["frames"]
    num, den = map(int, stream["time_base"].split("/"))
    require(len(frames) == count and any(f["pict_type"] == "B" for f in frames), "lost video or reordering")
    for i, frame in enumerate(frames):
        require(frame["pts"] * num * 24 == i * den, f"incorrect PTS at frame {i}")
        require(frame["color_transfer"] == ("arib-std-b67" if dvb else transfer),
                f"wrong decoded transfer at frame {i}")
        side = [r["side_data_type"] for r in frame.get("side_data_list", [])]
        require(side.count("Dolby Vision RPU Data") == 1 and side.count("Dolby Vision Metadata") == 1,
                f"missing or invalid RPU on frame {i}")


def generate(destination, tool, profile, seconds, resolution, dvb=False, compact=False):
    size, level = {"uhd": ("3840x2160", 6), "hd": ("1920x1080", 3), "test": ("128x72", 1)}[resolution]
    compatibility = int(profile[-1])
    transfer, trc = {1: ("smpte2084", 16), 2: ("bt709", 1), 4: ("arib-std-b67", 18)}[compatibility]
    count = seconds * 24
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        base, clip = root / "base.mp4", root / "test.mp4"
        params = ("pools=none:frame-threads=1:log-level=error:keyint=24:min-keyint=24:scenecut=0:"
                  "open-gop=0:bframes=1:b-adapt=0:rc-lookahead=2:range=limited:ctu=64:cutree=0")
        if compatibility == 2:
            card = root / "bars.yuv"
            synthetic_sdr_rpu.write_frame(card, *map(int, size.split("x")))
            source = ["-f", "rawvideo", "-s", size, "-pix_fmt",
                      "yuv420p10le", "-framerate", "24", "-i", str(card), "-vf", "loop=-1:1:0"]
            params += ":colorprim=1:colormatrix=1:crf=8"
            rpu = synthetic_sdr_rpu.rpu()
        else:
            card = "smptehdbars" if compact else "testsrc2"
            source = ["-f", "lavfi", "-i", f"{card}=size={size}:rate=24"]
            params += ":colorprim=9:colormatrix=9"
            if dvb:
                require(compatibility == 4, "DVB alternative transfer signalling requires 8.4")
                transfer, trc = "bt2020-10", 14
                params += ":atc-sei=18"
            elif compatibility == 4:
                params += ":chromaloc=2"
            config = root / "meta.json"
            # The default empty shot lacks L1 and is correctly rejected by
            # the PS5 carrier. These fixed metadata values exercise transport,
            # not a shot analysis. Use CM 2.9 for stock FFmpeg readers.
            config.write_text(json.dumps({
                "length": 1, "cm_version": "V29", "source_min_pq": 0, "source_max_pq": 3079,
                "shots": [{"start": 0, "duration": 1, "metadata_blocks": [
                    {"Level1": {"min_pq": 0, "max_pq": 3079, "avg_pq": 1400}}
                ]}]
            }))
            binary = root / "rpu.bin"
            subprocess.run([tool, "generate", "-j", str(config), "-o", str(binary), "--profile", profile,
                            "--long-play-mode", "true"], check=True)
            rpu = binary.read_bytes()
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-filter_threads", "1",
                        "-threads", "1", "-probesize", "32", "-analyzeduration", "1",
                        "-thread_queue_size", "1", *source,
                        "-frames:v", str(count), "-c:v", "libx265", "-preset", "ultrafast",
                        "-pix_fmt", "yuv420p10le", "-color_range", "tv", "-color_trc", transfer,
                        "-color_primaries", "bt709" if compatibility == 2 else "bt2020",
                        "-colorspace", "bt709" if compatibility == 2 else "bt2020nc",
                        "-x265-params", f"{params}:transfer={trc}", "-tag:v", "hvc1",
                        "-video_track_timescale", "24000", str(base)], check=True)
        attach(base, clip, rpu, count, level, compatibility)
        verify(clip, count, compatibility, transfer, dvb)
        with clip.open("rb") as source, destination.open("xb") as out:
            shutil.copyfileobj(source, out)
    print(f"Verified {count} frames at {size}p24, profile {profile}, transfer {transfer}, one RPU per frame")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--dovi-tool", default="dovi_tool")
    parser.add_argument("--profile", default="8.1", choices=["8.1", "8.2", "8.4"])
    parser.add_argument("--dvb", action="store_true", help="8.4 only, BT.2020 VUI with alternative transfer SEI")
    parser.add_argument("--compact", action="store_true", help="use compressible HD colour bars for the PQ and HLG test clips")
    parser.add_argument("--seconds", default=10, type=int)
    parser.add_argument("--resolution", choices=("uhd", "hd", "test"), default="uhd")
    args = parser.parse_args()
    if not 1 <= args.seconds <= 120 or args.destination.exists():
        parser.error("choose 1 to 120 seconds and a new output file")
    if args.dvb and args.profile != "8.4":
        parser.error("--dvb requires --profile 8.4")
    generate(args.destination, args.dovi_tool, args.profile, args.seconds, args.resolution, args.dvb, args.compact)
