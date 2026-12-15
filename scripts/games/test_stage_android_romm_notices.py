import hashlib
import json
from pathlib import Path
import tempfile
import unittest

import stage_android_romm_notices as staging


class AndroidSourceStagingTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "native"
        self.output = self.root / "staged"
        self.abis = sorted(staging.ABIS)
        for abi in self.abis:
            directory = self.source / "romm-notices" / abi
            directory.mkdir(parents=True)
            (directory / "host").mkdir()
            (directory / "host/miniaudio.h").write_bytes(b"complete host source")
            records = []
            for core in sorted(staging.DEFAULT_CORES):
                archive = f"{core}.tar.xz"
                (directory / archive).write_bytes(core.encode())
                license = f"{core}.LICENSE"
                (directory / license).write_bytes(b"full notice")
                records.append({"core": core, "commit": staging.PINS[core]["commit"],
                                "sourceArchive": archive,
                                "sourceSha256": hashlib.sha256(core.encode()).hexdigest(),
                                "licenses": [license], "sha256": hashlib.sha256(abi.encode()).hexdigest()})
            manifest = {"schemaVersion": 1, "platform": "Android", "architecture": abi, "cores": records}
            (directory / "romm-cores.json").write_text(json.dumps(manifest))

    def stage(self, abis=None):
        return staging.stage(self.source, self.output, self.abis if abis is None else abis)

    def test_three_abis_retain_one_complete_source_tree_and_distinct_binary_receipts(self):
        receipt = self.stage()
        self.assertEqual(receipt["sourceCopies"], 1)
        self.assertEqual(len(list(self.output.rglob("*.tar.xz"))), len(staging.DEFAULT_CORES))
        shared = self.output / "romm-notices/shared"
        self.assertEqual((shared / "host/miniaudio.h").read_bytes(), b"complete host source")
        for abi in self.abis:
            manifest = json.loads((self.output / "romm-notices" / abi / "romm-cores.json").read_text())
            self.assertEqual(manifest["schemaVersion"], 2)
            self.assertEqual(manifest["sourceRoot"], "shared")
            for row in manifest["cores"]:
                self.assertEqual(staging.digest(shared / row["sourceArchive"]), row["sourceSha256"])
                self.assertEqual(row["sha256"], hashlib.sha256(abi.encode()).hexdigest())
                self.assertTrue(all((shared / name).is_file() for name in row["licenses"]))

    def test_single_abi_does_not_ship_stale_other_abi_receipts(self):
        self.stage()
        self.stage(["arm64-v8a"])
        receipts = list(self.output.rglob("romm-cores.json"))
        self.assertEqual([path.parent.name for path in receipts], ["arm64-v8a"])
        self.assertTrue((self.source / "romm-notices/x86_64/romm-cores.json").exists())

    def test_failure_preserves_last_complete_stage(self):
        self.stage()
        original = {str(path): path.read_bytes() for path in self.output.rglob("*") if path.is_file()}
        (self.source / "romm-notices/x86_64/host/miniaudio.h").write_bytes(b"different source")
        with self.assertRaisesRegex(ValueError, "differs between"):
            self.stage()
        self.assertEqual(original, {str(path): path.read_bytes() for path in self.output.rglob("*") if path.is_file()})

    def test_corrupt_archive_missing_license_unsafe_path_and_wrong_revision_rejected(self):
        directory = self.source / "romm-notices/arm64-v8a"
        manifest_path = directory / "romm-cores.json"
        original = manifest_path.read_text()
        for damage in ("digest", "path", "license", "revision", "abi"):
            with self.subTest(damage=damage):
                manifest = json.loads(original)
                row = manifest["cores"][0]
                if damage == "digest":
                    row["sourceSha256"] = "0" * 64
                elif damage == "path":
                    row["sourceArchive"] = "../arm64-v8a/" + row["sourceArchive"]
                elif damage == "license":
                    row["licenses"] = ["missing-LICENSE"]
                elif damage == "revision":
                    row["commit"] = "0" * 40
                else:
                    manifest["architecture"] = "x86_64"
                manifest_path.write_text(json.dumps(manifest))
                with self.assertRaises(ValueError):
                    self.stage()
                self.assertFalse(self.output.exists())
        manifest_path.write_text(original)

    def test_symlink_and_invalid_abi_selection_rejected(self):
        (self.source / "romm-notices/arm64-v8a/link").symlink_to(self.root)
        with self.assertRaisesRegex(ValueError, "symlink"):
            self.stage()
        for abis in ([], ["arm64-v8a", "arm64-v8a"], ["mips"]):
            with self.subTest(abis=abis), self.assertRaisesRegex(ValueError, "ABIs"):
                self.stage(abis)


if __name__ == "__main__":
    unittest.main()
