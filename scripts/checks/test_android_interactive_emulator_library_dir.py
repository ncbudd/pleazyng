from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/android-tablet-interactive-qa.yml"


class AndroidInteractiveEmulatorLibraryDirTests(unittest.TestCase):
    def test_tablet_workflow_exports_the_emulator_library_directory(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")
        setup = workflow.split(
            "- name: Create an ARM64 Pixel Tablet emulator", maxsplit=1
        )[1].split("- name: Install and interact with the tablet builds", maxsplit=1)[0]

        self.assertIn(
            'export ANDROID_EMULATOR_LIBRARY_DIR="$ANDROID_HOME/emulator/lib64"', setup
        )
        self.assertIn('"$ANDROID_EMULATOR_LIBRARY_DIR" >> "$GITHUB_ENV"', setup)


if __name__ == "__main__":
    unittest.main()
