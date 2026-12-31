from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class PrivatePlatformWorkflowGroupAccessTests(unittest.TestCase):
    def test_headless_platform_qa_workflows_use_the_main_jit_group(self) -> None:
        workflows = (
            ".github/workflows/android-automotive-interactive-qa.yml",
            ".github/workflows/android-tablet-interactive-qa.yml",
            ".github/workflows/ios-interactive-qa.yml",
            ".github/workflows/ios-podfile-lock-qualification.yml",
            ".github/workflows/macos-desktop-interactive-qa.yml",
            ".github/workflows/windows-desktop-interactive-qa.yml",
            ".github/workflows/windows-uia-provider-probe.yml",
        )

        for relative_path in workflows:
            workflow = (ROOT / relative_path).read_text(encoding="utf-8")
            with self.subTest(workflow=relative_path):
                self.assertIn('"group":"ng-shared-main-jit"', workflow)
                self.assertNotIn('"group":"private-apple-builds"', workflow)
                self.assertNotIn('"group":"packer-windows"', workflow)


if __name__ == "__main__":
    unittest.main()
