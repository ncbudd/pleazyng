import hashlib
from pathlib import Path
import struct
import tempfile
import unittest

import thin_macos_app as thin


def image(cpu, payload=b"native code", platform=1):
    commands = struct.pack("<6I", 0x32, 24, platform, 14 << 16, 14 << 16, 0)
    commands += struct.pack("<II16s", 0x1b, 24, bytes([cpu & 255]) * 16)
    return struct.pack("<8I", 0xfeedfacf, cpu, 0, 6, 2, len(commands), 0, 0) + commands + payload


def universal():
    arm = image(0x100000c)
    intel = image(0x1000007, b"Intel machine code")
    table = struct.pack(">7I", 0xcafebabe, 2, 0x100000c, 0, 4096, len(arm), 12)
    table += struct.pack(">5I", 0x1000007, 0, 8192, len(intel), 12)
    return table.ljust(4096, b"\0") + arm + bytes(8192 - 4096 - len(arm)) + intel


class ThinMacosTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.source = self.root / "Universal.app"
        (self.source / "Contents/MacOS").mkdir(parents=True)
        (self.source / "Contents/MacOS/Pleazyng").write_bytes(universal())
        resources = self.source / "Contents/Resources"
        resources.mkdir()
        (resources / "complete-corresponding-source.tar.xz").write_bytes(b"complete source and licenses")

    def test_both_architectures_keep_every_resource_and_original_uuid(self):
        before = {str(path.relative_to(self.source)): path.read_bytes()
                  for path in self.source.rglob("*") if path.is_file()}
        for architecture in thin.ARCHITECTURES:
            output = self.root / (architecture + ".app")
            report = thin.thin_app(self.source, output, architecture)
            self.assertTrue(report["requires_signing_and_notarization"])
            self.assertTrue(report["resources_and_links_preserved"])
            self.assertGreater(report["removed_file_bytes"], 0)
            row = report["images"]["Contents/MacOS/Pleazyng"]["selected_slice"]
            self.assertEqual(row["architecture"], architecture)
            self.assertEqual(hashlib.sha256((output / "Contents/MacOS/Pleazyng").read_bytes()).hexdigest(), row["sha256"])
            self.assertEqual((output / "Contents/Resources/complete-corresponding-source.tar.xz").read_bytes(), b"complete source and licenses")
        after = {str(path.relative_to(self.source)): path.read_bytes()
                 for path in self.source.rglob("*") if path.is_file()}
        self.assertEqual(before, after)

    def test_versioned_framework_and_nested_helper_are_thinned(self):
        framework = self.source / "Contents/Frameworks/Media.framework"
        (framework / "Versions/A").mkdir(parents=True)
        (framework / "Versions/A/Media").write_bytes(universal())
        (framework / "Versions/Current").symlink_to("A")
        (framework / "Media").symlink_to("Versions/Current/Media")
        helper = self.source / "Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        helper.parent.mkdir(parents=True)
        helper.write_bytes(universal())
        (self.root / "scratch").mkdir()
        (self.root / "build").symlink_to("scratch", target_is_directory=True)
        output = self.root / "build/Thin.app"
        result = thin.thin_app(self.source, output, "arm64")
        self.assertEqual(len(result["images"]), 3)
        self.assertTrue((output / "Contents/Frameworks/Media.framework/Media").is_symlink())
        self.assertEqual((output / helper.relative_to(self.source)).read_bytes(), image(0x100000c))

    def test_missing_architecture_fails_before_creating_output(self):
        (self.source / "Contents/MacOS/IntelOnlyHelper").write_bytes(image(0x1000007))
        output = self.root / "Thin.app"
        with self.assertRaisesRegex(ValueError, "Missing or ambiguous arm64"):
            thin.thin_app(self.source, output, "arm64")
        self.assertFalse(output.exists())

    def test_external_links_and_overlapping_destination_are_rejected(self):
        output = self.root / "Thin.app"
        (self.source / "Contents/escape").symlink_to(self.root)
        with self.assertRaisesRegex(ValueError, "external symlink"):
            thin.thin_app(self.source, output, "arm64")
        (self.source / "Contents/escape").unlink()
        with self.assertRaisesRegex(ValueError, "separate"):
            thin.thin_app(self.source, self.source / "Nested.app", "arm64")
        output.mkdir()
        with self.assertRaisesRegex(ValueError, "new destination"):
            thin.thin_app(self.source, output, "arm64")

    def test_wrong_platform_and_corrupt_load_commands_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "only macOS"):
            thin.selected_slice(image(0x100000c, platform=2), "arm64")
        data = bytearray(image(0x100000c))
        struct.pack_into("<I", data, 36, 7)
        with self.assertRaisesRegex(ValueError, "load command size"):
            thin.selected_slice(bytes(data), "arm64")


if __name__ == "__main__":
    unittest.main()
