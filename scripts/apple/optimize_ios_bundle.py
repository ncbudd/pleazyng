#!/usr/bin/env python3
"""Reduce a staged iOS Release bundle before Xcode signs the host application.

Only copied frameworks are changed. The source/cache frameworks, external
dSYMs, code, exports, and native speech implementation are preserved. Each
changed framework is prepared and signed in a sibling directory before it
replaces the original. The receipt describes raw bundle bytes, not App Store
download bytes.
"""

from __future__ import annotations

import argparse
import base64
from collections import defaultdict
import hashlib
import json
import math
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shlex
import shutil
import struct
import subprocess
import tempfile


WEB_PREFIX = "packages/flutter_whisper_ggml/assets/web/"
WEB_ASSETS = frozenset(WEB_PREFIX + name for name in (
    "README.md", "flutter_whisper.js", "flutter_whisper.wasm",
    "flutter_whisper_worker.js",
))
RECEIPT_NAME = "pleazyng-ios-size-cleanup.json"
MIN_NOTICE_HASH_BYTES = 64 * 1024
MAX_NOTICE_HASH_BYTES = 256 * 1024**2


class BundleSizeError(ValueError):
    """The bundle cannot be safely optimized."""


class _Codec:
    """The StandardMessageCodec types used by Flutter's asset manifest.

Flutter serializes map/list/string/bool/null/integer/double values, including
aligned doubles for image DPR variants. Reject unknown types instead of
silently damaging a manifest produced by a different Flutter format.
"""

    def __init__(self, data: bytes = b""):
        self.data = data
        self.offset = 0
        self.output = bytearray()

    def take(self, length: int) -> bytes:
        if length < 0 or self.offset + length > len(self.data):
            raise BundleSizeError("Truncated Flutter asset manifest")
        result = self.data[self.offset:self.offset + length]
        self.offset += length
        return result

    def size(self) -> int:
        value = self.take(1)[0]
        return value if value < 254 else struct.unpack("<H" if value == 254 else "<I", self.take(2 if value == 254 else 4))[0]

    def read(self, depth: int = 0):
        if depth > 32:
            raise BundleSizeError("Flutter asset manifest is nested too deeply")
        tag = self.take(1)[0]
        if tag <= 2:
            return (None, True, False)[tag]
        if tag in (3, 4):
            return struct.unpack("<i" if tag == 3 else "<q", self.take(4 if tag == 3 else 8))[0]
        if tag == 6:
            self.take((-self.offset) % 8)
            value, = struct.unpack("<d", self.take(8))
            if not math.isfinite(value):
                raise BundleSizeError("Non-finite image scale in Flutter asset manifest")
            return value
        if tag == 7:
            return self.take(self.size()).decode("utf-8")
        if tag in (12, 13):
            length = self.size()
            if length > len(self.data):
                raise BundleSizeError("Invalid Flutter asset manifest collection size")
            if tag == 12:
                return [self.read(depth + 1) for _ in range(length)]
            result = {}
            for _ in range(length):
                key = self.read(depth + 1)
                if not isinstance(key, str) or key in result:
                    raise BundleSizeError("Invalid or duplicate Flutter asset manifest key")
                result[key] = self.read(depth + 1)
            return result
        raise BundleSizeError(f"Unsupported Flutter asset manifest type: {tag}")

    def put_size(self, length: int) -> None:
        if length < 254:
            self.output.append(length)
        elif length <= 65535:
            self.output.extend(b"\xfe" + struct.pack("<H", length))
        else:
            self.output.extend(b"\xff" + struct.pack("<I", length))

    def write(self, value) -> None:
        if value is None or isinstance(value, bool):
            self.output.append(0 if value is None else 1 if value else 2)
        elif isinstance(value, int):
            small = -(2 ** 31) <= value < 2 ** 31
            self.output.append(3 if small else 4)
            self.output.extend(struct.pack("<i" if small else "<q", value))
        elif isinstance(value, float):
            self.output.append(6)
            self.output.extend(b"\0" * ((-len(self.output)) % 8))
            self.output.extend(struct.pack("<d", value))
        elif isinstance(value, str):
            self.output.append(7)
            encoded = value.encode("utf-8")
            self.put_size(len(encoded))
            self.output.extend(encoded)
        elif isinstance(value, list):
            self.output.append(12)
            self.put_size(len(value))
            for item in value:
                self.write(item)
        elif isinstance(value, dict):
            self.output.append(13)
            self.put_size(len(value))
            for key, item in value.items():
                self.write(key)
                self.write(item)
        else:
            raise BundleSizeError("Unsupported Flutter asset manifest value")


def decode_manifest(data: bytes) -> dict:
    codec = _Codec(data)
    value = codec.read()
    if codec.offset != len(data) or not isinstance(value, dict):
        raise BundleSizeError("Invalid Flutter asset manifest envelope")
    return value


def encode_manifest(value: dict) -> bytes:
    codec = _Codec()
    codec.write(value)
    return bytes(codec.output)


def filtered_manifest(value: dict) -> dict:
    result = {}
    for key, variants in value.items():
        if not isinstance(key, str) or not isinstance(variants, list):
            raise BundleSizeError("Invalid Flutter asset manifest entry")
        if key in WEB_ASSETS:
            continue
        retained = []
        for variant in variants:
            asset = variant if isinstance(variant, str) else variant.get("asset") if isinstance(variant, dict) else None
            if not isinstance(asset, str):
                raise BundleSizeError("Invalid Flutter asset manifest variant")
            if asset not in WEB_ASSETS:
                retained.append(variant)
        if retained or not variants:
            result[key] = retained
    return result


def asset_changes(assets: Path) -> tuple[dict[str, bytes], list[str]]:
    """Plan all edits before deleting anything; keep binary/legacy manifests coherent."""
    if not assets.is_dir():
        return {}, []
    removed = sorted(name for name in WEB_ASSETS if (assets / name).is_file())
    edits = {}
    for name in ("AssetManifest.bin", "AssetManifest.json", "AssetManifest.bin.json"):
        path = assets / name
        if not path.is_file():
            continue
        raw = path.read_bytes()
        if name == "AssetManifest.json":
            original = json.loads(raw)
        else:
            binary = base64.b64decode(json.loads(raw), validate=True) if name.endswith(".json") else raw
            original = decode_manifest(binary)
        changed = filtered_manifest(original)
        if original == changed:
            continue
        if name == "AssetManifest.json":
            encoded = json.dumps(changed, ensure_ascii=False, separators=(",", ":")).encode()
        else:
            encoded = encode_manifest(changed)
            if name.endswith(".json"):
                encoded = json.dumps(base64.b64encode(encoded).decode("ascii")).encode()
        edits[name] = encoded
    if removed and not any((assets / name).is_file() for name in ("AssetManifest.bin", "AssetManifest.json")):
        raise BundleSizeError("Whisper web files exist without a supported Flutter asset manifest")
    return edits, removed


def _slices(data: bytes) -> list[bytes]:
    magic = data[:4]
    if magic in (b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf"):
        return [data]
    if magic not in (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf") or len(data) < 8:
        raise BundleSizeError("Expected a 64-bit iOS Mach-O framework")
    count, = struct.unpack_from(">I", data, 4)
    wide = magic == b"\xca\xfe\xba\xbf"
    record_size = 32 if wide else 20
    if not 1 <= count <= 16 or 8 + count * record_size > len(data):
        raise BundleSizeError("Invalid Mach-O architecture table")
    result = []
    for index in range(count):
        record = struct.unpack_from(">IIQQII" if wide else ">IIIII", data, 8 + index * record_size)
        offset, length = record[2:4]
        if length < 32 or offset + length > len(data):
            raise BundleSizeError("Invalid Mach-O architecture slice")
        result.append(data[offset:offset + length])
    return result


def symbol_inventory(path: Path) -> dict:
    """Count strip-safe locals and fingerprint every external symbol/export trie."""
    externals, exports, uuids = set(), set(), set()
    local_count = 0
    for data in _slices(path.read_bytes()):
        endian = "<" if data[:4] == b"\xcf\xfa\xed\xfe" else ">" if data[:4] == b"\xfe\xed\xfa\xcf" else None
        if endian is None or len(data) < 32:
            raise BundleSizeError("Unsupported Mach-O architecture slice")
        _, cpu, subtype, filetype, commands, command_bytes, _, _ = struct.unpack_from(endian + "8I", data)
        if filetype != 6 or commands > 4096 or 32 + command_bytes > len(data):
            raise BundleSizeError("Expected a valid dynamic framework Mach-O")
        arch = (cpu, subtype)
        cursor = 32
        for _ in range(commands):
            if cursor + 8 > 32 + command_bytes:
                raise BundleSizeError("Invalid Mach-O load commands")
            command, length = struct.unpack_from(endian + "II", data, cursor)
            if length < 8 or cursor + length > 32 + command_bytes:
                raise BundleSizeError("Invalid Mach-O load command length")
            if command == 2:
                if length < 24:
                    raise BundleSizeError("Truncated Mach-O symbol table command")
                symoff, count, stroff, strsize = struct.unpack_from(endian + "4I", data, cursor + 8)
                if symoff + count * 16 > len(data) or stroff + strsize > len(data):
                    raise BundleSizeError("Invalid Mach-O symbol table bounds")
                strings = data[stroff:stroff + strsize]
                for offset in range(symoff, symoff + count * 16, 16):
                    index, kind, section, description, value = struct.unpack_from(endian + "IBBHQ", data, offset)
                    if index >= len(strings):
                        raise BundleSizeError("Invalid Mach-O symbol name offset")
                    end = strings.find(b"\0", index)
                    if end < 0:
                        raise BundleSizeError("Unterminated Mach-O symbol name")
                    # Apple's linker retains an N_OPT toolchain marker even in
                    # otherwise stripped dylibs. It is not useful debug data.
                    if kind == 0x3c:
                        continue
                    if kind & 0xe0 or not kind & 1:
                        local_count += 1
                    else:
                        externals.add((arch, strings[index:end], kind, section, description, value))
            elif command in (0x22, 0x80000022, 0x80000033):
                field_offset = 40 if command in (0x22, 0x80000022) else 8
                if length < field_offset + 8:
                    raise BundleSizeError("Truncated Mach-O export command")
                offset, size = struct.unpack_from(endian + "II", data, cursor + field_offset)
                if offset + size > len(data):
                    raise BundleSizeError("Invalid Mach-O export trie bounds")
                exports.add((arch, hashlib.sha256(data[offset:offset + size]).digest()))
            elif command == 0x1b:
                if length != 24:
                    raise BundleSizeError("Invalid Mach-O UUID command")
                uuids.add((arch, data[cursor + 8:cursor + 24]))
            cursor += length
    return {"local_count": local_count, "externals": externals, "exports": exports, "uuids": uuids}


def _run(arguments: list[str]) -> bytes:
    return subprocess.run(arguments, check=True, capture_output=True).stdout


def _entitlements(framework: Path) -> dict:
    result = subprocess.run(["codesign", "--display", "--entitlements", ":-", str(framework)], capture_output=True)
    if result.returncode:
        if b"not signed at all" in result.stderr:
            return {}
        raise subprocess.CalledProcessError(result.returncode, result.args, result.stdout, result.stderr)
    if not result.stdout.strip():
        return {}
    value = plistlib.loads(result.stdout)
    if not isinstance(value, dict):
        raise BundleSizeError("Framework entitlements are not a dictionary")
    return value


def _signature_identifier(framework: Path) -> str | None:
    result = subprocess.run(
        ["codesign", "--display", "--verbose=4", str(framework)],
        capture_output=True, text=True,
    )
    if result.returncode:
        if "not signed at all" in result.stderr:
            return None
        raise subprocess.CalledProcessError(
            result.returncode, result.args, result.stdout, result.stderr,
        )
    match = re.search(r"(?m)^Identifier=(.+)$", result.stderr)
    if not match:
        raise BundleSizeError(f"Framework signature has no identifier: {framework.name}")
    return match.group(1)


def _is_ad_hoc_signature(framework: Path) -> bool:
    result = subprocess.run(
        ["codesign", "--display", "--verbose=4", str(framework)],
        capture_output=True, text=True,
    )
    if result.returncode:
        if "not signed at all" in result.stderr:
            return False
        raise subprocess.CalledProcessError(
            result.returncode, result.args, result.stdout, result.stderr,
        )
    return re.search(r"(?m)^Signature=adhoc\s*$", result.stderr) is not None


def _embedded_plist_seal(binary: Path, actual: bytes) -> str:
    """Read special slot -1 directly when codesign omits verbose slot details."""
    if __package__:
        from . import macho_size as macho
    else:
        import macho_size as macho

    algorithms = {1: "sha1", 2: "sha256", 3: "sha256", 4: "sha384"}
    seals = []
    for _, image in macho._slices(memoryview(binary.read_bytes())):
        endian, wide = macho.THIN_FORMATS[bytes(image[:4])]
        count, length = macho._unpack(endian + "II", image, 16)
        commands = macho._range(image, 32 if wide else 28, length)
        offset = 0
        signature = None
        for _ in range(count):
            command, size = macho._unpack(endian + "II", commands, offset)
            if size < 8 or offset + size > length:
                raise BundleSizeError("Invalid signed Mach-O load command")
            if command == 0x1D:  # LC_CODE_SIGNATURE
                if size != 16 or signature is not None:
                    raise BundleSizeError("Invalid Mach-O code signature command")
                signature = macho._range(image, *macho._unpack(endian + "II", commands, offset + 8))
            offset += size
        if signature is None:
            raise BundleSizeError("Missing embedded framework signature")
        magic, total, entries = macho._unpack(">III", signature)
        if magic != 0xFADE0CC0 or total > len(signature) or 12 + entries * 8 > total:
            raise BundleSizeError("Invalid embedded signature index")
        primary = False
        for index in range(entries):
            kind, start = macho._unpack(">II", signature, 12 + 8 * index)
            if kind != 0 and not 0x1000 <= kind < 0x1005:
                continue
            primary |= kind == 0
            magic, size = macho._unpack(">II", signature, start)
            if magic != 0xFADE0C02 or size < 44 or start + size > total:
                raise BundleSizeError("Invalid framework CodeDirectory")
            directory = macho._range(signature, start, size)
            hashes, _, special = macho._unpack(">III", directory, 16)
            width, hash_type = macho._unpack(">BB", directory, 36)
            algorithm = algorithms.get(hash_type)
            if not algorithm or special < 1 or hashes - special * width < 44:
                raise BundleSizeError("Missing Info.plist seal")
            digest = hashlib.new(algorithm, actual).digest()
            if hash_type == 3:
                digest = digest[:20]
            if width != len(digest) or macho._range(directory, hashes - width, width) != digest:
                raise BundleSizeError(f"Signature does not seal the current Info.plist bytes: {binary.name}")
            seals.append(f"{algorithm}:{digest.hex()}")
        if not primary:
            raise BundleSizeError("Missing primary framework CodeDirectory")
    return seals[0]


def _verify_info_plist_seal(framework: Path) -> str:
    """Require the framework signature to bind its actual Info.plist bytes."""
    info_path = framework / "Info.plist"
    if not info_path.is_file():
        versioned_info = framework / "Resources/Info.plist"
        if not versioned_info.is_file():
            raise BundleSizeError(f"Signed framework has no Info.plist: {framework.name}")
        info_path = versioned_info
    result = subprocess.run(
        ["codesign", "--display", "--verbose=6", str(framework)],
        capture_output=True, text=True,
    )
    if result.returncode:
        raise subprocess.CalledProcessError(
            result.returncode, result.args, result.stdout, result.stderr,
        )
    output = result.stdout + result.stderr
    algorithms = {"sha1": "sha1", "sha256": "sha256", "sha384": "sha384"}
    hash_types = re.findall(r"(?m)^Hash type=(sha1|sha256|sha384) size=(\d+)\s*$", output)
    plist_slots = re.findall(r"(?m)^-1=([0-9a-fA-F]+)\s*$", output)
    actual = info_path.read_bytes()
    if not hash_types or not plist_slots:
        executable = plistlib.loads(actual)["CFBundleExecutable"]
        return _embedded_plist_seal(framework / executable, actual)
    for (algorithm, size), slot in zip(hash_types, plist_slots):
        if len(slot) != int(size) * 2:
            continue
        expected = hashlib.new(algorithms[algorithm], actual).hexdigest()
        if slot.lower() == expected.lower():
            return f"{algorithm}:{expected}"
    raise BundleSizeError(
        f"Signature does not seal the current Info.plist bytes: {framework.name}"
    )


def _bundle_bytes(path: Path) -> int:
    return sum(item.stat().st_size for item in path.rglob("*") if item.is_file() and not item.is_symlink())


def _is_source_notice(path: str) -> bool:
    parts = PurePosixPath(path).parts
    return (
        any(part in {"notices", "romm-notices", "PleazyngRommNotices.bundle", "build-recipe", "licenses"}
            or part.endswith("-notices") for part in parts)
        or "/tools/dv/sources/" in "/" + path
        or "/data/experimental-dv/sources/" in "/" + path
    )


def _file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def deduplicate_identical_source_notices(app: Path) -> list[dict]:
    """Keep one exact copy of each substantial source notice in the app bundle.

    Prefer Flutter's app-level license assets because the in-app license screen
    reads those resources directly. Remove only byte-identical copies before
    Xcode signs the completed app.
    """
    app_root = app.resolve(strict=True)
    groups: dict[tuple[int, str], list[Path]] = defaultdict(list)
    for path in sorted(app.rglob("*")):
        if path.is_symlink() or not path.is_file():
            continue
        relative = path.relative_to(app).as_posix()
        if not _is_source_notice(relative):
            continue
        size = path.stat().st_size
        if MIN_NOTICE_HASH_BYTES <= size <= MAX_NOTICE_HASH_BYTES:
            groups[(size, _file_sha256(path))].append(path)

    removed_notices = []
    for (size, digest), paths in sorted(groups.items()):
        if len(paths) < 2:
            continue
        ordered = sorted(paths, key=lambda path: (
            0 if "/Frameworks/App.framework/flutter_assets/assets/licenses/" in path.as_posix() else 1,
            path.relative_to(app).as_posix(),
        ))
        kept = ordered[0]
        removed = []
        for path in ordered[1:]:
            resolved = path.resolve(strict=True)
            if (path.is_symlink() or not path.is_file() or resolved.parent != path.parent.resolve(strict=True)
                    or not resolved.is_relative_to(app_root)):
                raise BundleSizeError(f"Refusing to remove an unsafe duplicate source notice: {path}")
            if path.stat().st_size != size or _file_sha256(path) != digest:
                raise BundleSizeError(f"Duplicate source notice changed while packaging: {path}")
            path.unlink()
            removed.append(path.relative_to(app).as_posix())
        if removed:
            removed_notices.append({
                "sha256": digest,
                "bytes_removed": size * len(removed),
                "kept": kept.relative_to(app).as_posix(),
                "removed": removed,
            })
    return removed_notices


def _check_paths(framework: Path, *, versioned: bool = False) -> None:
    # iOS frameworks are flat bundles. Never follow a link into a package cache,
    # another build product, or the host's filesystem during a packaging edit.
    if framework.is_symlink():
        raise BundleSizeError(f"Refusing to modify a symlinked iOS framework: {framework.name}")
    for path in framework.rglob("*"):
        if path.is_symlink() and (not versioned or not path.resolve(strict=True).is_relative_to(framework.resolve())):
            raise BundleSizeError(f"Refusing to modify a symlinked iOS framework: {framework.name}")


def runtime_fingerprints(path: Path) -> list:
    # Strip must not alter any loaded code/data section, even if exports match.
    if __package__:
        from .macho_size import inspect_native_binary
    else:
        from macho_size import inspect_native_binary
    return [(row["architecture"], row["runtime_sections_sha256"])
            for row in inspect_native_binary(path.read_bytes())["slices"]]


def optimize_framework(framework: Path, *, identity: str | None, keychain: str | None,
                       versioned: bool = False, symbol_dir: Path | None = None) -> dict | None:
    _check_paths(framework, versioned=versioned)
    info_path = framework / "Info.plist"
    if versioned and not info_path.is_file():
        info_path = framework / "Resources/Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    executable = info.get("CFBundleExecutable")
    bundle_identifier = info.get("CFBundleIdentifier")
    if not isinstance(executable, str) or not executable or Path(executable).name != executable:
        raise BundleSizeError(f"Invalid framework executable: {framework.name}")
    if not isinstance(bundle_identifier, str) or not bundle_identifier:
        raise BundleSizeError(f"Invalid framework bundle identifier: {framework.name}")
    binary = (framework / executable).resolve(strict=True)
    original = symbol_inventory(binary)
    original_runtime = runtime_fingerprints(binary) if original["local_count"] else None
    assets_relative = Path("Resources/flutter_assets" if versioned else "flutter_assets")
    edits, removed = asset_changes(framework / assets_relative) if framework.name == "App.framework" else ({}, [])
    identifier_mismatch = identity is not None and _signature_identifier(framework) != bundle_identifier
    ad_hoc_signature = identity not in (None, "-") and _is_ad_hoc_signature(framework)
    if not original["local_count"] and not edits and not removed and not identifier_mismatch and not ad_hoc_signature:
        return None
    before = _bundle_bytes(framework)
    entitlements = _entitlements(framework)
    application = next((parent for parent in framework.parents if parent.suffix == ".app"), None)
    staging_parent = application.parent if application is not None else framework.parent
    if symbol_dir is not None and application is not None and symbol_dir.resolve().is_relative_to(application.resolve()):
        raise BundleSizeError("Debug symbols must stay outside the application bundle")
    with tempfile.TemporaryDirectory(prefix=".pleazyng-size-", dir=staging_parent) as temporary:
        work = Path(temporary)
        staged = work / framework.name
        shutil.copytree(framework, staged, symlinks=versioned)
        staged_binary = staged / binary.relative_to(framework.resolve())
        removed_symbols = 0
        if original["local_count"]:
            stripped = work / "stripped-binary"
            _run(["xcrun", "strip", "-S", "-x", "-o", str(stripped), str(staged_binary)])
            stripped.chmod(staged_binary.stat().st_mode & 0o777)
            current = symbol_inventory(stripped)
            if (current["local_count"] > original["local_count"]
                    or any(current[key] != original[key] for key in ("externals", "exports", "uuids"))):
                raise BundleSizeError(f"Strip changed public symbols, exports or UUID: {framework.name}")
            if runtime_fingerprints(stripped) != original_runtime:
                raise BundleSizeError(f"Strip changed loaded code/data sections: {framework.name}")
            removed_symbols = original["local_count"] - current["local_count"]
            # The linker may retain local symbols required by relocations. If
            # strip leaves the bytes unchanged, avoid pointless re-signing on
            # an incremental build while still applying any resource edits.
            if (stripped.read_bytes() == staged_binary.read_bytes() and not edits and not removed
                    and not identifier_mismatch and not ad_hoc_signature):
                return None
            if symbol_dir is not None and stripped.read_bytes() != staged_binary.read_bytes():
                source_sha256 = hashlib.sha256(binary.read_bytes()).hexdigest()
                archive = symbol_dir / framework.name / (source_sha256 + ".unstripped")
                archive.parent.mkdir(parents=True, exist_ok=True)
                if archive.exists() and hashlib.sha256(archive.read_bytes()).hexdigest() != source_sha256:
                    raise BundleSizeError("External native symbol archive changed")
                if not archive.exists():
                    shutil.copy2(binary, archive)
            stripped.replace(staged_binary)
        assets = staged / assets_relative
        for name, contents in edits.items():
            (assets / name).write_bytes(contents)
        for name in removed:
            (assets / name).unlink()
        if identity is not None:
            # Build a fresh CodeDirectory after replacing the executable. Do
            # not preserve signature metadata from an upstream or ad-hoc
            # signature; the signing tool must bind this bundle's Info.plist.
            sign = ["codesign", "--force", "--sign", identity, "--identifier", bundle_identifier,
                    "--timestamp=none", "--generate-entitlement-der"]
            if keychain:
                sign += ["--keychain", keychain]
            if entitlements:
                entitlement_file = work / "entitlements.plist"
                entitlement_file.write_bytes(plistlib.dumps(entitlements))
                sign += ["--entitlements", str(entitlement_file)]
            _run([*sign, str(staged)])
            _run(["codesign", "--verify", "--strict", str(staged)])
            info_plist_seal = _verify_info_plist_seal(staged)
            if _signature_identifier(staged) != bundle_identifier:
                raise BundleSizeError(f"Re-signing did not restore the framework bundle identifier: {framework.name}")
            if _entitlements(staged) != entitlements:
                raise BundleSizeError(f"Re-signing changed framework entitlements: {framework.name}")
        elif _signature_identifier(staged) is not None:
            # This artifact explicitly disables signing. Remove an invalidated
            # upstream signature; a later signed distribution signs its own copy.
            _run(["codesign", "--remove-signature", str(staged)])
        signed = symbol_inventory(staged_binary)
        if any(signed[key] != original[key] for key in ("externals", "exports", "uuids")):
            raise BundleSizeError(f"Re-signing changed framework exports or UUID: {framework.name}")
        after = _bundle_bytes(staged)
        # The staging directory is a sibling on the same volume, outside the
        # host app. Restore the original if installing the signed copy fails.
        backup = work / "original-framework"
        framework.rename(backup)
        try:
            staged.rename(framework)
        except BaseException:
            backup.rename(framework)
            raise
    return {"framework": framework.name, "bytes_before": before, "bytes_after": after,
            "raw_bytes_removed": before - after, "local_symbols_removed": removed_symbols,
            "removed_assets": removed, "rewritten_manifests": sorted(edits),
            "signature_identifier_repaired": identifier_mismatch,
            "ad_hoc_signature_repaired": ad_hoc_signature,
            "exports_preserved": True, "uuid_preserved": True,
            "runtime_sections_preserved": True, "signature_verified": identity is not None,
            "info_plist_seal": info_plist_seal if identity is not None else None}


def optimize_bundle(app: Path, *, identity: str, keychain: str | None = None) -> dict:
    if not identity or identity == "-":
        raise BundleSizeError("A real iOS signing identity is required before modifying frameworks")
    if not app.is_dir() or app.suffix != ".app" or app.is_symlink():
        raise BundleSizeError("Expected the current Xcode app build product")
    frameworks = app / "Frameworks"
    if not frameworks.is_dir() or frameworks.is_symlink():
        raise BundleSizeError("Expected the current Xcode Frameworks directory")
    info = plistlib.loads((app / "Info.plist").read_bytes())
    before = _bundle_bytes(app)
    deduplicated_notices = deduplicate_identical_source_notices(app)
    changes = []
    for framework in sorted(frameworks.glob("*.framework")):
        result = optimize_framework(framework, identity=identity, keychain=keychain)
        if result is not None:
            changes.append(result)
    after = _bundle_bytes(app)
    return {"schema_version": 1, "platform": "ios", "scope": "staged_frameworks_before_host_signing",
            "app_bundle_id": info.get("CFBundleIdentifier"),
            "app_version": info.get("CFBundleShortVersionString"), "app_build": info.get("CFBundleVersion"),
            "bytes_before": before, "bytes_after": after, "raw_bytes_removed": before - after,
            "deduplicated_source_notices": deduplicated_notices,
            "app_store_download_verified": False, "frameworks": changes}


def xcode_phase(environment: dict[str, str]) -> dict:
    if (environment.get("CONFIGURATION") != "Release" or environment.get("PLATFORM_NAME") != "iphoneos"
            or environment.get("CODE_SIGNING_ALLOWED") == "NO"):
        return {"schema_version": 1, "skipped": "Only signed iOS Release products are optimized"}
    required = ("TARGET_BUILD_DIR", "WRAPPER_NAME", "DERIVED_FILE_DIR", "EXPANDED_CODE_SIGN_IDENTITY")
    if any(not environment.get(key) for key in required):
        raise BundleSizeError("Xcode did not provide the app product, receipt directory or signing identity")
    if Path(environment["WRAPPER_NAME"]).name != environment["WRAPPER_NAME"]:
        raise BundleSizeError("Invalid Xcode app product name")
    flags = shlex.split(environment.get("OTHER_CODE_SIGN_FLAGS", ""))
    keychain = None
    for index, flag in enumerate(flags):
        if flag == "--keychain":
            if index + 1 == len(flags):
                raise BundleSizeError("Missing Xcode signing keychain path")
            keychain = flags[index + 1]
        elif flag.startswith("--keychain="):
            keychain = flag.split("=", 1)[1]
    app = Path(environment["TARGET_BUILD_DIR"]) / environment["WRAPPER_NAME"]
    destination = Path(environment.get("PLEAZYNG_SIZE_RECEIPT_PATH") or
                       str(Path(environment["DERIVED_FILE_DIR"]) / RECEIPT_NAME))
    if destination.resolve().is_relative_to(app.resolve()):
        raise BundleSizeError("The size receipt must stay outside the signed app bundle")
    report = optimize_bundle(app, identity=environment["EXPANDED_CODE_SIGN_IDENTITY"], keychain=keychain)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(report, indent=2) + "\n")
    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--xcode-phase", action="store_true", required=True)
    parser.parse_args()
    try:
        print(json.dumps(xcode_phase(dict(os.environ)), indent=2))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"iOS bundle size cleanup failed: {error}") from error
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
