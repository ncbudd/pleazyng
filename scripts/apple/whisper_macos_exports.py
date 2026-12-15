#!/usr/bin/env python3
"""Source-link macOS Whisper with its complete public Flutter bridge.

The pinned CPU/Accelerate implementation, model formats and every bridge
option remain available on both architectures. Only unused private exports
stop rooting unrelated implementation code in the Release linker.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import sys

if __package__:
    from . import whisper_ios_exports as shared
else:
    import whisper_ios_exports as shared


ROOT = Path(__file__).resolve().parents[2]
RUNTIME = shared.RUNTIME
LOCK_NAME = "whisper-macos-exports.lock.json"
ARCHITECTURES = ("arm64", "x86_64")


def read_policy(root: Path) -> dict:
    policy = json.loads((root / "scripts/apple" / LOCK_NAME).read_text())
    common = shared.read_policy(root)
    if (policy.get("schema_version") != 1 or policy.get("policy") != shared.POLICY
            or policy.get("exports") != common["exports"]
            or policy.get("architectures") != list(ARCHITECTURES)
            or policy.get("maximum_deployment_target") != [14, 0, 0]
            or policy["package"]["files"] != common["package"]["files"]
            or policy["package"]["pub_archive_sha256"] != common["package"]["pub_archive_sha256"]
            or policy["preserved"].get("macos_backends") != ["CPU", "Accelerate"]
            or policy["preserved"].get("all_model_formats_and_bridge_options") is not True
            or set(policy["package"]["trees"]) != {"macos", "whisper/v1.9.2", "lib"}):
        raise ValueError("Invalid complete macOS Whisper bridge policy")
    return policy


def validate_inputs(root: Path, policy: dict, package: Path | None = None) -> dict:
    identity = shared.validate_inputs(root, policy, package)
    # The common guard covers Dart, native shared code and iOS. Include the
    # actual macOS consumer before applying the same private export boundary.
    for path in (root / "macos/Runner").rglob("*"):
        if path.is_file() and path.suffix in (".c", ".cc", ".cpp", ".h", ".m", ".mm", ".swift"):
            if re.search(r"#\s*include\s*[<\"](?:whisper|ggml(?:-[\w-]+)?)\.h[>\"]", path.read_text()):
                raise ValueError(f"New native Whisper implementation consumer: {path.relative_to(root)}")
    identity["lock_sha256"] = shared.sha256(root / "scripts/apple" / LOCK_NAME)
    return identity


def verify_binary(root: Path, binary: Path, policy: dict, consumers=(), *, architectures=ARCHITECTURES) -> dict:
    if binary.is_symlink() or not binary.is_file():
        raise ValueError("Whisper's real macOS executable is missing or linked")
    expected_arches = set(architectures)
    if not expected_arches or not expected_arches <= set(ARCHITECTURES):
        raise ValueError("Unsupported macOS Whisper architecture")
    reader = shared.macho_reader(root)
    footprint, slices = reader.read_image(binary)
    if len(slices) != len(expected_arches) or {row["architecture"] for row in slices} != expected_arches:
        raise ValueError("macOS Whisper changed the selected architecture coverage")
    expected = set(policy["exports"])
    verified = []
    for measured, abi in zip(footprint["slices"], slices):
        if (abi["filetype"] != 6 or Path(abi["install_name"] or "").name != RUNTIME
                or set(abi["exports"]) != expected
                or any(flags & 0x1b for flags in abi["exports"].values())):
            raise ValueError("Whisper must export exactly its complete bridge and framework identity")
        minimum = tuple(map(int, measured.get("minimum_os", "999.0.0").split(".")))
        if measured.get("platform") != "macos" or minimum > tuple(policy["maximum_deployment_target"]):
            raise ValueError("Whisper changed its macOS platform or raised the app support floor")
        verified.append({"architecture": abi["architecture"], "bytes": measured["bytes"],
                         "runtime_sections_sha256": measured["runtime_sections_sha256"],
                         "export_tries_sha256": abi["export_tries_sha256"]})
    checked, imports = 0, set()
    for consumer in sorted(set(consumers)):
        if consumer.resolve() == binary.resolve():
            continue
        if consumer.is_symlink() or not consumer.is_file():
            raise ValueError("Missing or linked macOS native consumer while checking Whisper")
        for _, part in reader._MACHO._slices(memoryview(consumer.read_bytes())):
            row = reader._slice_abi(part)
            found = set(row["runtime_imports"])
            if found and (row["architecture"] not in expected_arches or not found <= expected):
                raise ValueError(f"{consumer.name} imports a private Whisper implementation symbol")
            imports.update(found)
            checked += 1
    return {"verified": True, "policy": shared.POLICY, "exports": sorted(expected),
            "binary_bytes": footprint["bytes"], "binary_sha256": footprint["sha256"],
            "slices": verified, "checked_consumer_slices": checked,
            "linked_whisper_imports": sorted(imports)}


def verify_bundle(root: Path, app: Path, policy: dict, *, architectures=ARCHITECTURES) -> dict:
    if app.is_symlink() or not app.is_dir():
        raise ValueError("Expected a real macOS app bundle")
    app = app.resolve(strict=True)
    framework = app / "Contents/Frameworks" / f"{RUNTIME}.framework"
    binary = (framework / RUNTIME).resolve(strict=True)
    if not binary.is_relative_to(framework.resolve(strict=True)):
        raise ValueError("Whisper framework executable escapes the app")
    reader = shared.macho_reader(root)
    consumers = set()
    for path in app.rglob("*"):
        if path.is_symlink() and not path.resolve(strict=True).is_relative_to(app):
            raise ValueError("App bundle contains an external link")
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                if stream.read(4) in reader._MACHO.MACHO_MAGICS:
                    consumers.add(path)
    return verify_binary(root, binary, policy, consumers, architectures=architectures)


def verify_xcode(root: Path, policy: dict, environment: dict) -> dict:
    if environment.get("CONFIGURATION") != "Release" or environment.get("PLATFORM_NAME") != "macosx":
        return {"verified": False, "reason": "Unchanged non-Release or non-macOS Whisper target"}
    identity = validate_inputs(root, policy)
    package = Path(identity["package_root"])
    architectures = environment.get("ARCHS", "").split()
    if (not architectures or not set(architectures) <= set(ARCHITECTURES)
            or Path(environment.get("PODS_TARGET_SRCROOT", "")).resolve() != package / "macos"
            or environment.get("DEAD_CODE_STRIPPING") != "YES"
            or Path(environment.get("EXPORTED_SYMBOLS_FILE", "")).resolve()
            != root / "scripts/apple" / shared.EXPORTS_NAME):
        raise ValueError("Whisper source-link settings differ from the reviewed macOS profile")
    binary = Path(environment["TARGET_BUILD_DIR"]) / environment["EXECUTABLE_PATH"]
    return {**verify_binary(root, binary, policy, architectures=architectures), "source_identity": identity}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, default=ROOT)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--prepare", action="store_true")
    action.add_argument("--xcode-verify", action="store_true")
    action.add_argument("--xcode-bundle", action="store_true")
    action.add_argument("--verify-bundle", type=Path)
    parser.add_argument("--report", type=Path)
    parser.add_argument("--architectures", nargs="+", choices=ARCHITECTURES, default=ARCHITECTURES)
    args = parser.parse_args()
    root = args.source_root.resolve(strict=True)
    policy = read_policy(root)
    if args.prepare:
        result = validate_inputs(root, policy)
    elif args.xcode_verify:
        result = verify_xcode(root, policy, dict(os.environ))
    elif args.xcode_bundle:
        if os.environ.get("CONFIGURATION") != "Release":
            result = {"verified": False, "reason": "Unchanged non-Release app"}
        else:
            app = Path(os.environ["TARGET_BUILD_DIR"]) / os.environ["WRAPPER_NAME"]
            result = verify_bundle(root, app, policy, architectures=os.environ["ARCHS"].split())
    else:
        result = verify_bundle(root, args.verify_bundle, policy, architectures=args.architectures)
    text = json.dumps(result, indent=2) + "\n"
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(text)
    else:
        print(text, end="")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        print(f"Whisper macOS export verification failed: {error}", file=sys.stderr)
        raise SystemExit(1)
