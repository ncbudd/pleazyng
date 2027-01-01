from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class PrivatePlatformWorkflowGroupAccessTests(unittest.TestCase):
    def test_android_and_ios_qa_workflows_use_the_main_jit_group(self) -> None:
        workflows = (
            ".github/workflows/android-automotive-interactive-qa.yml",
            ".github/workflows/android-tablet-interactive-qa.yml",
            ".github/workflows/ios-interactive-qa.yml",
            ".github/workflows/ios-podfile-lock-qualification.yml",
        )

        for relative_path in workflows:
            workflow = (ROOT / relative_path).read_text(encoding="utf-8")
            with self.subTest(workflow=relative_path):
                self.assertIn('"group":"ng-shared-main-jit"', workflow)
                self.assertNotIn('"group":"private-apple-builds"', workflow)
                self.assertNotIn('"group":"packer-windows"', workflow)

    def test_macos_qa_uses_the_private_apple_group(self) -> None:
        workflow = (ROOT / ".github/workflows/macos-desktop-interactive-qa.yml").read_text(encoding="utf-8")
        self.assertIn('"group":"private-apple-builds"', workflow)
        self.assertNotIn('"group":"ng-shared-main-jit"', workflow)
        self.assertNotIn('"group":"packer-windows"', workflow)

    def test_windows_qa_uses_the_packer_windows_group(self) -> None:
        workflows = (
            ".github/workflows/windows-desktop-interactive-qa.yml",
            ".github/workflows/windows-uia-provider-probe.yml",
        )
        for relative_path in workflows:
            workflow = (ROOT / relative_path).read_text(encoding="utf-8")
            with self.subTest(workflow=relative_path):
                self.assertIn('"group":"packer-windows"', workflow)
                self.assertNotIn('"group":"ng-shared-main-jit"', workflow)
                self.assertNotIn('"group":"private-apple-builds"', workflow)


if __name__ == "__main__":
    unittest.main()
