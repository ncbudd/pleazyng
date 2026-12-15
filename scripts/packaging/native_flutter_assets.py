#!/usr/bin/env python3
"""Prune unsupported native-target assets and repair every Flutter manifest."""
from __future__ import annotations

import argparse
import base64
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import tempfile

ROOT = Path(__file__).resolve().parents[2]
_spec = importlib.util.spec_from_file_location("pleazyng_asset_codec", ROOT / "scripts/apple/optimize_ios_bundle.py")
codec = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(codec)
MANIFESTS = ("AssetManifest.bin", "AssetManifest.json", "AssetManifest.bin.json")


def _relative(value: str, *, prefix: bool = False) -> str:
    path = PurePosixPath(value)
    canonical = path.as_posix() + ("/" if prefix else "")
    if (not value or path.is_absolute() or ".." in path.parts or "\\" in value
            or value != canonical or value in MANIFESTS):
        raise ValueError(f"Invalid native asset removal path: {value}")
    return value


def _filter(value: dict, remove) -> dict:
    # Retain the established manifest shape checks and browser-only policy.
    if not isinstance(value, dict):
        raise ValueError("Invalid Flutter asset manifest envelope")
    value = codec.filtered_manifest(value)
    result = {}
    for key, variants in value.items():
        if remove(key):
            continue
        kept = [row for row in variants if not remove(row if isinstance(row, str) else row["asset"])]
        if kept or not variants:
            result[key] = kept
    return result


def prune_assets(assets: Path, *, remove_paths=(), remove_prefixes=()) -> dict:
    assets = Path(assets)
    exact = set(codec.WEB_ASSETS) | {_relative(value) for value in remove_paths}
    prefixes = tuple(_relative(value, prefix=True) for value in remove_prefixes)
    if assets.is_symlink() or not assets.is_dir():
        raise ValueError("Expected a regular staged Flutter assets directory")
    paths = sorted(assets.rglob("*"))
    if len(paths) > 100_000 or any(path.is_symlink() for path in paths):
        raise ValueError("Flutter asset staging contains links or exceeds its entry limit")
    for name in MANIFESTS:
        path = assets / name
        if path.is_file() and path.stat().st_size > 64 * 1024 * 1024:
            raise ValueError("Flutter asset manifest exceeds 64 MiB")
    remove = lambda value: value in exact or any(value.startswith(prefix) for prefix in prefixes)
    removed = [path.relative_to(assets).as_posix() for path in paths
               if path.is_file() and remove(path.relative_to(assets).as_posix())]
    if removed and not any((assets / name).is_file() for name in MANIFESTS[:2]):
        raise ValueError("Native assets cannot be removed without a supported Flutter manifest")
    edits = {}
    for name in MANIFESTS:
        path = assets / name
        if not path.is_file():
            continue
        raw = path.read_bytes()
        if name == "AssetManifest.json":
            original = json.loads(raw)
        else:
            original = codec.decode_manifest(base64.b64decode(json.loads(raw), validate=True)
                                             if name.endswith(".json") else raw)
        changed = _filter(original, remove)
        if changed == original:
            continue
        if name == "AssetManifest.json":
            encoded = json.dumps(changed, ensure_ascii=False, separators=(",", ":")).encode()
        else:
            encoded = codec.encode_manifest(changed)
            if name.endswith(".json"):
                encoded = json.dumps(base64.b64encode(encoded).decode("ascii")).encode()
        edits[name] = encoded
    saved = sum((assets / name).stat().st_size for name in removed)
    saved += sum((assets / name).stat().st_size - len(data) for name, data in edits.items())
    # Parse and validate all metadata before changing a single asset. Sibling
    # staging allows same-filesystem rollback without copying large models.
    with tempfile.TemporaryDirectory(prefix=".native-assets-", dir=assets.parent) as temporary:
        work = Path(temporary)
        backups = {}
        try:
            for index, (name, data) in enumerate(edits.items()):
                source = assets / name
                backup = work / f"manifest-{index}"
                shutil.copy2(source, backup)
                backups[source] = backup
                candidate = work / f"candidate-{index}"
                candidate.write_bytes(data)
                candidate.chmod(source.stat().st_mode & 0o777)
                os.replace(candidate, source)
            for index, name in enumerate(removed):
                source, backup = assets / name, work / f"asset-{index}"
                os.replace(source, backup)
                backups[source] = backup
        except BaseException:
            for source, backup in backups.items():
                os.replace(backup, source)
            raise
    return {"schemaVersion": 1, "removed": removed, "manifestsUpdated": sorted(edits),
            "savedBytes": saved, "nativeInferenceRetained": True}


def prune_whisper_package(package: Path) -> dict:
    """Remove web declarations from the private Tizen override before build.

    The locked plugin declares exactly these four files. Reject a different
    manifest instead of guessing which newly added assets a native plugin uses.
    Never call this on a shared pub cache: Tizen passes its private staged copy.
    """
    if package.is_symlink() or not package.is_dir():
        raise ValueError("Expected a private staged Whisper package")
    manifest = package / "pubspec.yaml"
    if manifest.is_symlink():
        raise ValueError("Whisper package manifest cannot be a link")
    lines = manifest.read_text().splitlines(keepends=True)
    expected = {name.removeprefix("packages/flutter_whisper_ggml/") for name in codec.WEB_ASSETS}
    start = next((index for index, line in enumerate(lines) if re.fullmatch(r"  assets:\s*(?:#.*)?\n?", line)), None)
    if start is None:
        if any((package / name).exists() for name in expected):
            raise ValueError("Review the Whisper web asset declaration")
        return {"removed": [], "savedBytes": 0}
    end = start + 1
    actual = []
    while end < len(lines):
        line = lines[end]
        if line.strip() and not line.lstrip().startswith("#") and len(line) - len(line.lstrip()) <= 2:
            break
        if line.strip() and not line.lstrip().startswith("#"):
            entry = re.fullmatch(r"\s+-\s+([^\n#]+?)(?:\s+#.*)?\s*", line)
            if not entry:
                raise ValueError("Review the Whisper web asset declaration")
            actual.append(entry[1].strip().strip("\"'"))
        end += 1
    if len(actual) != len(expected) or set(actual) != expected:
        raise ValueError("Review the locked Whisper asset set before native pruning")
    for name in expected:
        path = package / name
        if path.is_symlink() or not path.is_file() or not path.resolve().is_relative_to(package.resolve()):
            raise ValueError("Whisper web asset is missing or linked")
    saved = sum((package / name).stat().st_size for name in expected)
    manifest.write_text("".join([*lines[:start], "  assets: []\n", *lines[end:]]))
    for name in expected:
        (package / name).unlink()
    return {"removed": sorted(expected), "savedBytes": saved}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("assets", type=Path)
    parser.add_argument("--remove-path", action="append", default=[])
    parser.add_argument("--remove-prefix", action="append", default=[])
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    report = prune_assets(args.assets, remove_paths=args.remove_path, remove_prefixes=args.remove_prefix)
    text = json.dumps(report, indent=2) + "\n"
    if args.report:
        if args.report.is_symlink():
            raise ValueError("Asset report cannot be a symbolic link")
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(text)
    print(text, end="")


if __name__ == "__main__":
    main()
