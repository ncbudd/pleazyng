import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

import legacy_macos_delivery as legacy


RECIPE = '''jobs:
  build-macos:
    steps:
      - name: Sign Application
        env:
          APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID }}
        run: |
          IDENTITY="${{ steps.macos-signing-identity.outputs.identity }}"
          APP_PATH="build/macos/Build/Products/Release/Pleazyng.app"
          python3 scripts/apple/prepare_macos_app_for_signing.py "$APP_PATH"
          python3 scripts/apple/finalize_macos_runtime_receipts.py "$APP_PATH"
          codesign --force --sign "$IDENTITY" "$APP_PATH"

      - name: Notarize Application
        run: do-not-execute-this
  another-job:
    run: do-not-execute-this-either
'''


class LegacyMacDeliveryTests(unittest.TestCase):
    product, repair, workflow = "a" * 40, "b" * 40, "c" * 40

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.base = Path(self.temporary.name)
        self.source, self.tools, self.workspace = (self.base / name for name in ("frozen", "workflow", "apfs"))
        for root in (self.source, self.tools, self.workspace):
            root.mkdir()
        (self.source / ".github/workflows").mkdir(parents=True)
        (self.source / ".github/workflows/build.yml").write_text(RECIPE)
        (self.source / "scripts/apple").mkdir(parents=True)
        (self.source / "scripts/apple/create_release_dmg.sh").write_text("original disk image recipe")
        (self.tools / ".github").mkdir()
        self.approval = self.tools / ".github/release-packaging-repairs.json"
        self.approval.write_text(json.dumps({"schema_version": 1, "repairs": [
            {"product_source_sha": self.product, "packaging_source_sha": self.repair}]}))
        self.app = self.workspace / "build/macos/Build/Products/Release/Pleazyng.app"
        (self.app / "Contents/Resources").mkdir(parents=True)
        self.receipt = self.app / "Contents/Resources/original-receipt.json"
        self.receipt.write_text('{"original_frozen_evidence":true}\n')

    def git_run(self, command, **kwargs):
        self.assertEqual(command[:2], ["git", "-C"])
        if command[3:] == ["rev-parse", "HEAD"]:
            return SimpleNamespace(stdout=self.repair if Path(command[2]) == self.source else self.workflow)
        self.assertEqual(command[3:6], ["ls-tree", "--name-only", self.repair])
        return SimpleNamespace(stdout="")

    def context(self, **overrides):
        options = dict(source=self.source, tools=self.tools, repair=self.repair,
                       product=self.product, workflow=self.workflow, run=self.git_run)
        return legacy.validate_context(**{**options, **overrides})

    def test_exact_approved_checkout_pair_allows_only_universal_legacy_delivery(self):
        proof = self.context()
        self.assertEqual(proof["architectures"], ["universal"])
        self.assertFalse(proof["current_size_policy_enforced"])
        self.assertEqual(proof["product_source_sha"], self.product)
        legacy.deliver("check", self.source, self.tools, self.workspace, proof)

    def test_explicit_original_product_repair_and_workflow_identities_are_required(self):
        for changes in ({"repair": ""}, {"repair": self.product}, {"product": "d" * 40},
                        {"workflow": "e" * 40}, {"repair": "f" * 40}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.context(**changes)
        catalog = json.loads(self.approval.read_text())
        catalog["repairs"].append(catalog["repairs"][0])
        self.approval.write_text(json.dumps(catalog))
        with self.assertRaisesRegex(ValueError, "not approved"):
            self.context()

    def test_deleting_a_modern_helper_or_profile_cannot_opt_out_of_required_receipts(self):
        for marker in legacy.MODERN_MARKERS:
            with self.subTest(marker=marker):
                def modern_tree(command, **kwargs):
                    if "ls-tree" in command:
                        return SimpleNamespace(stdout=marker)
                    return self.git_run(command, **kwargs)
                with self.assertRaisesRegex(ValueError, "required native receipts"):
                    self.context(run=modern_tree)
                path = self.source / marker
                path.write_text("modern profile")
                try:
                    with self.assertRaisesRegex(ValueError, "required native receipts"):
                        self.context()
                finally:
                    path.unlink()

    def test_exact_original_signing_recipe_keeps_its_frozen_receipt_helpers(self):
        recipe = legacy.frozen_signing_recipe(self.source)
        self.assertIn("${MACOS_SIGNING_IDENTITY:?", recipe)
        self.assertNotIn("${{", recipe)
        self.assertIn("scripts/apple/prepare_macos_app_for_signing.py", recipe)
        self.assertIn("scripts/apple/finalize_macos_runtime_receipts.py", recipe)
        self.assertNotIn("do-not-execute", recipe)
        before = self.receipt.read_bytes()
        with mock.patch.object(legacy.subprocess, "run") as run:
            legacy.deliver("sign", self.source, self.tools, self.workspace, self.context(), run=run)
        self.assertEqual(run.call_args.args[0], ["bash", "-e", "-o", "pipefail", "-c", recipe])
        self.assertEqual(run.call_args.kwargs["cwd"], self.workspace)
        self.assertEqual(self.receipt.read_bytes(), before)

    def test_unrecognized_workflow_expressions_or_nonliteral_signing_are_rejected(self):
        path = self.source / ".github/workflows/build.yml"
        for text in (RECIPE.replace("steps.macos-signing-identity.outputs.identity", "secrets.UNKNOWN"),
                     RECIPE.replace("run: |", "run: >"),
                     RECIPE.replace("Sign Application", "Different Step")):
            with self.subTest(text=text):
                path.write_text(text)
                with self.assertRaises(ValueError):
                    legacy.frozen_signing_recipe(self.source)

    def test_prepare_and_archive_preserve_the_original_app_and_receipts(self):
        proof = self.context()
        before = self.receipt.read_bytes()
        run = mock.Mock()
        legacy.deliver("prepare", self.source, self.tools, self.workspace, proof, run=run)
        run.assert_not_called()
        legacy.deliver("archive", self.source, self.tools, self.workspace, proof, run=run)
        self.assertEqual(run.call_args.args[0], ["ditto", "-c", "-k", "--keepParent",
                                               str(self.app), str(self.workspace / "notarization.zip")])
        self.assertEqual(self.receipt.read_bytes(), before)
        self.assertFalse((self.app.parent / "architectures").exists())

    def test_modern_runtime_receipt_and_partial_thin_layout_cannot_enter_legacy_mode(self):
        modern = self.app / "Contents/Resources/pleazyng-sherpa-runtime.json"
        modern.write_text("{}")
        with self.assertRaisesRegex(ValueError, "modern source-built runtime"):
            legacy.universal_app(self.workspace)
        modern.unlink()
        (self.app.parent / "architectures").mkdir()
        with self.assertRaisesRegex(ValueError, "architecture-specific"):
            legacy.universal_app(self.workspace)

    def test_package_retains_current_size_violations_as_observations_and_never_modifies_app(self):
        proof = self.context()
        before = self.receipt.read_bytes()
        measurement = SimpleNamespace(measure=mock.Mock(return_value={"violations": ["old duplicate assets"]}))
        disk_images = SimpleNamespace(measure_release=mock.Mock(return_value=(
            [{"archive_bytes": 19}], ["historical size exceeds current ceiling"])))

        def create(command, **kwargs):
            self.assertEqual(command, ["bash", str(self.source / "scripts/apple/create_release_dmg.sh")])
            self.assertEqual(kwargs["cwd"], self.workspace)
            (self.workspace / "pleazyng-macos.dmg").write_bytes(b"original disk image")

        with mock.patch.dict(sys.modules, report_package_size=measurement, release_sizes=disk_images):
            legacy.deliver("package", self.source, self.tools, self.workspace, proof, run=create)
        report = json.loads((self.workspace / "build/symbols/macos/legacy-macos-delivery.json").read_text())
        self.assertEqual(report["violations"], ["old duplicate assets", "historical size exceeds current ceiling"])
        self.assertFalse(report["current_size_policy_enforced"])
        self.assertEqual(self.receipt.read_bytes(), before)
        self.assertEqual(json.loads((self.workspace / "macos-distribution.json").read_text())["architectures"], ["universal"])
        self.assertEqual((self.workspace / "macos-dmg-size.txt").read_text(), "19\n")


if __name__ == "__main__":
    unittest.main()
