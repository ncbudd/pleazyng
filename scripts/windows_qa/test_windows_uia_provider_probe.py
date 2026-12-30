from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/windows-uia-provider-probe.yml"
SCRIPT = ROOT / "scripts/windows_qa/windows_uia_provider_probe.ps1"


class WindowsUiaProviderProbeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.workflow = yaml.load(WORKFLOW.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)
        cls.script = SCRIPT.read_text(encoding="utf-8")

    def test_probe_is_pinned_to_stock_hosted_x64_with_read_only_permissions(self):
        self.assertEqual(self.workflow["permissions"], {"contents": "read"})
        self.assertEqual(self.workflow["jobs"]["probe"]["runs-on"], "windows-2025")
        self.assertIn("subosito/flutter-action@65e5822761c45b7f5db6a348c78e39e77e3ff2dc", self.workflow["jobs"]["probe"]["steps"][2]["uses"])
        self.assertNotIn("install-patched-engine", self.workflow["jobs"]["probe"]["steps"][2]["run"] if "run" in self.workflow["jobs"]["probe"]["steps"][2] else "")

    def test_probe_exposes_one_semantic_button_then_asserts_its_action(self):
        build = next(step for step in self.workflow["jobs"]["probe"]["steps"] if step.get("name") == "Create and build a minimal Flutter semantics probe")
        self.assertIn("TextButton(", build["run"])
        self.assertIn("ensureInitialized().ensureSemantics()", build["run"])
        self.assertIn("Probe button", build["run"])
        self.assertIn("Probe clicked", build["run"])
        self.assertIn("InvokePattern", self.script)
        self.assertIn("Wait-NamedControl 'Probe clicked'", self.script)

    def test_probe_always_uploads_native_ui_evidence(self):
        upload = next(step for step in self.workflow["jobs"]["probe"]["steps"] if step.get("name") == "Preserve native UI Automation probe evidence")
        self.assertEqual(upload.get("if"), "always()")
        self.assertIn("probe-receipt.json", self.script)
        self.assertIn("failure-uia.json", self.script)


if __name__ == "__main__":
    unittest.main()
