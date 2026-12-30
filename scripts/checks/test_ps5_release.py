from pathlib import Path
import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import yaml

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
sys.path.insert(0, str(ROOT / "ps5"))
import create_release_checksums as checksums
import release_coverage
import release as native
from release_sizes import policy_for, POLICY_PATH


class PS5Release(unittest.TestCase):
    def test_ps5_tools_ignore_scripts_localization_namespace(self):
        probe = r"""
import sys
from pathlib import Path
root = Path.cwd()
stdlib_and_packages = [entry for entry in sys.path if entry]
sys.path[:] = [str(root / "scripts"), *stdlib_and_packages]
import localization
assert not hasattr(localization, "generate")
sys.path.insert(1, str(root / "ps5"))
import prepare
import release
import streaming
import check_title
import integrate
assert release.TITLE == "PPSA98637"
assert callable(release.compact_catalog)
assert prepare.LOCK["title"] == "PPSA98637"
"""
        subprocess.run([sys.executable, "-c", probe], cwd=ROOT, check=True)

    def test_ps5_linux_requires_bundled_wayland_dv_engine(self):
        check = runpy.run_path(str(ROOT / "linux/packaging/package-ps5-linux.py"))["check_dv_engine"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            lib = root / "lib"
            lib.mkdir()
            soname = lib / "libmpv.so.2"
            engine = lib / "libmpv.so.2.6.0"
            header = b"\x7fELF\x02\x01" + bytes(10) + b"\x03\x00\x3e\x00"
            engine.write_bytes(header + b"pleazyng-standard-dv-engine\0")
            with self.assertRaisesRegex(ValueError, "bundled"):
                check(root)
            soname.symlink_to(engine)
            with self.assertRaisesRegex(ValueError, "directory"):
                check(root)
            soname.unlink()
            soname.symlink_to(engine.name)
            with self.assertRaisesRegex(ValueError, "frame-v2"):
                check(root)
            engine.write_bytes(engine.read_bytes() + b"pleazyng-standard-dv-frame-v2\0")
            dynamic = "(SONAME) Library soname: [libmpv.so.2]\n"
            with patch("subprocess.check_output", return_value=dynamic) as elf:
                with self.assertRaisesRegex(ValueError, "Wayland"):
                    check(root)
                elf.return_value += "(NEEDED) Shared library: [libwayland-client.so.0]\n"
                check(root)
            engine.write_bytes(b"not an ELF")
            with self.assertRaisesRegex(ValueError, "x86-64"):
                check(root)

    def test_required_ps5_assets_match_checksum_and_size_rules(self):
        files = {native.IMAGE, native.FOLDER, native.SOURCE, native.PROVENANCE, "pleazyng-ps5-linux-x64.tar.xz"}
        self.assertEqual(set(release_coverage.REQUIRED["PS5"]), files)
        policy = json.loads(POLICY_PATH.read_text())
        for file in files:
            self.assertTrue(checksums.is_release_asset(Path(file)), file)
            rule = policy_for(file, policy)
            if file == native.SOURCE:
                self.assertEqual(rule["kind"], "source")
            if file in (native.IMAGE, native.FOLDER):
                self.assertEqual(rule["kind"], "runtime")
                self.assertEqual(rule["maximum_archive_bytes"], 512 * 1024**2)

    def test_release_waits_for_native_build_and_validates_matching_revision(self):
        jobs = yaml.safe_load((ROOT / ".github/workflows/build.yml").read_text())["jobs"]
        job = jobs["build-ps5"]
        self.assertEqual(job["permissions"], {"contents": "read"})
        self.assertEqual(job["uses"], "./.github/workflows/build-ps5.yml")
        self.assertIn("build-ps5", jobs["create-release"]["needs"])
        self.assertIn("needs.build-ps5.result == 'success'", jobs["create-release"]["if"])
        steps = {s.get("name"): s for s in jobs["create-release"]["steps"]}
        verify = steps["Verify native PS5 packages"]
        self.assertEqual(verify["env"]["PRODUCT_SHA"], job["with"]["source"])
        self.assertEqual(verify["env"]["PS5_VERSION"], job["with"]["version"])
        self.assertIn("append_only != 'true'", verify["if"])
        self.assertIn("artifacts/ps5/*", steps["Collect release files"]["run"])

    def test_owner_qa_dispatch_builds_ps5_without_publishing(self):
        workflow = yaml.safe_load((ROOT / ".github/workflows/build-ps5.yml").read_text())
        condition = workflow["jobs"]["package"]["if"]
        self.assertIn("github.event_name == 'workflow_dispatch'", condition)
        self.assertIn("github.actor == 'snapetech'", condition)
        self.assertIn("startsWith(github.ref, 'refs/heads/qa/')", condition)
        self.assertIn("Build native PS5 and PS5 Pro app, image and corresponding source",
                      [step.get("name") for step in workflow["jobs"]["package"]["steps"]])
        self.assertFalse(any(step.get("uses", "").startswith("softprops/action-gh-release")
                             for step in workflow["jobs"]["package"]["steps"]))

    def test_linux_variant_retained_in_portable_job_and_release(self):
        jobs = yaml.safe_load((ROOT / ".github/workflows/build.yml").read_text())["jobs"]
        format_steps = jobs["linux-format"]["steps"]
        run = "\n".join(s.get("run", "") for s in format_steps)
        self.assertIn('package-ps5-linux.py "$BUNDLE_DIR"', run)
        name = "pleazyng-ps5-linux-x64.tar.xz"
        for job in ("linux-format", "build-linux"):
            paths = [s.get("with", {}).get("path", "") for s in jobs[job]["steps"]]
            self.assertTrue(any(name in value for value in paths))
        build_steps = {s.get("name"): s for s in jobs["build-linux"]["steps"]}
        generic_subjects = next(
            s["with"]["subject-path"]
            for s in jobs["build-linux"]["steps"]
            if "subject-path" in s.get("with", {}) and s.get("name") != "Attest x64 PS5 Linux archive"
        )
        self.assertNotIn(name, generic_subjects)
        ps5_attestation = build_steps["Attest x64 PS5 Linux archive"]
        self.assertEqual(ps5_attestation["if"], "matrix.arch == 'x64'")
        self.assertIn("actions/attest-build-provenance@", ps5_attestation["uses"])
        self.assertEqual(ps5_attestation["with"]["subject-path"], name)
        portable = next(s for s in format_steps
                        if s.get("with", {}).get("name") == "linux-format-${{ matrix.arch }}-portable")
        self.assertIn(name, portable["with"]["path"])

        linux_steps = jobs["build-linux"]["steps"]
        collect = next(s for s in linux_steps if s.get("name") == "Collect verified Linux formats")
        self.assertEqual(collect["with"]["pattern"], "linux-format-${{ matrix.arch }}-*")
        verify = next(s for s in linux_steps if s.get("name") == "Verify required package outputs")
        self.assertIn(name, verify["run"])
        attest = next(s for s in linux_steps if s.get("name") == "Attest x64 PS5 Linux archive")
        self.assertEqual(attest["with"]["subject-path"], name)
        upload = next(s for s in linux_steps if s.get("name") == "Upload Linux x64 artifacts")
        self.assertIn(name, upload["with"]["path"])

        release_steps = jobs["create-release"]["steps"]
        download = next(s for s in release_steps if s.get("name") == "Download Linux x64 artifacts")
        self.assertEqual(download["with"]["name"], "linux-x64")
        self.assertEqual(download["with"]["path"], "artifacts/linux-x64")
        collect_release = next(s for s in release_steps if s.get("name") == "Collect release files")
        self.assertIn("artifacts/linux-x64/*", collect_release["run"])

    def test_linux_launch_is_session_only_and_preserves_arguments(self):
        with tempfile.TemporaryDirectory(prefix="ps5 tv ") as tmp:
            folder = Path(tmp)
            run = folder / "pleazyng-ps5.sh"
            run.write_bytes((ROOT / "linux/packaging/pleazyng-ps5.sh").read_bytes())
            command = ["bash", str(run), "my film.mkv", "--extra=two words"]
            self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)
            for name in ("pleazyng", "pleazyng.sh"):
                app = folder / name
                app.write_text('#!/bin/sh\nprintf "%s\\n" "$PLEAZYNG_PS5_LINUX" "$@"\n')
                app.chmod(0o755)
            old = os.environ.get("PLEAZYNG_PS5_LINUX")
            result = subprocess.run(command, text=True, check=True, capture_output=True)
            self.assertEqual(result.stdout.splitlines(), ["1", *command[2:]])
            self.assertEqual(os.environ.get("PLEAZYNG_PS5_LINUX"), old)
