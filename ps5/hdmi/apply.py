#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Apply the TV-led display patch to the pinned PS5 Linux source tree."""
import argparse
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
PATCH = HERE / "ps5-dv-kms.patch"


def prepare(kernel, check):
    targets = []
    for section in PATCH.read_text().split("diff --git ")[1:]:
        match = re.match(r"a/(\S+) b/\1\nindex ([a-f0-9]{40})\.\.([a-f0-9]{40}) 100(?:644|755)\n", section)
        if not match:
            raise SystemExit("unexpected kernel patch layout")
        name, before, after = match.groups()
        path = kernel / name
        if path.resolve() != path or not path.is_file():
            raise SystemExit(f"missing regular kernel source {name}")
        targets.append((path, before, after))

    def hashes():
        return [subprocess.check_output(["git", "hash-object", "--no-filters", p], text=True).strip()
                for p, _, _ in targets]

    if len(targets) != 5:
        raise SystemExit("incomplete kernel patch")
    headers = [(kernel / "drivers/ps5" / p.name, p.read_bytes()) for p in HERE.glob("ps5-dv-*.h")]
    if len(headers) != 3:
        raise SystemExit("incomplete PS5 display headers")
    inputs, outputs = [t[1] for t in targets], [t[2] for t in targets]
    current = hashes()
    if current == outputs and all(not p.is_symlink() and p.is_file() and p.read_bytes() == data
                                  for p, data in headers):
        print("PS5 HDMI patch already applied and verified")
        return
    if current != inputs or any(p.exists() or p.is_symlink() for p, _ in headers):
        raise SystemExit("unexpected kernel files, expected Linux 7.3.8 with ps5-linux 309a293991c1 only")
    command = ["git", "apply", "--whitespace=error"]
    subprocess.run([*command, "--check", PATCH], cwd=kernel, check=True)
    if check:
        print("PS5 HDMI patch matches all five kernel files")
        return
    created = []
    try:
        for p, data in headers:
            with p.open("xb") as stream:
                created.append(p)
                stream.write(data)
        subprocess.run([*command, PATCH], cwd=kernel, check=True)
    except BaseException:
        for p in created:
            p.unlink(missing_ok=True)
        raise
    if hashes() != outputs:
        raise SystemExit("kernel source verification failed after application")
    print("Applied and verified PS5 HDMI patch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    prepare(args.kernel.resolve(), args.check)
