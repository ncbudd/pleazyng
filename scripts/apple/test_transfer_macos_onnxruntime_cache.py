import contextlib
import fcntl
import io
import json
import os
from pathlib import Path
import shutil
import unittest
from unittest import mock

import build_onnxruntime_macos as build
import build_sherpa_ios as common
import test_build_onnxruntime_macos as native_fixture
import transfer_macos_onnxruntime_cache as transfer


class MacosRuntimeCacheTransferTests(unittest.TestCase):
    def setUp(self):
        native_fixture.MacosOnnxTests.setUp(self)
        (self.root / "scripts/apple/sherpa-ios.lock.json").write_text(json.dumps(self.speech))
        self.toolchain_patch = mock.patch.object(build, "toolchain_identity", return_value=self.toolchain)
        self.toolchain_patch.start()
        self.addCleanup(self.toolchain_patch.stop)
        rebuild = mock.patch.object(build, "prepare", side_effect=AssertionError("cache transfer must never rebuild"))
        rebuild.start()
        self.addCleanup(rebuild.stop)
        self.identities = transfer.selected_identities(self.root)
        self.key = build.cache_key(self.identities)
        self.cache_root = self.root / "workflow-checkout/.cache/pleazyng-macos-onnxruntime"
        self.grouped = self.cache_root / self.key
        self.native = self.root / "build/macos-onnxruntime-native"

    def completed(self, architectures=build.ARCHITECTURES):
        for architecture in architectures:
            cache, binary, _, receipt = native_fixture.MacosOnnxTests.cached(self, architecture)
            artifact = binary.parents[1]
            (artifact / "Notices").mkdir()
            (artifact / "Notices/onnxruntime-LICENSE").write_text("complete license")
            (artifact / "Notices/onnxruntime-ThirdPartyNotices.txt").write_text("complete notices")
            (binary.parent / "Headers").mkdir()
            (binary.parent / "Headers/onnxruntime_c_api.h").write_text("preserved public API")
            receipt["files"] = common.tree_hashes(artifact)
            (binary.parents[2] / "build-receipt.json").write_text(json.dumps(receipt))
        return cache

    def run_transfer(self, *, restore=False):
        return transfer.transfer(self.root, self.cache_root, self.key, restore=restore)

    def snapshot(self, root):
        return {str(p.relative_to(root)): p.read_bytes() for p in root.rglob("*") if p.is_file()}

    def selected(self, cache, architecture="arm64"):
        return cache / build.cache_key(self.identities[architecture])

    def test_completed_pair_round_trips_between_distinct_apfs_build_links(self):
        first = self.root / "apfs-first-build"
        first.mkdir()
        (self.root / "build").symlink_to(first, target_is_directory=True)
        self.completed()
        (self.native / ".build-incomplete/source").mkdir(parents=True)
        (self.native / ".build-incomplete/source/private.txt").write_text("must stay local")
        (self.native / "downloads").mkdir()
        (self.native / "downloads/source.tar.gz").write_bytes(b"not an artifact")
        self.assertTrue(self.run_transfer())
        self.assertEqual({p.name for p in self.grouped.iterdir()},
                         {build.cache_key(i) for i in self.identities.values()})
        for output in self.grouped.iterdir():
            self.assertEqual({p.name for p in output.iterdir()}, transfer.OUTPUT_NAMES)
        persisted = self.snapshot(self.grouped)
        self.assertFalse(any("private.txt" in name or "source.tar.gz" in name for name in persisted))
        (self.root / "build").unlink()
        second = self.root / "unrelated-apfs-second-build"
        second.mkdir()
        (self.root / "build").symlink_to(second, target_is_directory=True)
        self.assertTrue(self.run_transfer(restore=True))
        transfer.verify_pair(self.native, self.identities, strict=True)
        self.assertEqual(self.snapshot(self.native), persisted)
        self.assertEqual(self.snapshot(self.grouped), persisted)

    def test_missing_and_incomplete_local_builds_are_explicit_nonpublishing_misses(self):
        self.assertFalse(self.run_transfer())
        self.assertFalse(self.cache_root.exists())
        self.assertFalse(self.run_transfer(restore=True))
        self.assertFalse(self.native.exists())
        self.completed(("arm64",))
        self.assertFalse(self.run_transfer())
        self.assertFalse(self.cache_root.exists())
        other = self.selected(self.native, "x86_64")
        (other / "artifact").mkdir(parents=True)
        self.assertFalse(self.run_transfer())
        self.assertFalse(self.cache_root.exists())

    def test_workflow_cli_outputs_only_success_or_miss_fields(self):
        options = ["--root", str(self.root), "--cache-root", str(self.cache_root), "--key", self.key]
        for action, expected in (("--restore", "restored=false\n"), ("--export", "verified=false\n")):
            with self.subTest(action=action), contextlib.redirect_stdout(io.StringIO()) as output:
                transfer.main([*options, action])
                self.assertEqual(output.getvalue(), expected)
        self.completed()
        with contextlib.redirect_stdout(io.StringIO()) as output:
            transfer.main([*options, "--export"])
        self.assertEqual(output.getvalue(), "verified=true\n")
        shutil.rmtree(self.native)
        with contextlib.redirect_stdout(io.StringIO()) as output:
            transfer.main([*options, "--restore"])
        self.assertEqual(output.getvalue(), "restored=true\n")

    def test_combined_key_is_bound_to_current_toolchain_and_profile(self):
        self.completed()
        with self.assertRaisesRegex(ValueError, "combined identity key"):
            transfer.transfer(self.root, self.cache_root, "0" * 24, restore=False)
        changed = {**self.toolchain, "sdk": "a different SDK"}
        with mock.patch.object(build, "toolchain_identity", return_value=changed):
            with self.assertRaisesRegex(ValueError, "combined identity key"):
                self.run_transfer()
        self.assertFalse(self.cache_root.exists())

    def test_corrupt_second_architecture_is_never_exported(self):
        self.completed()
        binary = self.selected(self.native, "x86_64") / "artifact/onnxruntime.framework/onnxruntime"
        binary.write_bytes(binary.read_bytes() + b"changed")
        with self.assertRaisesRegex(ValueError, "input/output hashes"):
            self.run_transfer()
        self.assertFalse(self.cache_root.exists())

    def test_partial_or_corrupt_persisted_pair_is_never_partly_restored(self):
        self.completed()
        self.assertTrue(self.run_transfer())
        shutil.rmtree(self.native)
        other = self.selected(self.grouped, "x86_64")
        receipt_path = other / "build-receipt.json"
        original = receipt_path.read_bytes()
        receipt = json.loads(original)
        receipt["settings"]["onnxruntime_USE_COREML"] = "OFF"
        receipt_path.write_text(json.dumps(receipt))
        with self.assertRaisesRegex(ValueError, "preserved runtime contract"):
            self.run_transfer(restore=True)
        self.assertFalse(self.native.exists())
        receipt_path.write_bytes(original)
        shutil.rmtree(other)
        with self.assertRaisesRegex(ValueError, "both completed architecture"):
            self.run_transfer(restore=True)
        self.assertFalse(self.native.exists())

    def test_existing_complete_local_and_persisted_caches_are_verified_noops(self):
        self.completed()
        self.assertTrue(self.run_transfer())
        native_before = self.snapshot(self.native)
        persistent_before = self.snapshot(self.grouped)
        with mock.patch.object(transfer, "publish_pair", side_effect=AssertionError("must reuse complete cache")):
            self.assertTrue(self.run_transfer())
            self.assertTrue(self.run_transfer(restore=True))
        self.assertEqual(self.snapshot(self.native), native_before)
        self.assertEqual(self.snapshot(self.grouped), persistent_before)
        receipt_path = self.selected(self.grouped) / "build-receipt.json"
        receipt_path.write_text("{}")
        damaged_before = self.snapshot(self.grouped)
        with self.assertRaises(ValueError):
            self.run_transfer()
        self.assertEqual(self.snapshot(self.grouped), damaged_before)

    def test_partial_existing_destination_is_left_unchanged(self):
        self.completed()
        self.assertTrue(self.run_transfer())
        shutil.rmtree(self.selected(self.native, "x86_64"))
        before = self.snapshot(self.native)
        with self.assertRaisesRegex(ValueError, "partial local runtime cache"):
            self.run_transfer(restore=True)
        self.assertEqual(self.snapshot(self.native), before)

    def test_links_anywhere_in_selected_output_or_cache_namespace_are_rejected(self):
        self.completed()
        selected = self.selected(self.native)
        paths = [selected / "build-receipt.json", selected / "artifact/onnxruntime.framework/onnxruntime",
                 selected / "artifact", selected, self.native]
        for path in paths:
            with self.subTest(path=path):
                saved = self.root / "saved-original"
                path.rename(saved)
                path.symlink_to(saved, target_is_directory=saved.is_dir())
                try:
                    with self.assertRaisesRegex(ValueError, "Symlinks"):
                        self.run_transfer()
                    self.assertFalse(self.grouped.exists())
                finally:
                    path.unlink()
                    saved.rename(path)
        self.assertTrue(self.run_transfer())
        shutil.rmtree(self.native)
        for path in (self.grouped, self.cache_root, self.cache_root.parent):
            with self.subTest(path=path):
                saved = self.root / "saved-original"
                path.rename(saved)
                path.symlink_to(saved, target_is_directory=True)
                try:
                    with self.assertRaisesRegex(ValueError, "Symlinks"):
                        self.run_transfer(restore=True)
                    self.assertFalse(self.native.exists())
                finally:
                    path.unlink()
                    saved.rename(path)

    def test_special_files_hardlinks_and_unrecorded_directories_are_rejected(self):
        self.completed()
        artifact = self.selected(self.native) / "artifact"
        unexpected = artifact / "onnxruntime.framework/unexpected"
        for kind in ("fifo", "hardlink", "empty-directory"):
            with self.subTest(kind=kind):
                if kind == "fifo":
                    os.mkfifo(unexpected)
                elif kind == "hardlink":
                    os.link(artifact / "onnxruntime.framework/onnxruntime", unexpected)
                else:
                    unexpected.mkdir()
                try:
                    with self.assertRaises(ValueError):
                        self.run_transfer()
                    self.assertFalse(self.grouped.exists())
                finally:
                    unexpected.rmdir() if unexpected.is_dir() else unexpected.unlink()

    def test_extra_entries_cannot_enter_persistent_or_selected_output(self):
        self.completed()
        extra = self.selected(self.native) / "source"
        extra.mkdir()
        with self.assertRaisesRegex(ValueError, "Unexpected entries"):
            self.run_transfer()
        self.assertFalse(self.grouped.exists())
        extra.rmdir()
        self.assertTrue(self.run_transfer())
        shutil.rmtree(self.native)
        for name in (".build-private", "downloads", "wrong-architecture-key"):
            with self.subTest(name=name):
                extra = self.grouped / name
                extra.mkdir()
                try:
                    with self.assertRaisesRegex(ValueError, "unexpected entries"):
                        self.run_transfer(restore=True)
                    self.assertFalse(self.native.exists())
                finally:
                    extra.rmdir()

    def test_copy_failure_does_not_publish_first_architecture_or_leave_staging(self):
        self.completed()
        original = transfer.shutil.copytree
        first_key = build.cache_key(self.identities["arm64"])
        second_key = build.cache_key(self.identities["x86_64"])

        def fail_second(source, destination, *args, **kwargs):
            if Path(source).name == second_key:
                self.assertTrue((Path(destination).parent / first_key).is_dir())
                raise OSError("interrupted second architecture copy")
            return original(source, destination, *args, **kwargs)

        with mock.patch.object(transfer.shutil, "copytree", side_effect=fail_second):
            with self.assertRaisesRegex(OSError, "interrupted second"):
                self.run_transfer()
        self.assertFalse(self.grouped.exists())
        self.assertEqual({p.name for p in self.cache_root.iterdir()}, {".transfer.lock"})
        self.assertTrue(self.run_transfer())
        shutil.rmtree(self.native)
        with mock.patch.object(transfer.shutil, "copytree", side_effect=fail_second):
            with self.assertRaisesRegex(OSError, "interrupted second"):
                self.run_transfer(restore=True)
        self.assertFalse(self.native.exists())
        self.assertFalse(list(self.native.parent.glob(".macos-ort-transfer-*")))

    def test_copied_pair_is_verified_again_before_its_atomic_publication(self):
        self.completed()
        original = transfer.shutil.copytree
        key = build.cache_key(self.identities["x86_64"])

        def change_copied_archive(source, destination, *args, **kwargs):
            result = original(source, destination, *args, **kwargs)
            if Path(source).name == key:
                binary = Path(destination) / "artifact/onnxruntime.framework/onnxruntime"
                binary.write_bytes(binary.read_bytes() + b"changed during transfer")
            return result

        with mock.patch.object(transfer.shutil, "copytree", side_effect=change_copied_archive):
            with self.assertRaisesRegex(ValueError, "input/output hashes"):
                self.run_transfer()
        self.assertFalse(self.grouped.exists())
        self.assertFalse(list(self.cache_root.glob(".macos-ort-transfer-*")))

    def test_transfer_does_not_copy_from_an_active_native_builder(self):
        self.completed()
        with (self.native / ".lock").open("a") as lease:
            fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaisesRegex(ValueError, "cache is in use"):
                self.run_transfer()
        self.assertFalse(self.cache_root.exists())


if __name__ == "__main__":
    unittest.main()
