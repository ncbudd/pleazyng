import copy
import hashlib
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

import build_sherpa_macos as build
from test_whisper_ios_exports import fixture, ROOT


EXPORTS = ["_SherpaOnnxCreateOfflineRecognizer", "_SherpaOnnxDestroyOfflineRecognizer"]


def dylib(names=EXPORTS, *, cpu=0x100000c, coreml=True, minimum=14 << 16):
    runtime = "libsherpa-onnx-c-api.dylib"
    data = bytearray(fixture(names, image=runtime, cpu=cpu, platform=1, minimum=minimum))
    original = f"@rpath/{runtime}.framework/{runtime}".encode()
    replacement = build.INSTALL_NAME.encode()
    offset = data.index(original)
    data[offset:offset + len(original)] = replacement.ljust(len(original), b"\0")
    if coreml:
        name = b"/System/Library/Frameworks/CoreML.framework/Versions/A/CoreML\0"
        length = (24 + len(name) + 7) & ~7
        count, command_bytes = struct.unpack_from("<II", data, 16)
        command = struct.pack("<6I", 0xc, length, 24, 0, 0, 0) + name.ljust(length - 24, b"\0")
        data[32 + command_bytes:32 + command_bytes + length] = command
        struct.pack_into("<II", data, 16, count + 1, command_bytes + length)
    return bytes(data)


def universal(names=EXPORTS, *, coreml=True):
    arm, intel = dylib(names, coreml=coreml), dylib(names, cpu=0x1000007, coreml=coreml)
    table = struct.pack(">7I", 0xcafebabe, 2, 0x100000c, 0, 4096, len(arm), 12)
    table += struct.pack(">5I", 0x1000007, 0, 8192, len(intel), 12)
    return table.ljust(4096, b"\0") + arm + bytes(8192 - 4096 - len(arm)) + intel


class MacosSherpaTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.before, self.after = self.root / "upstream.dylib", self.root / "replacement.dylib"
        self.before.write_bytes(universal(coreml=False))
        self.after.write_bytes(universal())
        self.bindings = self.root / "bindings.dart"
        self.bindings.write_text("lookup('SherpaOnnxCreateOfflineRecognizer'); lookup('SherpaOnnxDestroyOfflineRecognizer');")

    def test_replacement_keeps_both_complete_c_abis_and_every_eager_ffi_lookup(self):
        result = build.verify_replacement(self.before, self.after, self.bindings, root=ROOT)
        self.assertEqual(result["exported_c_api_count"], 2)
        self.assertEqual(result["dart_binding_count"], 2)
        self.assertEqual(result["architectures"], ["arm64", "x86_64"])
        self.after.write_bytes(universal(EXPORTS[:-1]))
        with self.assertRaisesRegex(ValueError, "complete C ABI"):
            build.verify_replacement(self.before, self.after, self.bindings, root=ROOT)
        self.after.write_bytes(universal())
        self.bindings.write_text("lookup('SherpaOnnxNewRequiredAPI');")
        with self.assertRaisesRegex(ValueError, "eager Dart FFI"):
            build.verify_replacement(self.before, self.after, self.bindings, root=ROOT)

    def test_coreml_private_exports_support_floor_and_architecture_contracts(self):
        with self.assertRaisesRegex(ValueError, "CoreML provider linkage"):
            build.binary_contract(self.before, root=ROOT, require_coreml=True)
        self.after.write_bytes(universal([*EXPORTS, "_private_cpp_runtime"]))
        with self.assertRaisesRegex(ValueError, "C ABI/platform/install"):
            build.binary_contract(self.after, root=ROOT)
        self.after.write_bytes(dylib(minimum=15 << 16))
        with self.assertRaisesRegex(ValueError, "C ABI/platform/install"):
            build.binary_contract(self.after, root=ROOT, architectures=["arm64"])
        self.after.write_bytes(dylib())
        with self.assertRaisesRegex(ValueError, "architecture coverage"):
            build.binary_contract(self.after, root=ROOT)

    def test_payload_identity_survives_architecture_extraction_and_detects_code_changes(self):
        universal_identity = build.payload_fingerprints(self.after, root=ROOT)
        self.after.write_bytes(dylib())
        thin_identity = build.payload_fingerprints(self.after, root=ROOT, architectures=["arm64"])
        self.assertEqual(thin_identity, {"arm64": universal_identity["arm64"]})
        changed = bytearray(self.after.read_bytes())
        changed[1024:1028] = b"evil"
        self.after.write_bytes(changed)
        self.assertNotEqual(build.payload_fingerprints(self.after, root=ROOT, architectures=["arm64"]), thin_identity)

    def test_upstream_archive_pin_checks_all_native_inputs(self):
        package = self.root / "package"
        package.mkdir()
        (package / "native.dylib").write_bytes(b"pinned library")
        pin = {"version": "2.0.1", "pub_archive_sha256": "a" * 64, "files": build.tree_hashes(package)}
        (self.root / "pubspec.lock").write_text('  sherpa_onnx_macos:\n    description:\n      sha256: ' + "a" * 64 + '\n    version: "2.0.1"\n')
        build.validate_upstream(self.root, package, {"upstream_plugin": pin})
        (package / "native.dylib").write_bytes(b"changed library")
        with self.assertRaisesRegex(ValueError, "reviewed archive"):
            build.validate_upstream(self.root, package, {"upstream_plugin": pin})

    def test_cmake_keeps_shared_model_profile_and_links_provider_frameworks(self):
        speech = json.loads((ROOT / "scripts/apple/sherpa-ios.lock.json").read_text())
        for architecture in build.ARCHITECTURES:
            command = build.cmake_command(self.root / "source", self.root / "native", {}, speech, architecture)
            self.assertIn("-DCMAKE_OSX_ARCHITECTURES=" + architecture, command)
            self.assertIn("-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0", command)
            self.assertIn("-DFETCHCONTENT_FULLY_DISCONNECTED=ON", command)
            self.assertIn("-DSHERPA_ONNX_ENABLE_C_API=ON", command)
            self.assertTrue(any("-framework CoreML" in value and "-framework Accelerate" in value for value in command))
            self.assertFalse(any("DISABLE_COREML" in value or "-Os" in value for value in command))

    def test_prepared_plugin_path_and_native_payload_must_match_receipt(self):
        dart = self.root / "dart"
        (dart / "lib/src").mkdir(parents=True)
        (dart / "lib/src/sherpa_onnx_bindings.dart").write_bytes(self.bindings.read_bytes())
        identity = {"policy": "reviewed", "dart_bindings": build.sha256(dart / "lib/src/sherpa_onnx_bindings.dart")}
        cache = self.root / "build/macos-sherpa-native"
        output = cache / build.ort.cache_key(identity)
        plugin = output / "plugin"
        binary = plugin / build.BINARY
        binary.parent.mkdir(parents=True)
        binary.write_bytes(self.after.read_bytes())
        receipt = {"identity": identity, "files": build.tree_hashes(plugin),
                   "payload_fingerprints": build.payload_fingerprints(binary, root=ROOT)}
        (output / "build-receipt.json").write_text(json.dumps(receipt))
        (cache / "plugin-path.txt").write_text(str(plugin))
        symlink = self.root / "macos/Flutter/ephemeral/.symlinks/plugins" / build.PACKAGE
        symlink.parent.mkdir(parents=True)
        symlink.symlink_to(plugin)
        with patch.object(build, "load_locks", return_value=({}, {})), \
                patch.object(build.shared, "package_root", return_value=dart), \
                patch.object(build.shared, "validate_dart_package"), \
                patch.object(build, "profile_identity", return_value={"policy": "reviewed"}), \
                patch.object(build, "payload_fingerprints", return_value=receipt["payload_fingerprints"]), \
                patch.object(build.ort, "validate_prepared_receipts"), \
                patch.object(build, "export_symbol_evidence"):
            self.assertEqual(build.check_build(self.root)[0], plugin)
            symlink.unlink()
            symlink.symlink_to(dart)
            with self.assertRaisesRegex(ValueError, "not using the prepared"):
                build.check_build(self.root)

    def test_current_native_profile_and_real_app_consumer_remain_bound(self):
        lock, speech = build.load_locks(ROOT)
        self.assertEqual(lock["upstream_plugin"]["version"], speech["version"])
        self.assertEqual(set(build.profile_identity(ROOT, lock, speech)["onnxruntime"]["architectures"]), set(build.ARCHITECTURES))

    def test_cold_recovery_checks_sealed_provenance_without_cache_or_mutation(self):
        app = self.root / "Player.app"
        binary = app / "Contents/Frameworks" / build.BINARY.name
        binary.parent.mkdir(parents=True)
        binary.write_bytes(self.after.read_bytes())
        contract = build.verify_replacement(self.before, self.after, self.bindings, root=ROOT)
        receipt = {"schema_version": 1, "identity": {"policy": "reviewed"}, "contract": contract,
                   "onnxruntime_build": {"arm64": {}, "x86_64": {}},
                   "payload_fingerprints": build.payload_fingerprints(binary, root=ROOT),
                   "original_universal_binary_bytes": self.before.stat().st_size,
                   "universal_binary_bytes": binary.stat().st_size, "runtime_qualification": "not-performed-by-this-build"}
        pin = {"preserved": {"complete_c_api_count": 2}, "c_api_exports_sha256": hashlib.sha256(
            json.dumps(sorted(EXPORTS), sort_keys=True).encode()).hexdigest()}
        provenance = app / build.PROVENANCE
        provenance.parent.mkdir(parents=True)
        provenance.write_text(json.dumps(build.portable_receipt(receipt)))
        original_provenance = provenance.read_bytes()
        with patch.object(build, "check_build", side_effect=AssertionError("Cold recovery must not require native cache")), \
                patch.object(build, "load_locks", return_value=(pin, {})), \
                patch.object(build, "profile_identity", return_value={"policy": "reviewed"}), \
                patch.object(build.ort, "validate_prepared_receipts"):
            self.assertEqual(build.verify_bundle(ROOT, app)["evidence"], "bundled-build-provenance")
            binary.write_bytes(dylib())
            self.assertEqual(build.verify_bundle(ROOT, app, ["arm64"])["architectures"], ["arm64"])
            self.assertEqual(provenance.read_bytes(), original_provenance)
            changed = bytearray(binary.read_bytes())
            changed[1024:1028] = b"evil"
            binary.write_bytes(changed)
            with self.assertRaisesRegex(ValueError, "prepared Sherpa runtime payload"):
                build.verify_bundle(ROOT, app, ["arm64"])
            receipt["identity"]["policy"] = "another source"
            provenance.write_text(json.dumps(build.portable_receipt(receipt)))
            with self.assertRaisesRegex(ValueError, "selected source/profile"):
                build.verify_bundle(ROOT, app, ["arm64"])

    def test_only_prepared_xcode_pass_can_create_new_bundle_provenance(self):
        app = self.root / "Player.app"
        binary = app / "Contents/Frameworks" / build.BINARY.name
        binary.parent.mkdir(parents=True)
        binary.write_bytes(self.after.read_bytes())
        receipt = {"schema_version": 1, "identity": {}, "contract": {}, "onnxruntime_build": {},
                   "payload_fingerprints": build.payload_fingerprints(binary, root=ROOT),
                   "original_universal_binary_bytes": binary.stat().st_size,
                   "universal_binary_bytes": binary.stat().st_size, "runtime_qualification": "not-performed-by-this-build"}
        with self.assertRaisesRegex(ValueError, "missing its bounded speech build provenance"):
            build.verify_bundle(ROOT, app)
        with patch.object(build, "check_build", return_value=(self.root, receipt)), \
                patch.object(build, "validate_receipt_identity"):
            self.assertEqual(build.verify_bundle(ROOT, app, from_prepared=True)["evidence"], "prepared-source-build")
        self.assertEqual(json.loads((app / build.PROVENANCE).read_text()), build.portable_receipt(receipt))

    def test_pods_and_precompile_final_bundle_checks_are_wired(self):
        podfile = (ROOT / "macos/Podfile").read_text()
        project = (ROOT / "macos/Runner.xcodeproj/project.pbxproj").read_text()
        hook = (ROOT / "scripts/apple/sherpa_macos_pods.rb").read_text()
        self.assertIn("pleazyng_use_prepared_macos_sherpa_plugin", podfile)
        self.assertIn("next plugins unless platform == 'macos'", hook)
        self.assertIn("plugin.merge('path' => path)", hook)
        self.assertIn("build_sherpa_macos.py", project)
        self.assertIn("--check-build", project)
        self.assertIn("sherpa-runtime.json", project)


if __name__ == "__main__":
    unittest.main()
