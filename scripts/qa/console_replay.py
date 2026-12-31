# SPDX-License-Identifier: GPL-3.0-or-later
"""Manual CPU baseline for the console motion pool and four FFmpeg decoders."""
import argparse
import concurrent.futures
import json
from pathlib import Path
import subprocess
import tempfile
import time

from . import hardware


def motion(kit, codec, seconds, executable):
    source = kit / "media" / f"motion-{codec}.mp4"
    manifest = json.loads((kit / "manifest.json").read_text())
    if hardware.digest(source) != manifest["media"][source.name]:
        raise ValueError(f"Fixture hash mismatch for {source.name}")
    command = ["ffmpeg", "-v", "error", "-xerror", "-nostdin", "-threads", "4",
               "-stream_loop", str(seconds // 4 - 1), "-i", str(source), "-map", "0:v:0",
               "-fps_mode", "passthrough", "-filter_threads", "2", "-pix_fmt", "nv12",
               "-threads:v", "1", "-f", "rawvideo", "pipe:1"]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as decoder:
        try:
            data = subprocess.check_output([str(executable)], stdin=decoder.stdout)
        finally:
            decoder.stdout.close()
        if decoder.wait():
            raise ValueError("FFmpeg motion decode failed")
    result = json.loads(data)
    if result["pairs"] != 24 * seconds - 1:
        raise ValueError("Incomplete or extra decoded frames")
    return result


def grid(directory, codec, seconds):
    files = hardware.grid_media(directory, codec, seconds)

    def play(path):
        start = time.monotonic()
        progress = subprocess.check_output([
            "ffmpeg", "-v", "error", "-xerror", "-nostdin", "-threads", "2", "-i", str(path),
            "-map", "0:v:0", "-map", "0:a:0", "-fps_mode", "passthrough", "-nostats",
            "-progress", "pipe:1", "-f", "null", "-"
        ], text=True)
        counts = dict(line.split("=", 1) for line in progress.splitlines() if "=" in line)
        if counts["progress"] != "end" or int(counts["frame"]) != seconds * 24:
            raise ValueError(f"Incomplete or extra decoded frames for {path.name}")
        return dict(source=path.name, frames=int(counts["frame"]), dropped=int(counts["drop_frames"]),
                    duplicated=int(counts["dup_frames"]), seconds=round(time.monotonic() - start, 3))

    start = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        panes = list(pool.map(play, files.values()))
    return dict(panes=panes, elapsedSeconds=round(time.monotonic() - start, 3))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path, help="Unpacked hardware-test-kit directory")
    parser.add_argument("--codec", choices=["h264", "hevc", "pq", "both"], default="both")
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--test", choices=["motion", "grid", "both"], default="both")
    args = parser.parse_args()
    if args.codec == "pq" and args.test != "grid":
        parser.error("Use --test grid for the 10-bit PQ fixture")
    if not 4 <= args.seconds <= 1860 or args.seconds % 4:
        parser.error("Use a multiple of four seconds between 4 and 1860")
    root = Path(__file__).resolve().parents[2]
    review = False
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        runner = directory / "motion"
        if args.test != "grid":
            subprocess.run(["c++", "-std=c++17", "-O3", "-Wall", "-Wextra", "-Werror", "-pedantic",
                            "-pthread", "-Iconsole/common", "-Ips5/native", "scripts/qa/motion_replay.cpp",
                            "-o", str(runner)], cwd=root, check=True)
        for codec in (["h264", "hevc"] if args.codec == "both" else [args.codec]):
            result = dict(codec=codec, sourceSeconds=args.seconds, fps=24, hostOnly=True, physicalOutputVerified=False)
            if args.test != "grid":
                m = result["motion"] = motion(args.kit, codec, args.seconds, runner)
                review |= m["applied"] != m["pairs"] or m["readAndInterpolationMisses"] > 0
            if args.test != "motion":
                g = result["grid"] = grid(directory, codec, args.seconds)
                review |= g["elapsedSeconds"] > args.seconds or any(
                    pane["dropped"] or pane["duplicated"] for pane in g["panes"])
            print(json.dumps(result), flush=True)
    return 2 if review else 0


if __name__ == "__main__":
    raise SystemExit(main())
