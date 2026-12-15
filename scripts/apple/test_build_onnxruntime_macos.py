import copy
import json
from pathlib import Path
import struct
import tempfile
import unittest

import build_onnxruntime_macos as build
import build_sherpa_ios as common


def archive(architecture="arm64", *, platform=1, minimum=14 << 16, code=b"runtime"):
    cpu, subtype = (0x100000c, 0) if architecture == "arm64" else (0x1000007, 3)
    command = struct.pack("<6I", 0x32, 24, platform, minimum, 27 << 16, 0)
    member = struct.pack("<8I", 0xfeedfacf, cpu, subtype, 1, 1, len(command), 0, 0) + command + code
    header = f"{'runtime.o/':<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(member):<10}`\n".encode()
    return b"!<arch>\n" + header + member + (b"\n" if len(member) % 2 else b"")


class MacosOnnxTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        scripts = self.root / "scripts/apple"
        scripts.mkdir(parents=True)
        for name in ("build_onnxruntime_ios.py", "build_onnxruntime_macos.py", "build_sherpa_ios.py"):
            (scripts / name).write_text("reviewed source " + name)
        (self.root / "lib").mkdir()
        consumer = self.root / "lib/speech.dart"
        consumer.write_text("import 'package:sherpa_onnx/sherpa_onnx.dart';")
        config = scripts / "operators.config"
        config.write_text("ai.onnx;13;Add\n")
        self.profile = {"version": "1.28.2", "source": {"sha256": "0" * 64}, "dependencies": [],
                        "python_dependency": {"sha256": "1" * 64}, "providers": build.PROVIDERS,
                        "deployment_target": "15.5", "consumer_files": {"lib/speech.dart": common.sha256(consumer)},
                        "operator_config": {"path": "scripts/apple/operators.config", "sha256": common.sha256(config)}}
        lock = scripts / "runtime.lock.json"
        lock.write_text(json.dumps(self.profile))
        self.speech = {"onnxruntime": {"version": "1.28.2", "build_lock": {
            "path": "scripts/apple/runtime.lock.json", "sha256": common.sha256(lock)}},
            "app_profile": {"consumer_files": self.profile["consumer_files"]}}
        self.toolchain = {"python": [3, 12, 0], "host_architecture": "arm64", "xcode": "Xcode",
                          "sdk": "SDK", "clang": "Clang", "cmake": "CMake"}

    def cached(self, architecture="arm64"):
        identity = build.runtime_identity(self.root, self.profile, self.toolchain, architecture)
        cache = self.root / "build/macos-onnxruntime-native"
        output = cache / build.cache_key(identity)
        artifact = output / "artifact"
        binary = artifact / "onnxruntime.framework/onnxruntime"
        binary.parent.mkdir(parents=True)
        binary.write_bytes(archive(architecture))
        receipt = {"schema_version": 1, "identity": identity, "settings": build.settings(architecture),
                   "providers": build.PROVIDERS, "tensor_type_overrides_unchanged": True,
                   "dependency_archives": {}, "contract": build.static_contract(binary, architecture),
                   "files": common.tree_hashes(artifact)}
        (output / "build-receipt.json").write_text(json.dumps(receipt))
        return cache, binary, identity, receipt

    def test_real_archive_header_architecture_platform_and_floor_checked(self):
        binary = self.root / "archive"
        for architecture in build.ARCHITECTURES:
            binary.write_bytes(archive(architecture))
            self.assertEqual(build.static_contract(binary, architecture)["architecture"], architecture)
            with self.assertRaisesRegex(ValueError, "wrong architecture"):
                build.static_contract(binary, "x86_64" if architecture == "arm64" else "arm64")
        for options in ({"platform": 2}, {"minimum": 15 << 16}):
            binary.write_bytes(archive(**options))
            with self.assertRaises(ValueError):
                build.static_contract(binary, "arm64")
        binary.write_bytes(archive()[:-2])
        with self.assertRaises(ValueError):
            build.static_contract(binary, "arm64")

    def test_build_preserves_provider_model_type_and_error_paths_for_each_architecture(self):
        for architecture in build.ARCHITECTURES:
            command = build.build_command(self.root / "source", self.root / "build", self.root / "operators.config", architecture)
            self.assertIn("--use_coreml", command)
            self.assertIn("--use_xnnpack", command)
            self.assertNotIn("--minimal_build", command)
            self.assertNotIn("--disable_exceptions", command)
            self.assertNotIn("--ios", command)
            self.assertEqual(command[command.index("--macos") + 1], "MacOSX")
            self.assertEqual(command[command.index("--osx_arch") + 1], architecture)
            settings = build.settings(architecture)
            self.assertEqual(settings["onnxruntime_MINIMAL_BUILD"], "OFF")
            self.assertEqual(settings["onnxruntime_DISABLE_RTTI"], "OFF")
            self.assertEqual(settings["onnxruntime_DISABLE_FLOAT8_TYPES"], "OFF")

    def test_cache_identity_separates_architectures_but_reuses_ui_only_consumer_changes(self):
        arm = build.runtime_identity(self.root, self.profile, self.toolchain, "arm64")
        intel = build.runtime_identity(self.root, self.profile, self.toolchain, "x86_64")
        self.assertNotEqual(build.cache_key(arm), build.cache_key(intel))
        changed = copy.deepcopy(self.profile)
        changed["consumer_files"] = {"lib/speech.dart": "reviewed UI-only edit"}
        self.assertEqual(arm, build.runtime_identity(self.root, changed, self.toolchain, "arm64"))
        changed["operator_config"]["sha256"] = "2" * 64
        self.assertNotEqual(arm, build.runtime_identity(self.root, changed, self.toolchain, "arm64"))

    def test_provider_and_output_tampering_fail_cache_verification(self):
        cache, binary, identity, receipt = self.cached()
        build.verify_cache(cache, identity)
        binary.write_bytes(archive(code=b"changed runtime"))
        with self.assertRaisesRegex(ValueError, "input/output hashes"):
            build.verify_cache(cache, identity)
        binary.write_bytes(archive())
        receipt["settings"]["onnxruntime_USE_COREML"] = "OFF"
        (binary.parents[2] / "build-receipt.json").write_text(json.dumps(receipt))
        with self.assertRaisesRegex(ValueError, "preserved runtime contract"):
            build.verify_cache(cache, identity)

    def test_macos_native_consumer_and_both_nested_receipts_required(self):
        build.load_profile(self.root, self.speech)
        mac = self.root / "macos/Runner/New.mm"
        mac.parent.mkdir(parents=True)
        mac.write_text("SherpaOnnxCreateOfflineTts();\n")
        with self.assertRaisesRegex(ValueError, "consumer/model configuration changed"):
            build.load_profile(self.root, self.speech)
        mac.unlink()
        receipts = {architecture: self.cached(architecture)[3] for architecture in build.ARCHITECTURES}
        outer = {"identity": {"toolchain": self.toolchain}, "onnxruntime_build": receipts}
        build.validate_prepared_receipts(self.root, self.speech, outer)
        del receipts["x86_64"]
        with self.assertRaisesRegex(ValueError, "both architecture"):
            build.validate_prepared_receipts(self.root, self.speech, outer)

    def test_cmake_contract_rejects_accidental_minimal_runtime(self):
        path = self.root / "CMakeCache.txt"
        required = build.settings("arm64")
        path.write_text("\n".join(f"{key}:STRING={value}" for key, value in required.items()))
        self.assertEqual(build.validate_cmake_cache(path, "arm64"), required)
        path.write_text(path.read_text().replace("onnxruntime_MINIMAL_BUILD:STRING=OFF", "onnxruntime_MINIMAL_BUILD:STRING=ON"))
        with self.assertRaisesRegex(ValueError, "required provider/loader/type/error/platform"):
            build.validate_cmake_cache(path, "arm64")


if __name__ == "__main__":
    unittest.main()
