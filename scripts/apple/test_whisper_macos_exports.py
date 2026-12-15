import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

import whisper_macos_exports as whisper
from test_whisper_ios_exports import fixture, ROOT


def universal(names, **options):
    arm = fixture(names, cpu=0x100000c, platform=1, minimum=0x0e0000, **options)
    intel = fixture(names, cpu=0x1000007, platform=1, minimum=0x0e0000, **options)
    table = struct.pack(">7I", 0xcafebabe, 2, 0x100000c, 0, 4096, len(arm), 12)
    table += struct.pack(">5I", 0x1000007, 0, 8192, len(intel), 12)
    return table.ljust(4096, b"\0") + arm + bytes(8192 - 4096 - len(arm)) + intel


class MacosWhisperTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.policy = whisper.read_policy(ROOT)
        self.binary = self.root / whisper.RUNTIME

    def test_complete_bridge_verified_for_both_architectures(self):
        self.binary.write_bytes(universal(self.policy["exports"]))
        result = whisper.verify_binary(ROOT, self.binary, self.policy)
        self.assertEqual({row["architecture"] for row in result["slices"]}, {"arm64", "x86_64"})
        self.assertEqual(len(result["exports"]), 35)

    def test_missing_architecture_private_exports_and_missing_api_fail(self):
        self.binary.write_bytes(fixture(self.policy["exports"], platform=1, minimum=0x0e0000))
        with self.assertRaisesRegex(ValueError, "architecture coverage"):
            whisper.verify_binary(ROOT, self.binary, self.policy)
        for names in (self.policy["exports"][1:], [*self.policy["exports"], "_whisper_full"]):
            self.binary.write_bytes(universal(names))
            with self.assertRaisesRegex(ValueError, "complete bridge"):
                whisper.verify_binary(ROOT, self.binary, self.policy)

    def test_post_thinning_verification_and_platform_floor_checks(self):
        self.binary.write_bytes(fixture(self.policy["exports"], platform=1, minimum=0x0e0000))
        self.assertTrue(whisper.verify_binary(ROOT, self.binary, self.policy, architectures=["arm64"])["verified"])
        for platform, minimum in ((2, 0x0e0000), (1, 0x0f0000)):
            self.binary.write_bytes(fixture(self.policy["exports"], platform=platform, minimum=minimum))
            with self.assertRaisesRegex(ValueError, "platform or raised"):
                whisper.verify_binary(ROOT, self.binary, self.policy, architectures=["arm64"])

    def test_versioned_bundle_and_nested_native_consumers(self):
        app = self.root / "Player.app"
        framework = app / "Contents/Frameworks" / (whisper.RUNTIME + ".framework")
        (framework / "Versions/A").mkdir(parents=True)
        (framework / "Versions/A" / whisper.RUNTIME).write_bytes(universal(self.policy["exports"]))
        (framework / "Versions/Current").symlink_to("A")
        (framework / whisper.RUNTIME).symlink_to("Versions/Current/" + whisper.RUNTIME)
        consumer = app / "Contents/Helpers/Thing.app/Contents/MacOS/Thing"
        consumer.parent.mkdir(parents=True)
        consumer.write_bytes(universal([], image="Thing", imports=["_fw_create"]))
        self.assertEqual(whisper.verify_bundle(ROOT, app, self.policy)["linked_whisper_imports"], ["_fw_create"])
        consumer.write_bytes(universal([], image="Thing", imports=["_ggml_opt_fit"]))
        with self.assertRaisesRegex(ValueError, "private Whisper implementation"):
            whisper.verify_bundle(ROOT, app, self.policy)

    def test_macos_direct_native_imports_are_guarded(self):
        (self.root / "scripts/apple").mkdir(parents=True)
        (self.root / "scripts/apple" / whisper.LOCK_NAME).write_text(json.dumps(self.policy))
        directory = self.root / "macos/Runner"
        directory.mkdir(parents=True)
        (directory / "Direct.mm").write_text("#include <whisper.h>\n")
        with patch.object(whisper.shared, "validate_inputs", return_value={}):
            with self.assertRaisesRegex(ValueError, "native Whisper implementation consumer"):
                whisper.validate_inputs(self.root, self.policy)

    def test_debug_not_affected_and_release_link_settings_checked(self):
        self.assertFalse(whisper.verify_xcode(self.root, self.policy, {"CONFIGURATION": "Debug"})["verified"])
        with patch.object(whisper, "validate_inputs", return_value={"package_root": str(self.root / "package")}):
            with self.assertRaisesRegex(ValueError, "source-link settings"):
                whisper.verify_xcode(self.root, self.policy, {"CONFIGURATION": "Release", "PLATFORM_NAME": "macosx"})

    def test_pod_and_final_bundle_hooks_are_wired(self):
        podfile = (ROOT / "macos/Podfile").read_text()
        project = (ROOT / "macos/Runner.xcodeproj/project.pbxproj").read_text()
        hook = (ROOT / "scripts/apple/whisper_macos_pods.rb").read_text()
        self.assertIn("pleazyng_configure_macos_whisper_exports(installer, __dir__, native_plugin_profile)", podfile)
        self.assertIn("EXPORTED_SYMBOLS_FILE[sdk=macosx*]", hook)
        self.assertIn("Release:macosx", hook)
        self.assertIn("whisper_macos_exports.py", project)
        self.assertIn("--xcode-bundle", project)


if __name__ == "__main__":
    unittest.main()
