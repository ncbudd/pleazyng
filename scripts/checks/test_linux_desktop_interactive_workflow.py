from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github/workflows/linux-desktop-interactive-qa.yml"


class LinuxDesktopInteractiveWorkflowTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_source = WORKFLOW_PATH.read_text(encoding="utf-8")
        self.workflow = yaml.load(self.workflow_source, Loader=yaml.BaseLoader)
        self.steps = self.workflow["jobs"]["linux-ui"]["steps"]

    def test_private_dispatch_qualifies_both_native_architectures(self) -> None:
        self.assertEqual(self.workflow["permissions"], {"contents": "read"})
        dispatch = self.workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(
            [entry["arch"] for entry in self.workflow["jobs"]["linux-ui"]["strategy"]["matrix"]["include"]],
            ["x64", "arm64"],
        )

    def test_linux_jni_build_provisions_a_pinned_verified_jdk_first(self) -> None:
        setup = next(step for step in self.steps if step.get("name") == "Set up pinned Microsoft OpenJDK for Linux JNI")
        build = next(step for step in self.steps if step.get("name") == "Build same-source Linux desktop debug app")
        self.assertEqual(setup["uses"], "actions/setup-java@d1374f8ac74474200d16ef8ecee22c7ae7a51880")
        self.assertEqual(
            setup["with"],
            {
                "distribution": "microsoft",
                "java-version": "21",
                "verify-signature": "true",
                "force-download": "true",
            },
        )
        self.assertLess(self.steps.index(setup), self.steps.index(build))
        self.assertIn("flutter build linux --debug --no-pub", build["run"])


if __name__ == "__main__":
    unittest.main()
