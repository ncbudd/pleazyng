#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Render native music frames with Mesa EGL and compare to the Flutter TV goldens."""
import argparse
import json
import os
from pathlib import Path
import re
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
        for name, extra in [
            ("mus-02-now-playing-1200.png", []),
            ("mus-03-lyrics-1200.png", [lyrics]),
            ("mus-07-speakers-1200.png", ["speakers"]),
            ("mus-09-history-1200.png", ["history"]),
        ]:
            raw = subprocess.check_output([binary, *fonts, *extra], input=pixels,
                                          env=dict(os.environ, EGL_PLATFORM="surfaceless", LIBGL_ALWAYS_SOFTWARE="1"))
            capture = Image.frombytes("RGBA", (2400, 1350), raw)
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
