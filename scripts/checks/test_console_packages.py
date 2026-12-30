"""Verify the release graph and console artifact boundaries without console SDKs."""
from zipfile import BadZipFile
from pathlib import Path
import sys
import tempfile
import unittest

import yaml

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "consoles"))
import verify


class ConsolePackages(unittest.TestCase):
    def test_release(self):
        jobs = yaml.safe_load((root / ".github/workflows/build.yml").read_text())["jobs"]
        release = jobs["create-release"]
        steps = release["steps"]
        collect = next(s["run"] for s in steps if s.get("name") == "Collect release files")
        for platform in verify.FILES:
            job = f"build-{platform}"
            self.assertIn(job, release["needs"])
            self.assertIn(f"needs.{job}.result == 'success'", release["if"])
            self.assertEqual(jobs[job]["with"], jobs["build-ps5"]["with"])
            definition = yaml.safe_load((root / jobs[job]["uses"]).read_text())
            self.assertEqual(definition["permissions"], {"contents": "read"})
            upload = next(s for s in definition["jobs"]["package"]["steps"] if "upload-artifact@" in s.get("uses", ""))
            download = next(s for s in steps if s.get("with", {}).get("name") == f"{platform}-native")
            self.assertEqual(upload["with"]["name"], download["with"]["name"])
            self.assertEqual(download["with"]["path"], f"artifacts/{platform}")
            verifier = next(s for s in steps if f"verify.py {platform} artifacts/{platform}" in s.get("run", ""))
            self.assertEqual(verifier["env"]["PRODUCT_SHA"], jobs[job]["with"]["source"])
            attestation = next(s for s in steps if s.get("with", {}).get("subject-path") == f"artifacts/{platform}/*")
            self.assertLess(steps.index(download), steps.index(verifier))
            self.assertLess(steps.index(verifier), steps.index(attestation))
            self.assertIn(f"artifacts/{platform}/*", collect)
            for step in [download, verifier, attestation]:
                self.assertIn("append_only != 'true'", step["if"])

    def test_reject_relabelled_downloads(self):
        for platform in verify.FILES:
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as tmp:
                folder = Path(tmp)
                for name in verify.FILES[platform]:
                    (folder/name).write_bytes(b"desktop binary")
                with self.assertRaises((ValueError, BadZipFile)):
                    verify.verify(platform, folder, "3.0.64", "a"*40, True)
                self.assertFalse(any(folder.glob("*-provenance.json")))


if __name__ == "__main__":
    unittest.main()
