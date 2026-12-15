#!/usr/bin/env python3
"""Build HarmonyOS HAPs and publish only packages that pass the size policy."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parent
sys.path.insert(0, str(PROJECT.parent / "scripts" / "packaging"))
from release_sizes import measure_release


def output_haps(project: Path) -> list[Path]:
    directory = project / "entry/build/default/outputs/default"
    for parent in (directory, *directory.parents):
        if parent == project:
            break
        if parent.is_symlink():
            raise ValueError(f"HAP output directory must not contain symlinks: {parent}")
    return sorted(directory.glob("*.hap"))


def build(project: Path, output: Path, *, mode: str = "release", hvigor: str = "hvigorw") -> dict:
    """Use the configured SDK/signing identity and retain its signed status.

    Both signed and unsigned HAPs are preserved when the SDK produces them.
    No signing identity is created and no package is promoted to store-ready.
    """
    if mode not in {"release", "debug"}:
        raise ValueError("build mode must be release or debug")
    if output.exists() or output.is_symlink():
        raise ValueError("output must be a new directory")
    project = project.resolve()
    # Avoid erasing an old debug package ourselves or accepting it as the new
    # release when an SDK command did not produce the requested output.
    command = [hvigor, "--no-daemon", "--mode", "module", "-p", "product=default",
               "-p", "module=entry@default", "-p", f"buildMode={mode}",
               "-p", f"debuggable={'true' if mode == 'debug' else 'false'}"]
    for script in ("prepare_steam.py", "prepare_moonlight_common.py"):
        subprocess.run([sys.executable, str(project.parent / "scripts/games" / script)],
                       cwd=project, check=True)
    subprocess.run(["ohpm", "install"], cwd=project, check=True)
    subprocess.run([*command, "clean"], cwd=project, check=True)
    if output_haps(project):
        raise ValueError("Hvigor clean left stale HAP outputs; refusing to publish them")
    subprocess.run([*command, "assembleHap"], cwd=project, check=True)
    packages = output_haps(project)
    if not packages:
        raise ValueError("Hvigor did not produce any HAP packages")
    for package in packages:
        if package.is_symlink() or not package.is_file() or package.stat().st_size == 0:
            raise ValueError(f"invalid HAP output: {package}")

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".pleazyng-harmony-", dir=output.parent) as scratch:
        staged = Path(scratch) / "packages"
        staged.mkdir()
        copies = []
        for package in packages:
            copied = staged / package.name
            shutil.copy2(package, copied)
            copies.append(copied)
        reports, errors = measure_release(copies)
        if any(report["profile"] != "harmony-package" for report in reports):
            raise ValueError("release size policy is missing the HarmonyOS package profile")
        if errors:
            raise ValueError("HarmonyOS package size policy failed: " + "; ".join(errors))
        result = {"schema_version": 2, "build_mode": mode,
                  "package_sizes": reports, "violations": []}
        (staged / "package-size.json").write_text(json.dumps(result, indent=2) + "\n")
        checksums = []
        for package in copies:
            digest = hashlib.sha256()
            with package.open("rb") as stream:
                while block := stream.read(1024 * 1024):
                    digest.update(block)
            checksums.append(f"{digest.hexdigest()}  {package.name}\n")
        (staged / "SHA256SUMS").write_text("".join(checksums))
        if output.exists() or output.is_symlink():
            raise ValueError("output directory appeared during the build; refusing to replace it")
        os.rename(staged, output)
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new output directory for HAPs and size report")
    parser.add_argument("--mode", choices=("release", "debug"), default="release")
    parser.add_argument("--hvigor", default="hvigorw", help="configured Hvigor executable")
    args = parser.parse_args()
    try:
        build(PROJECT, args.output.absolute(), mode=args.mode, hvigor=args.hvigor)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
