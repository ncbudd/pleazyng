#!/usr/bin/env python3
"""Build full macOS speech runtimes with only unconsumed operator kernels removed.

The source/dependency/operator pins are shared with the reviewed Apple speech
profile. Each macOS architecture keeps CPU, CoreML, XNNPACK, ONNX/ORT loaders,
all tensor types, exceptions and RTTI. No model is downloaded by this builder.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import platform
import re
import shutil
import struct
import sys
import tempfile

if __package__:
    from . import build_onnxruntime_ios as shared
    from .build_sherpa_ios import download, extract_archive, run, sha256, tree_hashes, validate_consumer
else:
    import build_onnxruntime_ios as shared
    from build_sherpa_ios import download, extract_archive, run, sha256, tree_hashes, validate_consumer


ARCHITECTURES = ("arm64", "x86_64")
DEPLOYMENT_TARGET = "14.0"
PROVIDERS = shared.PROVIDERS
cache_key = shared.cache_key


def settings(architecture: str) -> dict:
    if architecture not in ARCHITECTURES:
        raise ValueError("Choose a supported macOS runtime architecture")
    return {**shared.PRESERVED_SETTINGS, "CMAKE_OSX_ARCHITECTURES": architecture,
            "CMAKE_OSX_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET, "CMAKE_OSX_SYSROOT": "macosx"}


def load_profile(root: Path, speech_lock: dict) -> dict:
    profile = shared.load_profile(root, speech_lock)
    validate_consumer(root, speech_lock, additional_folders=("macos",))
    return profile


def toolchain_identity() -> dict:
    return {"python": list(sys.version_info[:3]), "host_architecture": platform.machine(),
            "xcode": run(["xcodebuild", "-version"], capture=True),
            "sdk": run(["xcrun", "--sdk", "macosx", "--show-sdk-version"], capture=True),
            "clang": run(["xcrun", "--sdk", "macosx", "clang", "--version"], capture=True),
            "cmake": run(["cmake", "--version"], capture=True)}


def profile_identity(root: Path, speech_lock: dict) -> dict:
    profile = load_profile(root, speech_lock)
    return {"lock": sha256(root / speech_lock["onnxruntime"]["build_lock"]["path"]),
            "builder": sha256(root / "scripts/apple/build_onnxruntime_macos.py"),
            "shared_builder": sha256(root / "scripts/apple/build_onnxruntime_ios.py"),
            "operators": profile["operator_config"]["sha256"],
            "consumer_files": profile["consumer_files"], "architectures": list(ARCHITECTURES),
            "deployment_target": DEPLOYMENT_TARGET}


def runtime_identity(root: Path, profile: dict, toolchain: dict, architecture: str) -> dict:
    return {"source": profile["source"], "dependencies": profile["dependencies"],
            "python_dependency": profile["python_dependency"],
            "operators": profile["operator_config"]["sha256"], "providers": PROVIDERS,
            "platform": "macos", "architecture": architecture, "settings": settings(architecture),
            "builder": sha256(root / "scripts/apple/build_onnxruntime_macos.py"),
            "shared_builder": sha256(root / "scripts/apple/build_onnxruntime_ios.py"),
            "shared_io": sha256(root / "scripts/apple/build_sherpa_ios.py"), "toolchain": toolchain}


def build_command(source: Path, build: Path, config: Path, architecture: str) -> list[str]:
    settings(architecture)
    return [sys.executable, str(source / "tools/ci_build/build.py"),
            "--build_dir", str(build), "--config", "Release", "--update", "--build", "--parallel", "4",
            "--skip_tests", "--skip_submodule_sync", "--compile_no_warning_as_error",
            "--build_apple_framework", "--macos", "MacOSX", "--use_xcode", "--apple_sysroot", "macosx",
            "--osx_arch", architecture, "--apple_deploy_target", DEPLOYMENT_TARGET,
            "--use_coreml", "--use_xnnpack", "--no_kleidiai", "--include_ops_by_config", str(config),
            "--cmake_extra_defines", "CMAKE_POLICY_VERSION_MINIMUM=3.5", "FLATBUFFERS_BUILD_FLATC=OFF",
            "onnxruntime_BUILD_UNIT_TESTS=OFF", "FETCHCONTENT_TRY_FIND_PACKAGE_MODE=NEVER",
            "FETCHCONTENT_UPDATES_DISCONNECTED=ON", "CMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO",
            "Python_EXECUTABLE=" + sys.executable]


def validate_cmake_cache(path: Path, architecture: str) -> dict:
    values = {}
    for line in path.read_text().splitlines():
        match = re.fullmatch(r"([^/#][^:]*):[^=]+=(.*)", line)
        if match:
            values[match[1]] = match[2]
    expected = settings(architecture)
    changed = {key: values.get(key) for key, value in expected.items() if values.get(key) != value}
    if changed:
        raise ValueError(f"The macOS runtime changed a required provider/loader/type/error/platform setting: {changed}")
    return expected


def static_contract(path: Path, architecture: str) -> dict:
    settings(architecture)
    data = path.read_bytes()
    if not data.startswith(b"!<arch>\n"):
        raise ValueError("Expected a static macOS ONNX Runtime archive")
    cursor, objects, maximum = 8, 0, 0
    while cursor < len(data):
        if cursor + 60 > len(data) or data[cursor + 58:cursor + 60] != b"`\n":
            raise ValueError("Corrupt macOS runtime archive header")
        header = data[cursor:cursor + 60]
        name, length = header[:16].decode("ascii").strip(), int(header[48:58])
        cursor += 60
        if length < 0 or cursor + length > len(data):
            raise ValueError("Corrupt macOS runtime archive member size")
        member = data[cursor:cursor + length]
        cursor += length + length % 2
        if name.startswith("#1/"):
            name_length = int(name[3:])
            if not 0 < name_length <= len(member):
                raise ValueError("Corrupt macOS runtime archive member name")
            name = member[:name_length].rstrip(b"\0").decode("ascii")
            member = member[name_length:]
        if name.startswith("__.SYMDEF") or name in {"/", "//", "/SYM64/"}:
            continue
        if len(member) < 32 or member[:4] != b"\xcf\xfa\xed\xfe":
            raise ValueError("Unexpected non-Mach-O object in the macOS runtime archive")
        _, cpu, subtype, filetype, count, command_bytes, _, _ = struct.unpack_from("<8I", member)
        expected_cpu = 0x100000c if architecture == "arm64" else 0x1000007
        allowed_subtypes = {0} if architecture == "arm64" else {3}
        if (cpu != expected_cpu or subtype & 0xffffff not in allowed_subtypes or filetype != 1
                or not 0 < count <= 4096 or 32 + command_bytes > len(member)):
            raise ValueError("The macOS runtime contains an object for the wrong architecture")
        at, minimum = 32, None
        for _ in range(count):
            if at + 8 > 32 + command_bytes:
                raise ValueError("Truncated macOS runtime load command")
            command, size = struct.unpack_from("<II", member, at)
            if size < 8 or at + size > 32 + command_bytes:
                raise ValueError("Invalid macOS runtime load command")
            if command == 0x32:
                if size < 24 or struct.unpack_from("<I", member, at + 8)[0] != 1:
                    raise ValueError("The runtime archive must target macOS")
                minimum = struct.unpack_from("<I", member, at + 12)[0]
            elif command == 0x24:
                if size < 16:
                    raise ValueError("Truncated macOS runtime deployment command")
                minimum = struct.unpack_from("<I", member, at + 8)[0]
            at += size
        if at != 32 + command_bytes or minimum is None or not 0 < minimum <= 14 << 16:
            raise ValueError("The runtime archive raised the macOS 14.0 support floor")
        maximum, objects = max(maximum, minimum), objects + 1
    if not objects or cursor != len(data):
        raise ValueError("The macOS runtime archive has no complete objects")
    return {"objects": objects, "architecture": architecture, "platform": "macos",
            "maximum_deployment_version": maximum, "static_archive_sha256": sha256(path)}


def validate_receipt_contract(receipt: dict, identity: dict) -> None:
    architecture = identity["architecture"]
    if receipt.get("schema_version") != 1 or receipt.get("identity") != identity:
        raise ValueError("The macOS runtime receipt does not match its selected build inputs")
    if (receipt.get("providers") != PROVIDERS or receipt.get("settings") != settings(architecture)
            or receipt.get("tensor_type_overrides_unchanged") is not True):
        raise ValueError("The macOS runtime receipt lost its preserved runtime contract")
    contract = receipt.get("contract", {})
    digest = contract.get("static_archive_sha256", "")
    if (contract.get("architecture") != architecture or contract.get("platform") != "macos"
            or not isinstance(contract.get("objects"), int) or contract["objects"] < 1
            or not isinstance(contract.get("maximum_deployment_version"), int)
            or not 0 < contract["maximum_deployment_version"] <= 14 << 16
            or not re.fullmatch(r"[0-9a-f]{64}", digest)
            or receipt.get("files", {}).get("onnxruntime.framework/onnxruntime") != digest):
        raise ValueError("The macOS runtime receipt has an invalid static archive contract")
    if receipt.get("dependency_archives") != {row["name"]: row["sha256"] for row in identity["dependencies"]}:
        raise ValueError("The macOS runtime receipt changed a pinned dependency archive")


def verify_cache(cache: Path, identity: dict) -> tuple[Path, dict]:
    output = cache / cache_key(identity)
    artifact = output / "artifact"
    if output.is_symlink() or artifact.is_symlink():
        raise ValueError("Unexpected linked macOS runtime cache")
    receipt = json.loads((output / "build-receipt.json").read_text())
    validate_receipt_contract(receipt, identity)
    if receipt.get("files") != tree_hashes(artifact):
        raise ValueError("The cached macOS runtime input/output hashes changed")
    if receipt.get("contract") != static_contract(artifact / "onnxruntime.framework/onnxruntime", identity["architecture"]):
        raise ValueError("The cached macOS runtime archive changed")
    return artifact, receipt


def validate_prepared_receipts(root: Path, speech_lock: dict, outer: dict) -> None:
    nested = outer.get("onnxruntime_build")
    if not isinstance(nested, dict) or set(nested) != set(ARCHITECTURES):
        raise ValueError("The Mac Sherpa receipt needs both architecture runtime receipts")
    profile = load_profile(root, speech_lock)
    toolchain = outer["identity"]["toolchain"]
    if set(toolchain) != {"python", "xcode", "sdk", "cmake", "clang", "host_architecture"}:
        raise ValueError("The Mac speech receipt is missing its build toolchain")
    python = toolchain["python"]
    if (not isinstance(python, list) or len(python) != 3 or not all(type(value) is int for value in python)
            or tuple(python) < (3, 10, 0)):
        raise ValueError("The Mac speech build requires Python 3.10 or later")
    for architecture in ARCHITECTURES:
        validate_receipt_contract(nested[architecture], runtime_identity(root, profile, toolchain, architecture))


def prepare(root: Path, downloads: Path, speech_lock: dict, env: dict, architecture: str) -> tuple[Path, dict]:
    if platform.system() != "Darwin" or sys.version_info < (3, 10):
        raise ValueError("The macOS runtime source build requires macOS/Xcode and Python 3.10+")
    profile = load_profile(root, speech_lock)
    identity = runtime_identity(root, profile, toolchain_identity(), architecture)
    cache = root / "build/macos-onnxruntime-native"
    cache.mkdir(parents=True, exist_ok=True)
    import fcntl

    with (cache / ".lock").open("a") as lease:
        fcntl.flock(lease, fcntl.LOCK_EX)
        output = cache / cache_key(identity)
        if (output / "build-receipt.json").is_file():
            return verify_cache(cache, identity)
        with tempfile.TemporaryDirectory(prefix=".build-", dir=cache) as temporary:
            work, source = Path(temporary), Path(temporary) / "source"
            archive = download(profile["source"], downloads, max_download=512 * 1024**2)
            extract_archive(archive, source, include=shared.build_source_file, max_extract=1024 * 1024**2)
            if (source / "VERSION_NUMBER").read_text().strip() != profile["version"]:
                raise ValueError("The pinned macOS runtime source version changed")
            shared.optimize_graph_build(source)
            inputs = shared.localize_dependencies(source, profile, work / "inputs", downloads)
            python_dir = work / "python"
            shared.extract_python_dependency(download(profile["python_dependency"], downloads), python_dir)
            build_env = dict(env, PYTHONPATH=str(python_dir), PYTHONNOUSERSITE="1")
            native = work / "native"
            run(build_command(source, native, root / profile["operator_config"]["path"], architecture), env=build_env)
            actual_settings = validate_cmake_cache(native / "Release/CMakeCache.txt", architecture)
            original_types = source / "onnxruntime/core/providers/op_kernel_type_control_overrides.inc"
            reduced_types = native / "Release/op_reduction.generated/onnxruntime/core/providers/op_kernel_type_control_overrides.inc"
            if original_types.read_bytes() != reduced_types.read_bytes():
                raise ValueError("The macOS operator profile must preserve every tensor type")
            framework = native / "Release/Release-macosx/static_framework/onnxruntime.framework"
            archive = framework / "onnxruntime"
            contract = static_contract(archive, architecture)
            public = run(["xcrun", "nm", "-gU", archive], capture=True)
            if any(name not in public for name in ("_OrtGetApiBase", "_OrtSessionOptionsAppendExecutionProvider_CPU",
                                                  "_OrtSessionOptionsAppendExecutionProvider_CoreML")):
                raise ValueError("The macOS runtime lost a required public provider API")
            if "XnnpackProviderFactoryCreator" not in run(["xcrun", "nm", "-U", archive], capture=True):
                raise ValueError("The macOS runtime lost its XNNPACK provider")
            staged = work / "result/artifact"
            shutil.copytree(framework, staged / "onnxruntime.framework")
            notices = staged / "Notices"
            notices.mkdir()
            shutil.copyfile(source / "LICENSE", notices / "onnxruntime-LICENSE")
            shutil.copyfile(source / "ThirdPartyNotices.txt", notices / "onnxruntime-ThirdPartyNotices.txt")
            for folder in sorted((native / "Release/_deps").glob("*-src")):
                for notice in folder.iterdir():
                    if notice.is_file() and notice.name.upper().startswith(("LICENSE", "COPYING", "NOTICE")):
                        shutil.copyfile(notice, notices / (folder.name.removesuffix("-src") + "-" + notice.name))
            receipt = {"schema_version": 1, "identity": identity, "providers": PROVIDERS,
                       "settings": actual_settings, "contract": contract, "dependency_archives": inputs,
                       "tensor_type_overrides_unchanged": True, "files": tree_hashes(staged),
                       "runtime_qualification": "not-performed-by-this-build"}
            (staged.parent / "build-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
            if output.exists():
                shutil.rmtree(output)
            shutil.move(str(staged.parent), output)
        return verify_cache(cache, identity)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--cache-key", action="store_true")
    action.add_argument("--verify-cache", action="store_true")
    args = parser.parse_args()
    root = args.root.resolve()
    speech_lock = json.loads((root / "scripts/apple/sherpa-ios.lock.json").read_text())
    profile = load_profile(root, speech_lock)
    toolchain = toolchain_identity()
    identities = {architecture: runtime_identity(root, profile, toolchain, architecture) for architecture in ARCHITECTURES}
    if args.cache_key:
        print(cache_key(identities))
    else:
        for identity in identities.values():
            verify_cache(root / "build/macos-onnxruntime-native", identity)
        print("verified: both macOS speech runtime archives preserve their complete provider contract")


if __name__ == "__main__":
    main()
