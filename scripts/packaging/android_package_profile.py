#!/usr/bin/env python3
"""Build Android's native asset stage and profile-specific plugin registrant.

The ordinary package retains every native feature. The separate Automotive
Music distribution omits only consumers that its Dart/native entry points do
not register. Neither operation changes Flutter's generated source or pub cache.
"""
from __future__ import annotations

import argparse
from collections.abc import Iterable
import fnmatch
import hashlib
import importlib.util
import json
import lzma
import os
from pathlib import Path
import re
import shutil
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
PROFILE = ROOT / "android/automotive-package-profile.json"
_spec = importlib.util.spec_from_file_location("native_flutter_assets", Path(__file__).with_name("native_flutter_assets.py"))
assets_module = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(assets_module)


def profile() -> dict:
    value = json.loads(PROFILE.read_text())
    if value.get("schemaVersion") != 1:
        raise ValueError("Unsupported Android package profile")
    plugins = value.get("excludedPlugins")
    if (not isinstance(plugins, list) or len(plugins) != len(set(plugins))
            or any(not re.fullmatch(r"[a-z][a-z0-9_]*", name) for name in plugins)):
        raise ValueError("Invalid Automotive plugin list")
    return value


# Flutter owns this template. A changed template must be reviewed before native
# dependencies can be removed, or a catch block could hide a missing plugin.
REGISTRATION = re.compile(
    r'(?m)^    try \{\n'
    r'      flutterEngine\.getPlugins\(\)\.add\(new (?P<class>[\w.]+)\(\)\);\n'
    r'    \} catch \(Exception e\) \{\n'
    r'      Log\.e\(TAG, "Error registering plugin (?P<plugin>[a-z][a-z0-9_]*), (?P=class)", e\);\n'
    r'    \}\n'
)


def filter_registrant(source: str, excluded: set[str]) -> tuple[str, list[str]]:
    if (not re.search(r"public (?:final )?class GeneratedPluginRegistrant\s*\{", source)
            or "package io.flutter.plugins;" not in source):
        raise ValueError("Unrecognized Flutter plugin registrant")
    matches = list(REGISTRATION.finditer(source))
    if source.count("flutterEngine.getPlugins().add(") != len(matches):
        raise ValueError("Flutter plugin registration template changed; review the Automotive profile")
    names = [match["plugin"] for match in matches]
    if len(set(names)) != len(names):
        raise ValueError("Duplicate Flutter plugin registrations")
    removed = sorted(set(names) & excluded)
    return REGISTRATION.sub(lambda match: "" if match["plugin"] in excluded else match[0], source), removed


def write_registrant(source: Path, output: Path) -> dict:
    if source.is_symlink() or not source.is_file() or source.stat().st_size > 1024 * 1024:
        raise ValueError("Expected Flutter's regular generated registrant")
    if source.resolve() == output.resolve() or output.is_symlink():
        raise ValueError("Registrant output must be a separate regular build file")
    filtered, removed = filter_registrant(source.read_text(), set(profile()["excludedPlugins"]))
    output.parent.mkdir(parents=True, exist_ok=True)
    candidate = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=output.parent, delete=False) as stream:
            candidate = Path(stream.name)
            stream.write(filtered)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(candidate, output)
    finally:
        if candidate is not None:
            candidate.unlink(missing_ok=True)
    return {"excludedPluginRegistrations": removed}


def stream_sha256(source) -> str:
    # Android builds also run on Python 3.10.
    digest = hashlib.sha256()
    for block in iter(lambda: source.read(1024 * 1024), b""):
        digest.update(block)
    return digest.hexdigest()


def pack_litecore(stage: Path) -> int:
    """Pack private Samsung assets only. JNI libraries remain Android-managed."""
    root = stage / "litert/samsung"
    folder = root / "litecore/lib/arm64-v8a"
    if not folder.is_dir():
        return 0
    index = folder / "packed.json"
    if index.exists() or any(folder.glob("*.so.xz")):
        raise ValueError("Expected an unpacked Samsung runtime")
    hashes = {}
    for line in (root / "SHA256SUMS").read_text().splitlines():
        if line.strip():
            digest, name = line.split(maxsplit=1)
            hashes[name.removeprefix("*").removeprefix("./")] = digest.lower()
    packed, saved = {}, 0
    for library in sorted(folder.glob("*.so")):
        size = library.stat().st_size
        if not 128 * 1024 <= size <= 64 * 1024**2:
            continue
        target = library.with_suffix(".so.xz")
        with library.open("rb") as source, lzma.open(
            target, "wb", format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC64,
            filters=[{"id": lzma.FILTER_LZMA2, "preset": 6, "dict_size": 4 * 1024**2}],
        ) as stream:
            shutil.copyfileobj(source, stream, 65536)
        if target.stat().st_size >= size:
            target.unlink()
            continue
        with lzma.open(target, "rb") as decoded:
            digest = stream_sha256(decoded)
        if digest != hashes.get(library.relative_to(root).as_posix()):
            raise ValueError(f"Samsung runtime pack failed checksum verification: {library.name}")
        with target.open("rb") as source:
            packed[library.name] = {"bytes": size, "packedBytes": target.stat().st_size,
                                    "sha256": stream_sha256(source)}
        saved += size - target.stat().st_size
        library.unlink()
    if packed:
        index.write_text(json.dumps(packed, sort_keys=True, separators=(",", ":")))
        saved -= index.stat().st_size
    return saved


def stage_assets(source: Path, output: Path, *, automotive: bool, native_validation: bool = False) -> dict:
    source, output = Path(source), Path(output)
    if (source.is_symlink() or not source.is_dir() or output.is_symlink()
            or (output.exists() and not output.is_dir())
            or source.resolve() == output.resolve()
            or source.resolve().is_relative_to(output.resolve())
            or output.resolve().is_relative_to(source.resolve())):
        raise ValueError("Android assets require separate regular input/output trees")
    entries = list(source.rglob("*"))
    if len(entries) > 100_000 or any(entry.is_symlink() or not (entry.is_file() or entry.is_dir()) for entry in entries):
        raise ValueError("Android asset stage contains links or special files")
    selected = profile() if automotive else {}
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".android-assets-", dir=output.parent) as temporary:
        stage = Path(temporary) / "assets"
        shutil.copytree(source, stage)
        flutter = stage / "flutter_assets"
        has_flutter = flutter.is_dir() and any((flutter / name).is_file()
                                              for name in ("AssetManifest.bin", "AssetManifest.json"))
        if not has_flutter:
            if not native_validation:
                raise ValueError("Android merged assets do not contain a complete Flutter asset bundle")
            # Only the explicit native-validation Debug task sets this flag.
            # Keep native test fixtures intact without manufacturing Dart output.
            result = {"schemaVersion": 1, "removed": [], "manifestsUpdated": [], "savedBytes": 0,
                      "nativeValidationWithoutFlutter": True}
        else:
            result = assets_module.prune_assets(
                flutter, remove_paths=selected.get("removedFlutterPaths", ()),
                remove_prefixes=selected.get("removedFlutterPrefixes", ()),
            )
        if not automotive and has_flutter:
            result["liteCoreSavedBytes"] = pack_litecore(stage)
            result["savedBytes"] += result["liteCoreSavedBytes"]
        backup = Path(temporary) / "previous"
        if output.exists():
            os.replace(output, backup)
        try:
            os.replace(stage, output)
        except BaseException:
            if backup.exists():
                os.replace(backup, output)
            raise
    result["profile"] = "automotive-music" if automotive else "full"
    return result


# Verify the final artifact, not just its dependency declarations. This catches
# transitive AARs, stale build trees and future plugin packaging changes.
_AUDIO_LIBRARIES = frozenset({
    "libmpv.so", "libplayer.so", "libavcodec.so", "libavformat.so", "libavutil.so",
    "libswresample.so", "libffmpegJNI.so",
})
_REMOVED_NATIVE_FAMILIES = (
    "libLiteRt*.so*", "libLiteCore*.so*", "libplezy_litert_motion.so", "libQnn*.so*",
    "libopenvino*.so*", "libtbb*.so*", "libhwloc*.so*", "libdovi_bridge.so",
    "lib*_libretro.so", "libplezy_retro*.so", "libmoonlight*.so", "libplezy_steam.so",
    "libmilkrust*.so", "libplezy_milkrust*.so", "libflutter_whisper*.so",
    "libonnxruntime*.so*", "libsherpa-onnx*.so*", "libtranslate_jni.so",
    "libmlkit_google_ocr_pipeline.so", "libpdfium.so", "libpdfrx_pdfium_gate.so",
)
_NATIVE_ASSET_PREFIXES = ("litert/", "anvil/", "romm-notices/", "visualizer/", "mlkit-google-ocr-models/")
_LIBRARY_PATH = re.compile(r"^(?:[^/]+/)?lib/(?P<abi>[^/]+)/(?P<library>[^/]+\.so(?:\.[^/]+)?)$")
_ASSET_PATH = re.compile(r"^(?:[^/]+/)?assets/(?P<asset>.+)$")


def automotive_payload_violations(names: Iterable[str]) -> list[str]:
    """Report removed consumers or incomplete audio runtimes in APK/AAB names.

    Required audio libraries are checked for every ABI represented by a native
    library, including partially staged ABIs. Names can include AAB module roots.
    Callers must pass the complete archive inventory, before report truncation.
    """
    violations, by_abi = [], {}
    selected = profile()
    exact = set(selected["removedFlutterPaths"]) | set(assets_module.codec.WEB_ASSETS)
    prefixes = tuple(selected["removedFlutterPrefixes"])
    for name in names:
        if (not isinstance(name, str) or not name or "\\" in name or name.startswith("/")
                or any(part in {".", "..", ""} for part in name.rstrip("/").split("/"))):
            violations.append(f"Invalid Android package entry: {name!r}")
            continue
        basename = name.rsplit("/", 1)[-1]
        if any(fnmatch.fnmatchcase(basename, pattern) for pattern in _REMOVED_NATIVE_FAMILIES):
            violations.append(f"Automotive package contains an excluded native consumer: {name}")
        library = _LIBRARY_PATH.fullmatch(name)
        if library:
            by_abi.setdefault(library["abi"], set()).add(library["library"])
        asset = _ASSET_PATH.fullmatch(name)
        if not asset:
            continue
        relative = asset["asset"]
        if relative.startswith(_NATIVE_ASSET_PREFIXES):
            violations.append(f"Automotive package contains excluded native assets: {name}")
        if relative.startswith("flutter_assets/"):
            flutter_name = relative.removeprefix("flutter_assets/")
            if flutter_name in exact or flutter_name.startswith(prefixes):
                violations.append(f"Automotive package contains an excluded Flutter asset: {name}")
    if not by_abi:
        violations.append("Automotive package contains no native audio runtime")
    for abi, libraries in sorted(by_abi.items()):
        missing = sorted(_AUDIO_LIBRARIES - libraries)
        if missing:
            violations.append(f"Automotive {abi} audio runtime is incomplete: {', '.join(missing)}")
    return sorted(set(violations))


def verify_automotive_payload(path: Path) -> list[str]:
    """Inspect a real APK/AAB, rejecting invalid ZIPs without extracting data."""
    path = Path(path)
    if path.is_symlink() or not path.is_file():
        raise ValueError("Expected a regular Automotive APK or AAB")
    try:
        with zipfile.ZipFile(path) as archive:
            entries = archive.infolist()
            if len(entries) > 100_000:
                raise ValueError("Automotive package exceeds its ZIP entry limit")
            names = [entry.filename for entry in entries]
            if len(names) != len(set(names)):
                raise ValueError("Automotive package contains duplicate ZIP entries")
            return automotive_payload_violations(names)
    except (zipfile.BadZipFile, OSError) as error:
        raise ValueError(f"Invalid Automotive APK/AAB ZIP: {path.name}") from error


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    assets = commands.add_parser("assets")
    assets.add_argument("--input", type=Path, required=True)
    assets.add_argument("--output", type=Path, required=True)
    assets.add_argument("--automotive", action="store_true")
    assets.add_argument("--native-validation", action="store_true",
                        help="Explicit Debug JVM/native validation without compiled Flutter assets")
    registrant = commands.add_parser("registrant")
    registrant.add_argument("--input", type=Path, required=True)
    registrant.add_argument("--output", type=Path, required=True)
    verify = commands.add_parser("verify-automotive")
    verify.add_argument("package", type=Path)
    args = parser.parse_args()
    if args.command == "assets":
        result = stage_assets(args.input, args.output, automotive=args.automotive, native_validation=args.native_validation)
    elif args.command == "registrant":
        result = write_registrant(args.input, args.output)
    else:
        violations = verify_automotive_payload(args.package)
        print(json.dumps({"violations": violations}, indent=2))
        raise SystemExit(bool(violations))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
