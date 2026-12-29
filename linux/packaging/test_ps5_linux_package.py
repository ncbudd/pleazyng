import os
from pathlib import Path
import runpy
import subprocess
import tarfile
from tempfile import TemporaryDirectory
import unittest


packager = runpy.run_path(str(Path(__file__).with_name("package-ps5-linux.py")))


class LinuxConsoleArchive(unittest.TestCase):
    def test_display_diagnostics_are_explicit(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            launcher = root / "pleazyng-ps5.sh"
            launcher.write_bytes(Path(__file__).with_name(launcher.name).read_bytes())
            for name in ("pleazyng", "pleazyng.sh"):
                stub = root / name
                stub.write_text('#!/bin/sh\necho "$PLEAZYNG_PS5_LINUX $*"\n')
                stub.chmod(0o755)
            for option in ("--check-dolby-vision", "--test-dolby-vision"):
                command = ["bash", str(launcher), option]
                ok = subprocess.run(command, text=True, capture_output=True, check=True)
                self.assertEqual(ok.stdout.strip(), "1 " + option)
                bad = subprocess.run([*command, "movie.mp4"], capture_output=True)
                self.assertEqual(bad.returncode, 2)
                self.assertFalse(bad.stdout)

    def test_shared_libraries(self):
        with TemporaryDirectory() as directory:
            output = Path(directory) / "test.tar.xz"
            root = Path(directory) / "app"
            root.mkdir()
            for name in ("pleazyng", "pleazyng.sh", "pleazyng-ps5.sh", "lib/libapp.so",
                         "lib/libflutter_linux_gtk.so", "lib/libonnxruntime.so",
                         "lib/libopenvino_intel_cpu_plugin.so", "tools/dv/bin/ffmpeg", *packager["OMIT"]):
                file = root / name
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(name)
                file.chmod(0o755)
            # Exercise the real ELF and symlink checks before testing the
            # archive. Nothing loads or executes this small fixture.
            engine = root / "lib/libmpv.so.2.6.0"
            soname = engine.with_name("libmpv.so.2")
            with self.assertRaisesRegex(ValueError, "bundled"):
                packager["package"](root, output)
            self.assertFalse(output.exists())
            subprocess.run([
                "cc", "-x", "c", "-", "-shared", "-fPIC", "-o", str(engine),
                "-Wl,-soname,libmpv.so.2", "-Wl,--no-as-needed", "-l:libwayland-client.so.0",
            ], input='const char *identity[] = {"pleazyng-standard-dv-engine", "pleazyng-standard-dv-frame-v2"};',
                text=True, check=True)
            soname.symlink_to(engine.name)
            codec = root / "lib/libcodec.so"
            codec.write_text("shared runtime")
            copy = root / "tools/dv/libcodec.so"
            os.link(codec, copy)
            (root / "lib/libalias.so").symlink_to(codec.name)
            packager["package"](root, output)
            with tarfile.open(output) as tar:
                self.assertTrue(tar.getmember("./tools/dv/libcodec.so").islnk())
                self.assertEqual(tar.getmember("./lib/libmpv.so.2").linkname, engine.name)
                names = {m.name.removeprefix("./") for m in tar}
                self.assertFalse(names & packager["OMIT"])
                self.assertIn("lib/libopenvino_intel_cpu_plugin.so", names)
            copy.unlink()
            copy.write_text("different")
            with self.assertRaisesRegex(ValueError, "Unexpected hard link"):
                packager["verify"](root, output)


if __name__ == "__main__":
    unittest.main()
