"""Exercise runtime pruning and stripping against real compiled ELF files."""
from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import native_payload as payload


class DevelopmentPayloadTests(unittest.TestCase):
    def test_only_runtime_build_inputs_are_pruned_and_sources_remain(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            removed = ("lib/libtorrent-rasterbar.a", "lib/cmake/libtorrent/config.cmake",
                       "include/libtorrent/session.hpp", "lib/pkgconfig/libtorrent.pc")
            retained = ("lib/libplezy_torrent.so", "lib/romm-notices/host/include/miniaudio.h",
                        "lib/romm-notices/build-recipe/source.a", "assets/story.a")
            for relative in (*removed, *retained):
                target = root / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(relative)
            records = payload.prune_development_files(root)
            self.assertEqual({row["path"] for row in records}, set(removed))
            self.assertEqual(sum(row["bytes"] for row in records), sum(len(value) for value in removed))
            for relative in retained:
                self.assertEqual((root / relative).read_text(), relative)
            self.assertEqual(payload.prune_development_files(root), [])

    def test_pruning_fails_before_mutation_on_linked_sdk_input(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "lib").mkdir()
            original = root / "lib/a.a"
            original.write_bytes(b"original")
            (root / "lib/z.a").symlink_to(original)
            with self.assertRaisesRegex(ValueError, "symbolic link"):
                payload.prune_development_files(root)
            self.assertEqual(original.read_bytes(), b"original")


@unittest.skipUnless(all(shutil.which(tool) for tool in ("cc", "strip", "objcopy")), "native binutils required")
class NativeStripTests(unittest.TestCase):
    def test_real_library_retains_loaded_bytes_and_callable_exports(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "fixture.c"
            source.write_text("static const char payload[] = \"Pleazyng\"; int answer(void) { return 42 + (payload[0] != 'P'); }\n")
            library = root / "libfixture.so"
            subprocess.run(["cc", "-g", "-shared", "-fPIC", "-Wl,--build-id", str(source), "-o", str(library)], check=True)
            allocated = payload.allocated_sections(library)
            debug = root / "symbols/libfixture.so.debug"
            record = payload.strip_elf(library, debug, strip=["strip"], objcopy=["objcopy"])
            self.assertTrue(record["changed"])
            self.assertTrue(record["allocatedSectionsUnchanged"])
            self.assertLess(record["bytes"], record["inputBytes"])
            self.assertEqual(payload.allocated_sections(library), allocated)
            self.assertEqual(payload.digest(debug), record["debugSha256"])
            probe = "import ctypes,sys; assert ctypes.CDLL(sys.argv[1]).answer() == 42"
            subprocess.run([sys.executable, "-c", probe, str(library)], check=True)
            again = payload.strip_elf(library, debug, strip=["strip"], objcopy=["objcopy"])
            self.assertFalse(again["changed"])
            self.assertEqual(again["sha256"], record["sha256"])

    def test_invalid_architecture_and_truncated_tables_do_not_modify_binary(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "main.c"
            source.write_text("int main(void) { return 0; }\n")
            binary = root / "probe"
            subprocess.run(["cc", "-g", str(source), "-o", str(binary)], check=True)
            before = payload.digest(binary)
            with self.assertRaisesRegex(ValueError, "target"):
                payload.strip_elf(binary, root / "symbols/probe.debug", strip=["strip"], objcopy=["objcopy"], machine=999)
            self.assertEqual(before, payload.digest(binary))
            binary.write_bytes(binary.read_bytes()[:80])
            with self.assertRaisesRegex(ValueError, "section table"):
                payload.allocated_sections(binary)


if __name__ == "__main__":
    unittest.main()
