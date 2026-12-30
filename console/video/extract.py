"""Share the FFmpeg implementation without importing PS5 hardware or x86 intrinsics."""
from pathlib import Path
import sys


def generate(output):
    root = Path(__file__).resolve().parents[2]
    text = (root / "ps5/native/fel.hpp").read_text()

    def section(start, stop):
        first = text.index(start)
        return text[first:text.index(stop, first)]

    pieces = [
        "// SPDX-License-Identifier: GPL-3.0-or-later\n#pragma once\n",
        "#include <libavcodec/avcodec.h>\n#include <libavutil/dovi_meta.h>\n"
        "#include <math.h>\n#include <stdlib.h>\n#include <string.h>\n",
        section("static int plz_start(", "static void plz_fel_drain("),
        section("typedef struct {\n    float mapped[", "static inline __m128 plz_values("),
        section("static inline int plz_site_x(", "static inline __m128i plz_mix8("),
        section("static int plz_fel_pair_valid(", "static void plz_worker("),
    ]
    if any("__m128" in part or "plz_dv_stream" in part for part in pieces):
        raise ValueError("Review portable decoder boundary after engine change")
    output.write_text("\n".join(pieces).replace(">>!!i", ">>(i ? 1 : 0)"))


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
