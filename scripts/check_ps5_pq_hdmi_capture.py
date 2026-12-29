#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Match PS5 Linux --test-hdr-fallback output to uninterrupted HDMI observations."""
import argparse
from fractions import Fraction
import json
from pathlib import Path
import re
import sys

from check_hdmi_capture import (check_generated_payload, check_mode, check_pq_link, check_timing,
                                number, observation, require)


def read_flips(log):
    frames = []
    summary = False
    for raw in log:
        line = raw.rstrip()
        if line.startswith("Frame "):
            m = re.fullmatch(r"Frame ([0-9]+), [0-9]+ us to flip, HDR10(?:\+ ([0-9a-f]{54}))?", line)
            require(m and not summary and int(m[1]) == len(frames) + 1 and len(frames) < 26,
                    "missing, duplicated or malformed flip")
            payload = bytes.fromhex(m[2]) if m[2] else None
            if payload:
                check_generated_payload(payload)
            frames.append(payload)
        elif line.startswith("Confirmed "):
            require(not summary and len(frames) == 26 and
                    line == "Confirmed 24 dynamic and 2 static PQ flips.", "incomplete dynamic output")
            summary = True
    require(summary and all(frames[:24]) and not any(frames[24:]), "expected 24 HDR10+ flips and two HDR10 flips")
    require(len({p[3] for p in frames[:24]}) == 1 and len(set(frames[:24])) > 1,
            "inconsistent version or unchanging dynamic metadata")
    return frames[:24]


def inspect_transition(trace, log, refresh, link, require_islands=False):
    # The last two flips deliberately repeat the last raster. Use the
    # analyzer's active-picture CRC, independently of timestamps or VSIF,
    # to find the 24 steps. A held frame cannot advance the metadata.
    require(0 < refresh <= 120, "invalid refresh")
    expected = read_flips(log)
    previous = first = timing = last_crc = final_dynamic_crc = None
    seen = set()
    ticks = static = first_hold = 0
    while True:
        line = trace.readline(8193)
        if not line:
            break
        require(len(line) <= 8192, "oversized trace record")
        row = json.loads(line)
        require(isinstance(row, dict), "invalid trace record")
        now = number(row, "ns")
        crc = number(row, "rasterCrc32", 0, 0xffffffff)
        if crc != last_crc:
            require(not static and crc not in seen and len(seen) < 24, "unexpected or repeated raster")
            seen.add(crc)
            last_crc = crc
        index = len(seen) - 1
        vendor = observation(row, "vsif", 0x81, 27)
        avi, _ = check_mode(row, "hdr10plus" if vendor else "hdr10")
        check_pq_link(avi, row["bits"], link)
        if require_islands:
            for name in (("avi", "drm", "vsif") if vendor else ("avi", "drm")):
                require(name + "Island" in row or name + "Terc4" in row, f"missing raw {name} packet")
        signal = (avi, observation(row, "drm", 0x87, 26))
        require(number(row, "width") == 3840 and number(row, "height") == 2160 and
                avi[7] in (93, 94, 95, 96, 97), "expected UHD timing")
        if previous is None:
            check_timing(avi[7], 3840, 2160, refresh)
            first = now
            timing = signal
        else:
            require(timing == signal, "AVI or static HDR metadata changed")
            require(abs((now - previous) * refresh / 1_000_000_000 - 1) < .25,
                    f"missing or mistimed refresh at {ticks}")
        if vendor:
            require(not static and vendor[4:] == expected[index], f"wrong HDR10+ payload at refresh {ticks}")
            final_dynamic_crc = crc
            if not index:
                first_hold += 1
        else:
            require(index == 23 and crc == final_dynamic_crc, "static fallback did not preserve the final picture")
            static += 1
        previous = now
        ticks += 1
    require(first_hold >= 4 * refresh and static >= 4 * refresh and len(seen) == 24,
            "capture both five-second holds and the entire brightness ramp")
    return dict(mode="ps5-hdr-fallback", link=link, refreshes=ticks, dynamicPictures=len(seen),
                staticRefreshes=static, durationNs=previous-first, hardwareVerified=False, result="trace consistent")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("trace", type=Path)
    cli.add_argument("--log", type=Path, required=True)
    cli.add_argument("--refresh", type=Fraction, required=True)
    cli.add_argument("--link", choices=("rgb10", "rgb12", "yuv422-12"), required=True)
    cli.add_argument("--require-islands", action="store_true")
    args = cli.parse_args()
    try:
        require(args.log.stat().st_size <= 1024 * 1024, "oversized console log")
        with args.trace.open("rb") as trace, args.log.open(encoding="utf-8") as log:
            result = inspect_transition(trace, log, args.refresh, args.link, args.require_islands)
        print(json.dumps(result, sort_keys=True))
    except (OSError, ValueError, RecursionError) as error:
        sys.exit(f"PS5 HDR fallback trace rejected: {error}")


if __name__ == "__main__":
    main()
