"""Compile the actual ELF export rules with a static dependency and a JNI caller."""

from __future__ import annotations

import ctypes
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
CMAKE = shutil.which("cmake")
NATIVE = sys.platform.startswith("linux") and CMAKE and shutil.which("cc") and shutil.which("nm")


class ExportTests(unittest.TestCase):
    def test_public_patterns_follow_the_packaged_apis(self):
        profiles = {}
        for directory in ("android/app/src/main/cpp", "android/libass/src/main/cpp",
                          "native/games/steam", "native/games/romm", "native/games/romm/cores"):
            source = (ROOT / directory / "CMakeLists.txt").read_text()
            for target, symbols in re.findall(r"plezy_elf_exports\((\w+) ([^)]*)\)", source):
                profiles[target] = set(symbols.split())
        jni = {"Java_*", "JNI_*"}
        for name in ("dovi_bridge", "ffmpegJNI", "plezy_milkrust_host", "asskt",
                     "plezy_steam", "plezy_retro_worker"):
            self.assertEqual(profiles[name], jni)
        self.assertEqual(profiles["plezy_retro"], jni | {"plezy_retro_*"})
        self.assertEqual(profiles["plezy_litert_motion"], {"plezy_litert_motion_*"})
        self.assertEqual(profiles["gambatte_libretro"], {"retro_*"})

    @unittest.skipUnless(NATIVE, "requires Linux CMake, C compiler and nm")
    def test_linked_library_keeps_entry_points_and_internal_calls(self):
        with tempfile.TemporaryDirectory(prefix="elf exports ") as directory:
            root = Path(directory)
            (root / "CMakeLists.txt").write_text(f'''cmake_minimum_required(VERSION 3.22)
project(bridge C)
include("{ROOT}/native/elf_exports.cmake")
add_library(dep STATIC dep.c)
set_target_properties(dep PROPERTIES POSITION_INDEPENDENT_CODE ON)
add_library(bridge SHARED bridge.c)
target_link_libraries(bridge PRIVATE dep)
plezy_elf_exports(bridge Java_* JNI_* plezy_retro_*)
''')
            (root / "dep.c").write_text("int internal(void) { return 42; }\n")
            (root / "bridge.c").write_text("""
extern int internal(void);
int Java_fixture_invoke(void) { return internal(); }
int JNI_OnLoad(void) { return 1; }
int plezy_retro_test(void) { return 2; }
const char unused_table[32768] = "private-data-for-the-test";
""")
            public = {"Java_fixture_invoke", "JNI_OnLoad", "plezy_retro_test"}
            for config in ("Debug", "Release", "RelWithDebInfo", "MinSizeRel"):
                with self.subTest(config=config):
                    build = root / config
                    subprocess.run([CMAKE, "-S", root, "-B", build, "-DCMAKE_BUILD_TYPE=" + config],
                                   check=True, stdout=subprocess.PIPE)
                    subprocess.run([CMAKE, "--build", build, "--config", config], check=True, stdout=subprocess.PIPE)
                    library = build / "libbridge.so"
                    exports = subprocess.check_output(["nm", "-D", "--defined-only", library], text=True)
                    names = {line.split()[-1] for line in exports.splitlines()}
                    self.assertTrue(public <= names)
                    for symbol in ("internal", "unused_table"):
                        self.assertEqual(symbol in names, config == "Debug")
                    self.assertEqual(b"private-data-for-the-test" in library.read_bytes(), config == "Debug")
                    self.assertEqual(ctypes.CDLL(str(library)).Java_fixture_invoke(), 42)
