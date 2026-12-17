#!/usr/bin/env python3
"""Build the universal macOS Moonshine/VAD consumer profile from pinned source.

Both architectures retain the complete Sherpa C ABI, Dart's eager lookups,
the app's pinned models, CPU fallback and CoreML/XNNPACK providers. Prepared
plugins and symbol evidence stay in the task build directory; the shared pub
cache and other platforms' plugins are never edited.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import struct
import sys
import tempfile

if __package__:
    from . import build_sherpa_ios as shared
    from . import build_onnxruntime_macos as ort
    from . import whisper_ios_exports as apple_abi
else:
    import build_sherpa_ios as shared
    import build_onnxruntime_macos as ort
    import whisper_ios_exports as apple_abi


ROOT = Path(__file__).resolve().parents[2]
LOCK_NAME = "sherpa-macos.lock.json"
PACKAGE = "sherpa_onnx_macos"
BINARY = Path("macos/sherpa_onnx_macos/sherpa-onnx.xcframework/macos-arm64_x86_64/libsherpa-onnx-c-api.dylib")
INSTALL_NAME = "@rpath/libsherpa-onnx-c-api.dylib"
ARCHITECTURES = ort.ARCHITECTURES
PROVENANCE = Path("Contents/Resources/pleazyng-sherpa-runtime.json")
sha256, run, tree_hashes = shared.sha256, shared.run, shared.tree_hashes


def load_locks(root: Path) -> tuple[dict, dict]:
    lock = json.loads((root / "scripts/apple" / LOCK_NAME).read_text())
    spec = lock["shared_speech_profile"]
    source = root / spec["path"]
    if (lock.get("schema_version") != 1 or lock.get("platform") != "macos"
            or lock.get("architectures") != list(ARCHITECTURES)
            or lock.get("deployment_target") != ort.DEPLOYMENT_TARGET
            or spec["path"] != "scripts/apple/sherpa-ios.lock.json" or sha256(source) != spec["sha256"]
            or lock["preserved"].get("providers") != ort.PROVIDERS
            or lock["preserved"].get("complete_c_api_count") != 182):
        raise ValueError("Review the shared speech/model/provider profile before changing the macOS source pins")
    speech = json.loads(source.read_text())
    shared.validate_consumer(root, speech, additional_folders=("macos",))
    return lock, speech


def profile_identity(root: Path, lock: dict, speech: dict) -> dict:
    return {"lock": sha256(root / "scripts/apple" / LOCK_NAME),
            "builder": sha256(root / "scripts/apple/build_sherpa_macos.py"),
            "shared_builder": sha256(root / "scripts/apple/build_sherpa_ios.py"),
            "abi_reader": sha256(root / "tools/dv-engine/apple_runtime_abi.py"),
            "macho_reader": sha256(root / "scripts/apple/macho_size.py"),
            "symbol_reader": sha256(root / "scripts/apple/optimize_ios_bundle.py"),
            "dart_bindings": lock["dart_bindings_sha256"],
            "app_profile": shared.profile_identity(root, speech),
            "onnxruntime": ort.profile_identity(root, speech),
            "upstream_files": lock["upstream_plugin"]["files"]}


def validate_upstream(root: Path, package: Path, lock: dict) -> None:
    pin = lock["upstream_plugin"]
    entry = re.search(r"(?m)^  sherpa_onnx_macos:\n((?:    .*\n)+)", (root / "pubspec.lock").read_text())
    if (entry is None or pin["pub_archive_sha256"] not in entry[1]
            or not re.search(rf'(?m)^    version: "{re.escape(pin["version"])}"$', entry[1])):
        raise ValueError("The macOS Sherpa package version/archive pin changed")
    if tree_hashes(package) != pin["files"]:
        raise ValueError("The macOS Sherpa package differs from the reviewed archive")


def binary_contract(path: Path, *, root: Path = ROOT, architectures=ARCHITECTURES, require_coreml=False) -> dict:
    if path.is_symlink() or not path.is_file():
        raise ValueError("Expected a regular macOS Sherpa library")
    reader = apple_abi.macho_reader(root)
    footprint, slices = reader.read_image(path)
    if (not architectures or not set(architectures) <= set(ARCHITECTURES)
            or len(slices) != len(set(architectures))
            or {row["architecture"] for row in slices} != set(architectures)):
        raise ValueError("The Sherpa library changed its macOS architecture coverage")
    output = {}
    parts = reader._MACHO._slices(memoryview(path.read_bytes()))
    for measured, abi, (_, part) in zip(footprint["slices"], slices, parts):
        exports = abi["exports"]
        minimum = tuple(map(int, measured.get("minimum_os", "999.0.0").split(".")))
        if (abi["filetype"] != 6 or abi["install_name"] != INSTALL_NAME
                or measured.get("platform") != "macos" or minimum > (14, 0, 0)
                or not exports or any(not name.startswith("_Sherpa") or flags & 0x1b
                                      for name, flags in exports.items())):
            raise ValueError("The macOS Sherpa library changed its C ABI/platform/install name/support floor")
        count, command_bytes = struct.unpack_from("<II", part, 16)
        dependencies, cursor = set(), 32
        for _ in range(count):
            command, length = struct.unpack_from("<II", part, cursor)
            # The common bounded Mach-O reader has already checked command and
            # string bounds. Read dynamic dependencies from the same image.
            if command in (0xc, 0x80000018, 0x8000001f):
                offset = struct.unpack_from("<I", part, cursor + 8)[0]
                dependencies.add(bytes(part[cursor + offset:cursor + length]).split(b"\0", 1)[0].decode())
            cursor += length
        if cursor != 32 + command_bytes or any(
                not name.startswith(("/usr/lib/", "/System/Library/Frameworks/")) for name in dependencies):
            raise ValueError("The macOS Sherpa library acquired an unbundled dynamic dependency")
        if require_coreml and not any("/CoreML.framework/" in name for name in dependencies):
            raise ValueError("The macOS Sherpa library lost its CoreML provider linkage")
        output[abi["architecture"]] = {"exports": sorted(exports), "dependencies": sorted(dependencies),
                                       "minimum_macos": list(minimum),
                                       "runtime_sections_sha256": measured["runtime_sections_sha256"],
                                       "export_tries_sha256": abi["export_tries_sha256"]}
    return output


def payload_fingerprints(path: Path, *, root: Path = ROOT, architectures=ARCHITECTURES) -> dict:
    contracts = binary_contract(path, root=root, architectures=architectures, require_coreml=True)
    reader = apple_abi.macho_reader(root)
    uuids = {reader._MACHO._architecture(*architecture): uuid.hex()
             for architecture, uuid in shared.symbol_inventory(path)["uuids"]}
    return {architecture: hashlib.sha256(json.dumps(
        {"contract": contract, "uuid": uuids.get(architecture)}, sort_keys=True).encode()).hexdigest()
        for architecture, contract in contracts.items()}


def verify_replacement(original: Path, replacement: Path, bindings: Path, *, root: Path = ROOT) -> dict:
    before = binary_contract(original, root=root)
    after = binary_contract(replacement, root=root, require_coreml=True)
    required = {"_" + name for name in re.findall(r"['\"](Sherpa\w+)['\"]", bindings.read_text())}
    if not required:
        raise ValueError("The Sherpa Dart eager binding contract is empty")
    for architecture in ARCHITECTURES:
        if before[architecture]["exports"] != after[architecture]["exports"]:
            raise ValueError("The narrowed macOS Sherpa build changed the complete C ABI")
        if not required <= set(after[architecture]["exports"]):
            raise ValueError("The narrowed macOS Sherpa build lost an eager Dart FFI symbol")
    return {"architectures": list(ARCHITECTURES), "exported_c_api_count": len(after["arm64"]["exports"]),
            "dart_binding_count": len(required), "slices": after}


def validate_receipt_identity(root: Path, receipt: dict) -> tuple[dict, dict]:
    """Bind portable build evidence to the frozen source without a warm cache."""
    lock, speech = load_locks(root)
    if receipt.get("schema_version") != 1:
        raise ValueError("Invalid Mac speech build receipt schema")
    identity = receipt.get("identity", {})
    for key, value in profile_identity(root, lock, speech).items():
        if identity.get(key) != value:
            raise ValueError("The Mac Sherpa build receipt does not belong to the selected source/profile")
    fingerprints = receipt.get("payload_fingerprints", {})
    contract = receipt.get("contract", {})
    if (set(fingerprints) != set(ARCHITECTURES)
            or any(not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{64}", value) for value in fingerprints.values())
            or contract.get("architectures") != list(ARCHITECTURES)
            or contract.get("exported_c_api_count") != lock["preserved"]["complete_c_api_count"]
            or set(contract.get("slices", {})) != set(ARCHITECTURES)):
        raise ValueError("The Mac speech receipt lost its complete architecture/C ABI contract")
    for row in contract["slices"].values():
        exports_hash = hashlib.sha256(json.dumps(row.get("exports"), sort_keys=True).encode()).hexdigest()
        if exports_hash != lock["c_api_exports_sha256"]:
            raise ValueError("The Mac speech receipt changed its reviewed complete C ABI")
    ort.validate_prepared_receipts(root, speech, receipt)
    return lock, speech


def portable_receipt(receipt: dict) -> dict:
    # Exclude the copied plugin's whole-file inventory and external symbols.
    # Per-architecture runtime fingerprints survive thinning and re-signing.
    names = ("schema_version", "identity", "contract", "onnxruntime_build", "payload_fingerprints",
             "original_universal_binary_bytes", "universal_binary_bytes", "runtime_qualification")
    return {"schema_version": 1, "kind": "pleazyng-macos-sherpa-source-build",
            "build": {name: receipt[name] for name in names}}


def cmake_command(source: Path, native: Path, dependencies: dict, speech: dict, architecture: str) -> list[str]:
    ort.settings(architecture)
    return ["cmake", "-S", str(source), "-B", str(native), "-DCMAKE_BUILD_TYPE=Release",
            "-DCMAKE_OSX_ARCHITECTURES=" + architecture, "-DCMAKE_OSX_SYSROOT=macosx",
            "-DCMAKE_OSX_DEPLOYMENT_TARGET=" + ort.DEPLOYMENT_TARGET,
            "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-dead_strip -framework Foundation -framework CoreML -framework Accelerate",
            "-DSHERPA_ONNX_USE_PRE_INSTALLED_ONNXRUNTIME_IF_AVAILABLE=ON",
            "-DFETCHCONTENT_FULLY_DISCONNECTED=ON",
            *[f"-D{name}={value}" for name, value in speech["cmake_options"].items()],
            *[f"-DFETCHCONTENT_SOURCE_DIR_{name.upper()}={path}" for name, path in dependencies.items()]]


def sanitized_environment() -> dict:
    allowed = {"HOME", "PATH", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "DEVELOPER_DIR",
               "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY", "http_proxy", "https_proxy",
               "all_proxy", "no_proxy", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_CA_BUNDLE"}
    return {key: value for key, value in os.environ.items() if key in allowed or key.startswith("LC_")}


def build_plugin(root: Path, original: Path, dart: Path, work: Path, downloads: Path, lock: dict, speech: dict) -> tuple[Path, dict]:
    source = work / "source"
    shared.extract_archive(shared.download(speech["source"], downloads), source)
    if sha256(source / "sherpa-onnx/c-api/c-api.h") != speech["upstream_plugin"]["c_api_header_sha256"]:
        raise ValueError("The pinned Mac speech source changed the shared C struct layouts")
    profile = shared.apply_app_profile(source, speech, root=root)
    shared.optimize_apple_bridge(source)
    dependencies = {}
    for spec in speech["dependencies"]:
        folder = work / "dependencies" / spec["name"]
        shared.extract_archive(shared.download(spec, downloads), folder)
        dependencies[spec["name"]] = folder
    plugin = work / "plugin"
    shutil.copytree(original, plugin, symlinks=True)
    for path in plugin.rglob("*"):
        if path.is_symlink():
            raise ValueError("Unexpected link in the copied Mac Sherpa plugin")
        path.chmod(path.stat().st_mode | 0o200)
    notices = plugin / "macos/sherpa_onnx_macos/Notices"
    notices.mkdir()
    for name, folder in {"sherpa-onnx": source, **dependencies}.items():
        for notice in folder.iterdir():
            if notice.is_file() and notice.name.upper().startswith(("LICENSE", "COPYING", "NOTICE")):
                shutil.copyfile(notice, notices / (name + "-" + notice.name))
    symbols = work / "symbols"
    symbols.mkdir()
    runtime_receipts, libraries = {}, []
    for architecture in ARCHITECTURES:
        env = sanitized_environment()
        runtime, runtime_receipts[architecture] = ort.prepare(root, downloads, speech, env, architecture)
        env.update(SHERPA_ONNXRUNTIME_LIB_DIR=str(runtime),
                   SHERPA_ONNXRUNTIME_INCLUDE_DIR=str(runtime / "onnxruntime.framework/Headers"))
        native = work / ("native-" + architecture)
        run(cmake_command(source, native, dependencies, speech, architecture), env=env)
        run(["cmake", "--build", native, "--target", "sherpa-onnx-c-api", "--parallel", "4"], env=env)
        library = native / "lib/libsherpa-onnx-c-api.dylib"
        run(["xcrun", "install_name_tool", "-id", INSTALL_NAME, library])
        binary_contract(library, root=root, architectures=[architecture], require_coreml=True)
        shutil.copyfile(library, symbols / ("sherpa-" + architecture + ".unstripped.dylib"))
        before = payload_fingerprints(library, root=root, architectures=[architecture])
        stripped = work / (architecture + ".dylib")
        run(["xcrun", "strip", "-S", "-x", "-o", stripped, library])
        if payload_fingerprints(stripped, root=root, architectures=[architecture]) != before:
            raise ValueError("Stripping changed the macOS Sherpa runtime payload or C ABI")
        libraries.append(stripped)
        for notice in (runtime / "Notices").iterdir():
            output = notices / notice.name
            if output.exists() and sha256(output) != sha256(notice):
                raise ValueError("Mac runtime architectures disagree on a license notice")
            shutil.copyfile(notice, output)
    binary = plugin / BINARY
    run(["xcrun", "lipo", "-create", *libraries, "-output", binary])
    contract = verify_replacement(original / BINARY, binary, dart / "lib/src/sherpa_onnx_bindings.dart", root=root)
    if contract["exported_c_api_count"] != lock["preserved"]["complete_c_api_count"]:
        raise ValueError("The source profile changed the reviewed complete Sherpa C API")
    before_signing = payload_fingerprints(binary, root=root)
    run(["codesign", "--force", "--sign", "-", "--timestamp=none", binary])
    run(["codesign", "--verify", "--strict", binary])
    if payload_fingerprints(binary, root=root) != before_signing:
        raise ValueError("Signing changed the macOS Sherpa runtime payload")
    podspec = plugin / "macos/sherpa_onnx_macos.podspec"
    text = podspec.read_text()
    anchor = "  s.source_files = 'sherpa_onnx_macos/Sources/sherpa_onnx_macos/SherpaOnnxMacosPlugin.swift'"
    if "s.source_files" in text or "s.resource_bundles" in text or text.count("  s.vendored_libraries = ") != 1:
        raise ValueError("The Mac Sherpa Podspec changed; review its source and license resource anchors")
    text = text.replace("  s.vendored_libraries = ", anchor + "\n"
                        "  s.resource_bundles = { 'PleazyngSherpaNotices' => ['sherpa_onnx_macos/Notices/*'] }\n"
                        "  s.vendored_libraries = ")
    podspec.write_text(text)
    (notices / "native-build-profile.json").write_text(json.dumps({
        "source": speech["source"], "onnxruntime_source": ort.load_profile(root, speech)["source"],
        "app_profile": profile["name"], "platform": "macos", "architectures": list(ARCHITECTURES),
        "providers": ort.PROVIDERS, "complete_c_api_count": contract["exported_c_api_count"]}, indent=2) + "\n")
    receipt = {"schema_version": 1, "source_commit": speech["source"]["commit"],
               "app_profile": profile, "contract": contract, "onnxruntime_build": runtime_receipts,
               "original_universal_binary_bytes": (original / BINARY).stat().st_size,
               "universal_binary_bytes": binary.stat().st_size,
               "payload_fingerprints": before_signing,
               "additional_notice_bytes": sum(path.stat().st_size for path in notices.iterdir()),
               "symbol_files": tree_hashes(symbols), "runtime_qualification": "not-performed-by-this-build"}
    return plugin, receipt


def export_symbol_evidence(root: Path, output: Path, receipt: dict) -> None:
    if receipt.get("symbol_files") != tree_hashes(output / "symbols"):
        raise ValueError("The saved Mac Sherpa symbol evidence changed")
    target = root / "build/symbols/macos/sherpa" / output.name
    target.mkdir(parents=True, exist_ok=True)
    for name, digest in receipt["symbol_files"].items():
        destination = target / name
        if destination.is_symlink() or (destination.exists() and sha256(destination) != digest):
            raise ValueError("Existing Mac Sherpa symbol evidence has a different payload")
        if not destination.exists():
            shutil.copyfile(output / "symbols" / name, destination)
    (target / "build-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")


def prepare(root: Path) -> Path | None:
    original = shared.package_root(root, PACKAGE)
    if original is None:
        return None # Preserve CodeQL's unresolved source-only CocoaPods checkout.
    if platform.system() != "Darwin" or sys.version_info < (3, 10):
        raise ValueError("The Mac speech source build requires macOS/Xcode and Python 3.10+")
    lock, speech = load_locks(root)
    validate_upstream(root, original, lock)
    dart = shared.package_root(root, "sherpa_onnx")
    if dart is None:
        raise ValueError("Resolve the Sherpa Dart wrapper package before building macOS")
    shared.validate_dart_package(dart, speech)
    if sha256(dart / "lib/src/sherpa_onnx_bindings.dart") != lock["dart_bindings_sha256"]:
        raise ValueError("The Mac speech profile's individual Dart binding pin changed")
    for tool in ("cmake", "xcrun", "xcodebuild", "codesign", "patch"):
        if not shutil.which(tool):
            raise ValueError(f"Missing Mac speech build tool: {tool}")
    identity = {**profile_identity(root, lock, speech), "toolchain": ort.toolchain_identity(),
                "dart_bindings": sha256(dart / "lib/src/sherpa_onnx_bindings.dart")}
    cache = root / "build/macos-sherpa-native"
    cache.mkdir(parents=True, exist_ok=True)
    import fcntl

    with (cache / ".lock").open("a") as lease:
        fcntl.flock(lease, fcntl.LOCK_EX)
        output = cache / ort.cache_key(identity)
        receipt_path = output / "build-receipt.json"
        if receipt_path.is_file():
            receipt = json.loads(receipt_path.read_text())
            if receipt.get("identity") != identity or receipt.get("files") != tree_hashes(output / "plugin"):
                raise ValueError("The cached Mac Sherpa plugin changed; rebuild the selected task output")
            ort.validate_prepared_receipts(root, speech, receipt)
            export_symbol_evidence(root, output, receipt)
            return output / "plugin"
        with tempfile.TemporaryDirectory(prefix=".build-", dir=cache) as temporary:
            work = Path(temporary)
            plugin, receipt = build_plugin(root, original, dart, work, cache / "downloads", lock, speech)
            publication = work / "publication"
            publication.mkdir()
            plugin.rename(publication / "plugin")
            (work / "symbols").rename(publication / "symbols")
            receipt.update(identity=identity, files=tree_hashes(publication / "plugin"))
            ort.validate_prepared_receipts(root, speech, receipt)
            (publication / "build-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
            publication.rename(output)
        export_symbol_evidence(root, output, receipt)
        print(f"built: universal Mac Sherpa {receipt['original_universal_binary_bytes']} -> "
              f"{receipt['universal_binary_bytes']} binary bytes")
        return output / "plugin"


def check_build(root: Path) -> tuple[Path, dict]:
    lock, speech = load_locks(root)
    dart = shared.package_root(root, "sherpa_onnx")
    if dart is None:
        raise ValueError("Resolve the Sherpa Dart wrapper package before compiling macOS")
    shared.validate_dart_package(dart, speech)
    cache = root / "build/macos-sherpa-native"
    selected = Path((cache / "plugin-path.txt").read_text().strip())
    if not selected.is_absolute() or selected.is_symlink():
        raise ValueError("Expected an absolute, regular prepared Mac Sherpa plugin")
    plugin = selected.resolve(strict=True)
    relative = plugin.relative_to(cache.resolve(strict=True))
    if len(relative.parts) != 2 or relative.parts[1] != "plugin" or not re.fullmatch(r"[0-9a-f]{24}", relative.parts[0]):
        raise ValueError("Prepared Mac Sherpa plugin escapes its keyed build cache")
    receipt = json.loads((plugin.parent / "build-receipt.json").read_text())
    identity = receipt["identity"]
    for key, value in profile_identity(root, lock, speech).items():
        if identity.get(key) != value:
            raise ValueError("The Mac Sherpa build receipt does not belong to the selected source/profile")
    if (identity.get("dart_bindings") != sha256(dart / "lib/src/sherpa_onnx_bindings.dart")
            or ort.cache_key(identity) != relative.parts[0] or receipt.get("files") != tree_hashes(plugin)
            or receipt.get("payload_fingerprints") != payload_fingerprints(plugin / BINARY, root=root)):
        raise ValueError("The selected Mac Sherpa input/output payload differs from its build receipt")
    symlink = root / "macos/Flutter/ephemeral/.symlinks/plugins" / PACKAGE
    if symlink.resolve(strict=True) != plugin:
        raise ValueError("macOS CocoaPods is not using the prepared Sherpa plugin; run pod install")
    ort.validate_prepared_receipts(root, speech, receipt)
    export_symbol_evidence(root, plugin.parent, receipt)
    return plugin, receipt


def verify_bundle(root: Path, app: Path, architectures=ARCHITECTURES, *, from_prepared=False) -> dict:
    """Check delivered slices; only Xcode may create new bundled provenance.

    Cold compilation/notarization recovery reads the sealed app's provenance
    and checks it against source/profile pins. It never requires a pub cache,
    rebuilds a native runtime, or changes the app after signing.
    """
    if app.is_symlink() or not app.is_dir():
        raise ValueError("Expected a real macOS app bundle")
    app = app.resolve(strict=True)
    provenance = app / PROVENANCE
    if provenance.is_symlink() or not provenance.resolve().is_relative_to(app):
        raise ValueError("The Mac speech build provenance escapes the app")
    if from_prepared:
        _, receipt = check_build(root)
    else:
        if not provenance.is_file() or provenance.stat().st_size > 512 * 1024:
            raise ValueError("The macOS app is missing its bounded speech build provenance")
        record = json.loads(provenance.read_text())
        if record.get("schema_version") != 1 or record.get("kind") != "pleazyng-macos-sherpa-source-build":
            raise ValueError("The macOS app has an invalid speech build provenance")
        receipt = record["build"]
    validate_receipt_identity(root, receipt)
    candidates = [path for path in (app / "Contents/Frameworks").rglob(BINARY.name) if not path.is_symlink()]
    if len(candidates) != 1 or not candidates[0].resolve(strict=True).is_relative_to(app):
        raise ValueError("The packaged Mac app must contain exactly one real Sherpa runtime")
    actual = payload_fingerprints(candidates[0], root=root, architectures=architectures)
    expected = {architecture: receipt["payload_fingerprints"][architecture] for architecture in architectures}
    if actual != expected:
        raise ValueError("The packaged Mac app does not contain the prepared Sherpa runtime payload")
    if from_prepared:
        provenance.parent.mkdir(parents=True, exist_ok=True)
        provenance.write_text(json.dumps(portable_receipt(receipt), indent=2) + "\n")
    return {"verified": True, "architectures": list(architectures), "payload_fingerprints": actual,
            "packaged_binary_bytes": candidates[0].stat().st_size,
            "original_universal_binary_bytes": receipt["original_universal_binary_bytes"],
            "prepared_universal_binary_bytes": receipt["universal_binary_bytes"],
            "runtime_qualification": receipt["runtime_qualification"],
            "evidence": "prepared-source-build" if from_prepared else "bundled-build-provenance"}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--path-file", type=Path)
    action.add_argument("--check-build", action="store_true")
    action.add_argument("--verify-bundle", type=Path)
    action.add_argument("--xcode-bundle", action="store_true")
    parser.add_argument("--architectures", nargs="+", choices=ARCHITECTURES, default=ARCHITECTURES)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    root = args.root.resolve()
    if args.path_file:
        plugin = prepare(root)
        args.path_file.parent.mkdir(parents=True, exist_ok=True)
        args.path_file.write_text((str(plugin) if plugin else "") + "\n")
        return
    if args.check_build:
        check_build(root)
        result = {"verified": True, "source_and_consumer_checked": True}
    elif args.xcode_bundle:
        app = Path(os.environ["TARGET_BUILD_DIR"]) / os.environ["FULL_PRODUCT_NAME"]
        result = verify_bundle(root, app, os.environ["ARCHS"].split(), from_prepared=True)
    else:
        result = verify_bundle(root, args.verify_bundle, args.architectures)
    text = json.dumps(result, indent=2) + "\n"
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(text)
    else:
        print(text, end="")


if __name__ == "__main__":
    main()
