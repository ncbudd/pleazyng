#!/usr/bin/env python3
"""Create an architecture-specific signing input from a universal macOS app.

Every Mach-O image must contain the selected architecture. The selected slice
is copied byte for byte, including its UUID; assets, licenses, corresponding
sources and internal framework links are preserved. The result must pass the
normal complete app signing/notarization pipeline before distribution.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import struct
import tempfile

if __package__:
    from . import macho_size
else:
    import macho_size


ARCHITECTURES = ("arm64", "x86_64")


def sha256(data: bytes | memoryview) -> str:
    return hashlib.sha256(data).hexdigest()


def slice_identity(part: memoryview) -> dict:
    """Bounded identity check without changing or reserializing Mach-O data."""
    magic = bytes(part[:4])
    if magic not in macho_size.THIN_FORMATS:
        raise ValueError("Expected a Mach-O image inside the universal app")
    endian, wide = macho_size.THIN_FORMATS[magic]
    header_size = 32 if wide else 28
    if len(part) < header_size:
        raise ValueError("Truncated Mach-O header")
    _, cpu, subtype, filetype, count, command_bytes, _ = struct.unpack_from(endian + "7I", part)
    if not 0 < count <= 4096 or header_size + command_bytes > len(part) or filetype not in (2, 6, 8):
        raise ValueError("Invalid executable Mach-O image in the app bundle")
    platform, uuid, cursor = None, None, header_size
    for _ in range(count):
        if cursor + 8 > header_size + command_bytes:
            raise ValueError("Truncated Mach-O load command")
        command, length = struct.unpack_from(endian + "II", part, cursor)
        if length < 8 or cursor + length > header_size + command_bytes:
            raise ValueError("Invalid Mach-O load command size")
        if command == 0x32:
            if length < 24:
                raise ValueError("Truncated Mach-O platform command")
            platform = struct.unpack_from(endian + "I", part, cursor + 8)[0]
        elif command == 0x24:
            if length < 16:
                raise ValueError("Truncated Mach-O macOS deployment command")
            platform = 1
        elif command == 0x1b:
            if length != 24 or uuid is not None:
                raise ValueError("Invalid Mach-O UUID command")
            uuid = bytes(part[cursor + 8:cursor + 24]).hex()
        cursor += length
    if cursor != header_size + command_bytes or platform != 1:
        raise ValueError("A thin macOS installer may contain only macOS executable images")
    return {"architecture": macho_size._architecture(cpu, subtype), "uuid": uuid,
            "filetype": filetype, "sha256": sha256(part), "bytes": len(part)}


def selected_slice(data: bytes, architecture: str) -> tuple[bytes, dict]:
    if architecture not in ARCHITECTURES:
        raise ValueError("Choose arm64 or x86_64")
    slices = [(part, slice_identity(part)) for _, part in macho_size._slices(memoryview(data))]
    names = [identity["architecture"] for _, identity in slices]
    if len(set(names)) != len(names) or names.count(architecture) != 1:
        raise ValueError(f"Missing or ambiguous {architecture} slice; available architectures: {names}")
    part, identity = next((part, identity) for part, identity in slices if identity["architecture"] == architecture)
    return bytes(part), {"source_architectures": names, "source_bytes": len(data),
                         "source_sha256": sha256(data), "selected_slice": identity}


def inventory(app: Path) -> tuple[dict[str, dict], dict[str, str]]:
    # Compare resolved targets against the same physical root even when the
    # build directory is a symlink to local APFS scratch.
    app = app.resolve(strict=True)
    files, links = {}, {}
    for path in sorted(app.rglob("*")):
        relative = path.relative_to(app).as_posix()
        if path.is_symlink():
            if not path.resolve(strict=True).is_relative_to(app):
                raise ValueError(f"App bundle contains an external symlink: {relative}")
            links[relative] = os.readlink(path)
        elif path.is_file():
            if path.stat().st_size > macho_size.MAX_BINARY_BYTES:
                raise ValueError(f"App file exceeds the bounded packaging input: {relative}")
            with path.open("rb") as stream:
                magic = stream.read(4)
            files[relative] = {"bytes": path.stat().st_size, "macho": magic in macho_size.MACHO_MAGICS}
        elif not path.is_dir():
            raise ValueError(f"App bundle contains a special file: {relative}")
    if not any(row["macho"] for row in files.values()):
        raise ValueError("App bundle contains no native executable images")
    return files, links


def thin_app(source: Path, destination: Path, architecture: str) -> dict:
    if source.is_symlink() or not source.is_dir() or source.suffix != ".app":
        raise ValueError("Expected a real source .app bundle")
    source = source.resolve(strict=True)
    destination = destination.absolute()
    if destination.suffix != ".app" or destination.exists() or destination.is_symlink():
        raise ValueError("Use a new destination .app path for the architecture-specific signing input")
    if destination.resolve().is_relative_to(source) or source.is_relative_to(destination.resolve()):
        raise ValueError("Source and destination app bundles must be separate")
    files, links = inventory(source)
    # Preflight every image before creating an output. An architecture-specific
    # helper/backend cannot silently disappear from the universal distribution.
    images = {}
    for relative, row in files.items():
        if row["macho"]:
            _, images[relative] = selected_slice((source / relative).read_bytes(), architecture)
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".pleazyng-thin-", dir=destination.parent) as temporary:
        staged = Path(temporary) / destination.name
        shutil.copytree(source, staged, symlinks=True)
        for relative, row in images.items():
            path = staged / relative
            selected, copied = selected_slice(path.read_bytes(), architecture)
            if copied != row:
                raise ValueError(f"Source image changed while copying: {relative}")
            if len(selected) != row["source_bytes"]:
                mode = stat.S_IMODE(path.stat().st_mode)
                path.chmod(mode | stat.S_IWUSR)
                path.write_bytes(selected)
                path.chmod(mode)
            if slice_identity(memoryview(path.read_bytes())) != row["selected_slice"]:
                raise ValueError(f"Selected architecture payload changed: {relative}")
        after, after_links = inventory(staged)
        if files.keys() != after.keys() or links != after_links:
            raise ValueError("Architecture packaging changed the app file/link inventory")
        for relative, row in files.items():
            if not row["macho"] and (source / relative).read_bytes() != (staged / relative).read_bytes():
                raise ValueError(f"Architecture packaging changed an app resource: {relative}")
        before_bytes = sum(row["bytes"] for row in files.values())
        after_bytes = sum(row["bytes"] for row in after.values())
        report = {"schema_version": 1, "architecture": architecture,
                  "source_app": str(source), "destination_app": str(destination),
                  "source_file_bytes": before_bytes, "output_file_bytes": after_bytes,
                  "removed_file_bytes": before_bytes - after_bytes,
                  "resources_and_links_preserved": True, "source_unchanged": True,
                  "requires_signing_and_notarization": True, "images": images}
        staged.rename(destination)
    return report


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--destination", type=Path, required=True)
    parser.add_argument("--architecture", choices=ARCHITECTURES, required=True)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    if args.report.absolute().is_relative_to(args.destination.absolute()) or args.report.resolve().is_relative_to(args.source.resolve()):
        parser.error("Write the packaging receipt outside both app bundles")
    report = thin_app(args.source, args.destination, args.architecture)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + "\n")
    print(f"Created {args.architecture} signing input: {report['source_file_bytes']} -> "
          f"{report['output_file_bytes']} file bytes; complete signing/notarization is required")


if __name__ == "__main__":
    main()
