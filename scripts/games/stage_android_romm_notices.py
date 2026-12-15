#!/usr/bin/env python3
"""Stage one verified source bundle and ABI-specific RomM binary receipts.

Native builds keep independent output directories to avoid cross-ABI races.
Run this after externalNativeBuild, before Android's asset merge. Nothing in
the native output is changed and every selected ABI must use identical source.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
from pathlib import Path, PurePosixPath
import shutil
import tempfile

from package_romm_cores import DEFAULT_CORES, PINS

ABIS = frozenset({"arm64-v8a", "armeabi-v7a", "x86_64"})


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def relative_file(root: Path, name: str) -> Path:
    if not isinstance(name, str):
        raise ValueError("Source paths must be strings")
    relative = PurePosixPath(name)
    if (not name or name != relative.as_posix() or relative.is_absolute()
            or ".." in relative.parts or "\\" in name):
        raise ValueError(f"Unsafe source path: {name!r}")
    path = root.joinpath(*relative.parts)
    if any(parent.is_symlink() for parent in (path, *path.parents) if parent != root.parent):
        raise ValueError(f"Source symlinks are not accepted: {name}")
    if not path.is_file() or not path.is_relative_to(root):
        raise ValueError(f"Missing source file: {name}")
    return path


def inventory(root: Path) -> dict[str, str]:
    result = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"Source symlinks are not accepted: {path}")
        if path.is_file() and path.name != "romm-cores.json":
            relative = path.relative_to(root).as_posix()
            result[relative] = digest(relative_file(root, relative))
    return result


def validate(root: Path, abi: str) -> tuple[dict, dict[str, str]]:
    manifest = json.loads(relative_file(root, "romm-cores.json").read_text())
    records = manifest.get("cores", [])
    if (manifest.get("schemaVersion") != 1 or manifest.get("platform") != "Android"
            or manifest.get("architecture") != abi or len(records) != len(DEFAULT_CORES)
            or {row.get("core") for row in records} != DEFAULT_CORES):
        raise ValueError(f"RomM receipt does not match ABI/core set: {abi}")
    for row in records:
        core = row["core"]
        if row.get("commit") != PINS[core]["commit"]:
            raise ValueError(f"Unexpected source revision: {core}")
        archive = relative_file(root, row["sourceArchive"])
        if digest(archive) != row.get("sourceSha256"):
            raise ValueError(f"Corresponding source digest differs: {core}")
        if not row.get("licenses"):
            raise ValueError(f"Missing license notices: {core}")
        for name in row["licenses"]:
            relative_file(root, name)
    return manifest, inventory(root)


def stage(source: Path, output: Path, abis: list[str]) -> dict:
    if not abis or len(abis) != len(set(abis)) or not set(abis) <= ABIS:
        raise ValueError("Select unique supported Android ABIs")
    source = source.resolve(strict=True)
    output = output.absolute()
    if output == source or output.is_relative_to(source) or source.is_relative_to(output):
        raise ValueError("Staged assets must be separate from native source outputs")
    if output.is_symlink():
        raise ValueError("Staged assets must not be a symlink")
    receipts = {}
    common = None
    contract = None
    for abi in sorted(abis):
        abi_root = source / "romm-notices" / abi
        if abi_root.is_symlink():
            raise ValueError("ABI source directories must not be symlinks")
        manifest, files = validate(abi_root, abi)
        source_contract = sorted((row["core"], row["commit"], row["sourceArchive"],
                                  row["sourceSha256"], tuple(sorted(row["licenses"])))
                                 for row in manifest["cores"])
        if common is not None and (common != files or contract != source_contract):
            raise ValueError(f"Corresponding source differs between Android ABIs: {abi}")
        common, contract = files, source_contract
        receipts[abi] = manifest
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="romm-stage-", dir=output.parent) as temporary:
        candidate = Path(temporary) / "assets"
        staged = candidate / "romm-notices"
        shared = staged / "shared"
        original = source / "romm-notices" / sorted(abis)[0]
        for name, expected in common.items():
            target = shared / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(original / name, target)
            if digest(target) != expected:
                raise ValueError(f"Source changed while staging: {name}")
        for abi, manifest in receipts.items():
            updated = copy.deepcopy(manifest)
            updated["schemaVersion"] = 2
            # Relative to romm-notices, never to an arbitrary filesystem path.
            updated["sourceRoot"] = "shared"
            directory = staged / abi
            directory.mkdir()
            (directory / "romm-cores.json").write_text(json.dumps(updated, indent=2) + "\n")
        receipt = {"schemaVersion": 1, "abis": sorted(abis), "files": common,
                   "sourceCopies": 1, "sourceBytes": sum((shared / name).stat().st_size for name in common)}
        (staged / "romm-sources.json").write_text(json.dumps(receipt, indent=2) + "\n")
        previous = Path(temporary) / "previous"
        if output.exists():
            output.rename(previous)
        try:
            candidate.rename(output)
        except BaseException:
            if previous.exists():
                previous.rename(output)
            raise
    return receipt


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--abis", required=True)
    args = parser.parse_args()
    receipt = stage(args.input, args.output, args.abis.split(","))
    print(f"Staged one {receipt['sourceBytes']}-byte RomM source bundle for {', '.join(receipt['abis'])}")


if __name__ == "__main__":
    main()
