#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Render native music frames with Mesa EGL and compare to the Flutter TV goldens."""
import argparse
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory

from PIL import Image, ImageChops, ImageStat

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from ps5.compare_tv import REFERENCE, compare
from ps5.tv import generate


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("player", type=Path, help="Prepared projects/evoplayer directory")
    parser.add_argument("out", type=Path, help="New host capture directory")
    parser.add_argument("--panels", action="store_true", help="Also compare settings, album and download panels")
    args = parser.parse_args()
    player = args.player.resolve()
    ui = player.parents[1] / "third_party/ps5-homebrew-ui"
    args.out.mkdir(parents=True, exist_ok=False)
    with TemporaryDirectory() as temp:
        build = Path(temp)
        headers = build / "pleazyng"
        headers.mkdir()
        for header in (ROOT / "ps5/native").glob("*.h*"):
            (headers / header.name).symlink_to(header)
        generate(headers / "tv_tokens.hpp")
        binary = build / "music-frame"
        subprocess.run([
            "g++", "-std=c++20", "-DGL_GLEXT_PROTOTYPES", f"-I{build}", f"-I{ui}/src",
            f"-I{player}/include", ROOT / "ps5/tests/music_frame.cpp",
            *(ui / f"src/gfx/{unit}.cpp" for unit in ("font", "draw_list", "triangulate", "gl_batch", "gl_program")),
            "-lEGL", "-lGL", "-o", binary,
        ], check=True)
        fonts = [ui / f"assets/fonts/inter-{weight}.huifont" for weight in ("regular", "semibold")]
        fixture = (ROOT / "test/ng/b11/player_test.dart").read_text()
        lines = re.findall(r"LyricLine\(text: '(.*?)', startMs: (\d+)\)", fixture)
        assert len(lines) == 7
        lyrics = build / "fixture.lrc"
        lyrics.write_text("".join("[%d:%02d]%s\n" % (*divmod(int(ms) // 1000, 60), line.replace("\\'", "'"))
                                  for line, ms in lines))
        with Image.open(ROOT / "test/ng/s3c/art/kit-arrival-2016-poster.jpg") as art:
            assert art.size == (200, 300)
            pixels = art.convert("RGBA").tobytes()
        report = {}
        cases = [("mus-02-now-playing-1200.png", [], []), ("mus-03-lyrics-1200.png", [lyrics], [])]
        cases.extend([("mus-07-speakers-1200.png", ["speakers"], []), ("mus-09-history-1200.png", ["history"], [])])
        if args.panels:
            source = (ROOT / "ps5/native/settings_draw.hpp").read_text()
            icons = re.findall(r'"(\w+)"', source.split("icons[]={", 1)[1].split("};", 1)[0])
            assert len(icons) == 17
            cases += [
                ("set-01-root-profiles-1200.png", ["profiles"], icons),
                ("mus-05-album-1200.png", ["album"], ["speaker"]),
                ("dl-01-queue-1200.png", ["downloads"], [
                    "kit-coco-2017-poster.jpg", "ted-s2e4.jpg", "ted-s2e4.jpg", "kit-coraline-2009-poster.jpg",
                ]),
            ]
        for name, extra, icons in cases:
            data = bytearray(pixels)
            for icon in icons:
                path = icon if icon.endswith(".jpg") else f"../icons/icon_{icon}.png"
                directory = ROOT / "test/ng/s3c/art" if icon.endswith(".jpg") else player / "assets/icons"
                with Image.open(directory / Path(path).name) as asset:
                    data += struct.pack("=96sii", path.encode(), *asset.size)
                    data += asset.convert("RGBA").tobytes()
            raw = subprocess.check_output([binary, *fonts, *extra], input=data,
                                          env=dict(os.environ, EGL_PLATFORM="surfaceless", LIBGL_ALWAYS_SOFTWARE="1"))
            size = (1920, 1080) if extra == ["profiles"] else (2400, 1350)
            capture = Image.frombytes("RGBA", size, raw)
            path = args.out / name
            capture.save(path)
            result = report[name] = compare(REFERENCE / name, path)
            if result["outcome"] in ("equal", "different"):
                with Image.open(REFERENCE / name) as expected:
                    delta = ImageChops.difference(expected.convert("RGB"), capture.convert("RGB"))
                    result["mean_absolute_rgb_error"] = sum(ImageStat.Stat(delta).mean) / (3 * 255)
                    delta.save(args.out / ("diff-" + name))
        print(json.dumps(report, indent=2))
        return int(any(row["outcome"] != "equal" for row in report.values()))


if __name__ == "__main__":
    sys.exit(main())
