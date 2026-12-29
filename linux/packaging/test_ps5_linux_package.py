import os
from pathlib import Path
import pty
import runpy
import subprocess
import tarfile
from tempfile import TemporaryDirectory
import unittest


packager = runpy.run_path(str(Path(__file__).with_name("package-ps5-linux.py")))


class LinuxConsoleArchive(unittest.TestCase):
    @unittest.skipIf(os.geteuid() == 0, "The text session deliberately refuses root")
    def test_disposable_console_session(self):
        with TemporaryDirectory(prefix="ps5 kit ' ") as directory:
            root = Path(directory)
            launcher = Path(__file__).with_name("pleazyng-ps5.sh").resolve()
            (root / launcher.name).write_bytes(launcher.read_bytes())
            env = dict(os.environ, PATH=directory + ":" + os.environ["PATH"], XDG_RUNTIME_DIR=directory,
                       DISPLAY="", WAYLAND_DISPLAY="", WAYLAND_SOCKET="", XDG_SESSION_TYPE="tty")
            master, slave = pty.openpty()
            self.addCleanup(os.close, master)
            self.addCleanup(os.close, slave)

            def executable(name, script):
                binary = root / name
                binary.write_text("#!/bin/bash\nset -eu\n" + script)
                binary.chmod(0o755)

            executable("labwc", """
[[ $1 == -C && $2 == "$PWD" && $3 == -S && $4 == 'bash ./session' ]]
[[ $LABWC_UPDATE_ACTIVATION_ENV == 0 ]]
if [[ ${LOSE_SESSION:-} == yes ]]; then exit 0; fi
export WAYLAND_DISPLAY=wayland-test
exec bash ./session <&-
""")
            checker = """
[[ $WAYLAND_DISPLAY == wayland-test && $PLEAZYNG_PS5_LINUX == 1 && $GDK_BACKEND == wayland ]]
echo "called $*"
if [[ ${1:-} == --check-dolby-vision || ${1:-} == --check-hdr-fallback ]]; then exit "${PROBE_RESULT:-0}"; fi
exit "${RESULT:-0}"
"""
            executable("pleazyng-ps5-check", checker)

            def session(expected, *args, **settings):
                result = subprocess.run(["bash", str(root / launcher.name), *args], text=True, stdin=slave,
                                        capture_output=True, env={**env, **settings}, timeout=6)
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertFalse(list(root.glob("pleazyng-hdmi.*")))
                return result.stdout.splitlines()

            option = "--console-dolby-vision"
            self.assertEqual(session(2, option, DISPLAY=":1"), [])
            self.assertEqual(session(2, option, WAYLAND_DISPLAY="wayland-0"), [])
            self.assertEqual(session(2, option, "film.mp4"), [])
            self.assertEqual(session(2, "--console-player"), [])
            self.assertEqual(session(3, option, LOSE_SESSION="yes"), [])
            check = ["called --check-dolby-vision"]
            both = check + ["called --test-dolby-vision"]
            self.assertEqual(session(2, option, PROBE_RESULT="2"), check)
            self.assertEqual(session(3, option, RESULT="3"), both)
            self.assertEqual(session(0, option), both)
            pq = ["called --check-hdr-fallback", "called --test-hdr-fallback"]
            self.assertEqual(session(0, "--console-hdr-fallback"), pq)
            self.assertEqual(session(2, "--console-hdr-fallback", PROBE_RESULT="2"), pq[:1])
            self.assertEqual(session(3, "--console-hdr-fallback", RESULT="3"), pq)
            executable("pleazyng.sh", checker)
            executable("pleazyng", "exit 99")
            self.assertEqual(session(0, "--console-player"), ["called "])
            self.assertEqual(session(0, option), both)

    def test_display_diagnostics_are_explicit(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            launcher = root / "pleazyng-ps5.sh"
            launcher.write_bytes(Path(__file__).with_name(launcher.name).read_bytes())
            for name in ("pleazyng", "pleazyng.sh"):
                stub = root / name
                stub.write_text('#!/bin/sh\necho "$PLEAZYNG_PS5_LINUX $*"\n')
                stub.chmod(0o755)
            for option in ("--check-dolby-vision", "--test-dolby-vision", "--check-hdr-fallback", "--test-hdr-fallback"):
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
