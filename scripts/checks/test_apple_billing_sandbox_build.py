#!/usr/bin/env python3
"""Guard the private, no-upload Apple billing sandbox build inputs."""

import importlib.util
import os
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "apple_billing_sandbox_build", ROOT / "scripts/stores/build_apple_billing_sandbox_simulator.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


class BillingSandboxInputTests(unittest.TestCase):
    def test_nfs_backed_build_accepts_less_than_twelve_gib_local_apfs(self):
        gib = 1024 ** 3
        build.validate_disk_capacity(8 * gib, 40 * gib)

    def test_nfs_backed_build_keeps_local_toolchain_floor(self):
        with self.assertRaisesRegex(build.BuildError, "4 GiB local APFS"):
            build.validate_disk_capacity(4 * 1024 ** 3 - 1, 40 * 1024 ** 3)

    def test_nfs_backed_build_requires_its_full_workspace_reserve(self):
        with self.assertRaisesRegex(build.BuildError, "40 GiB free"):
            build.validate_disk_capacity(16 * 1024 ** 3, 40 * 1024 ** 3 - 1)

    def write_defines(self, root: Path, content: str, mode: int = 0o600) -> Path:
        path = root / "billing-defines.json"
        path.write_text(content, encoding="utf-8")
        path.chmod(mode)
        return path

    def test_accepts_only_the_expected_private_sandbox_defines(self):
        with tempfile.TemporaryDirectory() as scratch:
            path = self.write_defines(
                Path(scratch),
                '{"BILLING_SANDBOX":true,"BILLING_TEST_PASS":"' + "a" * 64 + '"}',
            )
            values = build.read_billing_defines(path, owner_uid=os.geteuid())
            self.assertIs(values["BILLING_SANDBOX"], True)
            self.assertEqual(len(values["BILLING_TEST_PASS"]), 64)

    def test_rejects_group_or_world_readable_defines(self):
        with tempfile.TemporaryDirectory() as scratch:
            path = self.write_defines(
                Path(scratch),
                '{"BILLING_SANDBOX":true,"BILLING_TEST_PASS":"' + "a" * 64 + '"}',
                0o640,
            )
            with self.assertRaisesRegex(build.BuildError, "mode-0600"):
                build.read_billing_defines(path)

    def test_rejects_extra_fields_and_malformed_passes(self):
        cases = [
            '{"BILLING_SANDBOX":true,"BILLING_TEST_PASS":"' + "a" * 64 + '","EXTRA":1}',
            '{"BILLING_SANDBOX":false,"BILLING_TEST_PASS":"' + "a" * 64 + '"}',
            '{"BILLING_SANDBOX":true,"BILLING_TEST_PASS":"short"}',
        ]
        for content in cases:
            with self.subTest(content=content[:35]):
                with tempfile.TemporaryDirectory() as scratch:
                    path = self.write_defines(Path(scratch), content)
                    with self.assertRaisesRegex(build.BuildError, "required billing format"):
                        build.read_billing_defines(path)


if __name__ == "__main__":
    unittest.main()
