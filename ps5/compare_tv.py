#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare unmodified PS5 frames with same-size Flutter TV reference PNGs."""
import argparse
import json
from pathlib import Path
import sys

REFERENCE = Path(__file__).resolve().parents[1] / "test" / "ng" / "goldens"


def compare(reference, capture):
    from PIL import Image, ImageChops

    if not capture.is_file():
        return {"outcome": "missing"}
    if reference.samefile(capture) or capture.is_symlink():
        return {"outcome": "invalid reference to capture"}
    try:
        with Image.open(reference, formats=["PNG"]) as expected, Image.open(capture, formats=["PNG"]) as actual:
            if expected.size != actual.size:
                return {"outcome": "viewport", "expected": expected.size, "actual": actual.size}
            if expected.width * expected.height > 3840 * 2160:
                return {"outcome": "oversize"}
            diff = ImageChops.difference(expected.convert("RGBA"), actual.convert("RGBA"))
            channels = diff.split()
            maximum = channels[0]
            for channel in channels[1:]:
                maximum = ImageChops.lighter(maximum, channel)
            histogram = maximum.histogram()
            return {
                "outcome": "different" if maximum.getbbox() else "equal",
                "changed_pixels": sum(histogram[1:]),
                "total_pixels": sum(histogram),
                "max_channel_delta": maximum.getextrema()[1],
                "bounds": maximum.getbbox(),
            }
    except (OSError, ValueError, Image.DecompressionBombError) as error:
        return {"outcome": "unreadable", "message": str(error)}


def main(argv=None):
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("captures", type=Path)
    cli.add_argument("--references", type=Path, default=REFERENCE)
    cli.add_argument("--screen", action="append", help="One reference filename, repeatable")
    args = cli.parse_args(argv)
    if not args.references.is_dir() or not args.captures.is_dir():
        cli.error("Provide reference and capture directories.")
    if args.references.samefile(args.captures):
        cli.error("Use separate reference and capture directories.")
    files = {p.name: p for p in args.references.glob("*.png") if p.is_file()}
    if not files or (args.screen and set(args.screen) - files.keys()):
        cli.error("Missing or unknown reference image.")
    names = sorted(set(args.screen) if args.screen else files)
    results = {name: compare(files[name], args.captures / name) for name in names}
    equal = sum(row["outcome"] == "equal" for row in results.values())
    json.dump({"equal": equal, "checked": len(results), "reference_count": len(files),
               "frames": results}, sys.stdout, indent=2)
    print()
    return int(equal != len(results))


if __name__ == "__main__":
    sys.exit(main())
