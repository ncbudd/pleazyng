#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Round-trip the desktop packer through a simulated 4K60 HDMI capture."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from check_hdmi_capture import inspect_trace
from test_hdmi_capture import AVI, VENDOR, samples, symbols


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("packer", type=Path, help="compiled standard_dv_carrier_test")
    cli.add_argument("--seconds", type=int, default=1)
    args = cli.parse_args()
    if not 1 <= args.seconds <= 120:
        cli.error("capture length must be 1 to 120 seconds")
    pictures = args.seconds * 24
    ticks = args.seconds * 60
    with tempfile.TemporaryDirectory() as work:
        status = subprocess.run([str(args.packer.resolve()), "--capture", str(pictures)], cwd=work).returncode
        if status not in (0, 3):
            raise SystemExit(f"carrier generator failed ({status})")
        with tempfile.TemporaryFile("w+t") as trace:
            avi, vsif = symbols(AVI), symbols(VENDOR)
            for row in samples("standard-dv", count=ticks):
                row.update(aviTerc4=avi, vsifTerc4=vsif)
                trace.write(json.dumps(row) + "\n")
            trace.seek(0)
            with (Path(work) / "prefixes.rgb").open("rb") as rgb, (Path(work) / "acknowledged.hex").open("rb") as ref:
                report = inspect_trace(trace, "standard-dv", 60, 24, args.seconds, require_islands=True,
                                       prefixes=rgb, dv_reference=ref, require_fel=True)
        print(json.dumps(report, sort_keys=True))
        expected = dict(matchedDolbyPictures=pictures, producerFelPictures=pictures, metadataChanges=pictures - 1,
                        carrierRefreshes=ticks, islandRefreshes=ticks, hardwareVerified=False)
        if any(report[key] != value for key, value in expected.items()):
            raise SystemExit("incomplete desktop carrier capture")
        # Only a timing miss may have status 3, and only after verification.
        return status


if __name__ == "__main__":
    raise SystemExit(main())
