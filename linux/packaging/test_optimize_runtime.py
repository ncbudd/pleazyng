"""Verify loader-preserving deduplication and manifest-safe DV SDK pruning."""
from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("linux_runtime_size", Path(__file__).with_name("optimize-runtime.py"))
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)
from fetch_dv_tools import REQUIRED, verify as verify_dv


class VerifiedPruningTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.bundle = Path(self.temporary.name) / "app"
        (self.bundle / "lib").mkdir(parents=True)
        self.dv = self.bundle / "tools/dv"
        header = bytearray(20)
        header[:6] = b"\x7fELF\x02\x01"
        struct.pack_into("<H", header, 18, 62)
        files = {}
        for relative in (*REQUIRED, "lib/python3.12/config-3.12-linux/libpython3.12.a",
                         "lib/python3.12/encodings/utf_8.py", "notices/python-copyright"):
            path = self.dv / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(header if relative.endswith(".so") or relative == "bin/python3.12" else b"fixture source\n")
            path.chmod(0o755)
            files[relative] = runtime.digest(path)
        self.report = {"architecture": "x86_64", "files": files,
                       "lock": json.loads((ROOT / "tools/dv-engine/offline.lock.json").read_text())}
        self.original = json.dumps(self.report).encode()
        (self.dv / "provenance.json").write_bytes(self.original)
        (self.bundle / "lib/libtorrent-rasterbar.a").write_bytes(b"build input")

    def test_exact_sources_and_manifests_survive_static_library_removal(self):
        result = runtime.optimize(self.bundle)
        self.assertEqual(len(result["removedBuildInputs"]), 2)
        self.assertFalse((self.bundle / "lib/libtorrent-rasterbar.a").exists())
        self.assertFalse((self.dv / "lib/python3.12/config-3.12-linux/libpython3.12.a").exists())
        self.assertTrue((self.dv / "lib/python3.12/encodings/utf_8.py").is_file())
        self.assertTrue((self.dv / "notices/python-copyright").is_file())
        self.assertEqual((self.dv / "provenance.original.json").read_bytes(), self.original)
        verify_dv(self.dv, "x86_64")
        repeated = runtime.optimize(self.bundle)
        self.assertEqual(repeated["removedBuildInputs"], [])
        self.assertEqual(repeated["sharedLibraries"], [])
        self.assertEqual(repeated["before"], repeated["after"])

    def test_one_copy_of_identical_system_notices_is_retained_with_provenance(self):
        first = "notices/system/libgcc-s1-copyright"
        second = "notices/system/libstdc++6-copyright"
        (self.dv / first).parent.mkdir()
        for relative in (first, second):
            (self.dv / relative).write_text("identical copyright notice\n")
            self.report["files"][relative] = runtime.digest(self.dv / relative)
        (self.dv / "provenance.json").write_text(json.dumps(self.report))

        result = runtime.optimize(self.bundle)

        self.assertEqual(result["sharedSystemNotices"], [{
            "path": second, "sharedWith": first, "sha256": self.report["files"][first],
        }])
        self.assertEqual((self.dv / first).read_text(), "identical copyright notice\n")
        self.assertFalse((self.dv / second).exists())
        optimized = json.loads((self.dv / "provenance.json").read_text())
        self.assertEqual(optimized["packageOptimization"]["sharedSystemNotices"],
                         result["sharedSystemNotices"])
        verify_dv(self.dv, "x86_64")
        self.assertEqual(runtime.optimize(self.bundle)["sharedSystemNotices"], [])

    def test_invalid_input_is_rejected_before_pruning_anything(self):
        (self.dv / "bin/ffmpeg").write_text("tampered\n")
        with self.assertRaisesRegex(ValueError, "hash mismatch"):
            runtime.optimize(self.bundle)
        self.assertTrue((self.bundle / "lib/libtorrent-rasterbar.a").exists())
        self.assertEqual((self.dv / "provenance.json").read_bytes(), self.original)


@unittest.skipUnless(shutil.which("cc"), "C compiler required for loader qualification")
class IdenticalLibraryTests(unittest.TestCase):
    def test_identical_bytes_share_storage_and_both_private_loaders_survive_relocation(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            app = root / "app"
            libraries = app / "lib"
            private = app / "tools/dv/lib/runtime"
            private_bin = app / "tools/dv/bin"
            for directory in (libraries, private, private_bin):
                directory.mkdir(parents=True, exist_ok=True)
            source = root / "value.c"
            source.write_text("int value(void) { return 42; }\n")
            main = root / "main.c"
            main.write_text("int value(void); int main(void) { return value() != 42; }\n")
            library = libraries / "libvalue.so"
            subprocess.run(["cc", "-shared", "-fPIC", str(source), "-o", str(library)], check=True)
            shutil.copy2(library, private / library.name)
            (libraries / "libvalue-alias.so").symlink_to(library.name)
            for binary, rpath in ((app / "pleazyng", "$ORIGIN/lib"),
                                  (private_bin / "probe", "$ORIGIN/../lib/runtime")):
                subprocess.run(["cc", str(main), "-L" + str(libraries), "-lvalue", "-Wl,-rpath," + rpath,
                                "-o", str(binary)], check=True)
            before = runtime.size(app)
            records = runtime.share_identical_libraries(app)
            self.assertEqual(len(records), 1)
            self.assertEqual(before["uniqueFileBytes"] - runtime.size(app)["uniqueFileBytes"], library.stat().st_size)
            self.assertEqual(library.stat().st_ino, (private / library.name).stat().st_ino)
            self.assertTrue((libraries / "libvalue-alias.so").is_symlink())
            archive = root / "runtime.tar.gz"
            with tarfile.open(archive, "w:gz", dereference=False) as output:
                output.add(app, arcname="app")
            relocated = root / "relocated"
            with tarfile.open(archive) as source_archive:
                source_archive.extractall(relocated, filter="data")
            moved = relocated / "app"
            self.assertEqual((moved / "lib/libvalue.so").stat().st_ino,
                             (moved / "tools/dv/lib/runtime/libvalue.so").stat().st_ino)
            subprocess.run([str(moved / "pleazyng")], check=True)
            subprocess.run([str(moved / "tools/dv/bin/probe")], check=True)

    def test_different_code_is_never_consolidated_by_filename(self):
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary)
            source = app / "value.c"
            targets = [app / "lib/libvalue.so", app / "tools/dv/lib/runtime/libvalue.so"]
            for value, target in enumerate(targets):
                target.parent.mkdir(parents=True, exist_ok=True)
                source.write_text(f"int value(void) {{ return {value}; }}\n")
                subprocess.run(["cc", "-shared", "-fPIC", str(source), "-o", str(target)], check=True)
            self.assertEqual(runtime.share_identical_libraries(app), [])
            self.assertNotEqual(targets[0].stat().st_ino, targets[1].stat().st_ino)


if __name__ == "__main__":
    unittest.main()
