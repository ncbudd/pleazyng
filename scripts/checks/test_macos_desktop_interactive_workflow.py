from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github/workflows/macos-desktop-interactive-qa.yml"


class MacosDesktopInteractiveWorkflowTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow = yaml.load(WORKFLOW_PATH.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)
        self.steps = self.workflow["jobs"]["macos-ui"]["steps"]

    def test_manual_dispatch_uses_the_private_jit_admission_contract(self) -> None:
        self.assertEqual(self.workflow["permissions"], {"contents": "read"})
        dispatch = self.workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["action"]["options"], ["interactive-qa"])
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(dispatch["mode"]["options"], ["headless-build", "interactive-qa"])
        self.assertEqual(dispatch["mode"]["default"], "interactive-qa")
        self.assertEqual(
            self.workflow["run-name"],
            "action:${{ inputs.action }}:mode:${{ inputs.mode }}:pool:${{ inputs.runner_pool }}",
        )
        self.assertNotIn("push", self.workflow["on"])

    def test_build_uses_the_private_apple_jit_toolchain_and_proves_universal_slices(self) -> None:
        runner = self.workflow["jobs"]["macos-ui"]["runs-on"]
        self.assertIn('"group":"private-apple-builds"', runner)
        self.assertIn("self-hosted", runner)
        self.assertIn("macOS", runner)
        setup = next(
            step for step in self.steps
            if step.get("name") == "Set up pinned Flutter and Xcode on the private Apple JIT runner"
        )
        self.assertEqual(setup["with"]["hosted-xcode-version"], "26.5")
        build = next(step for step in self.steps if step.get("name") == "Build the same-source universal macOS desktop app")
        self.assertIn("flutter build macos --debug --no-pub", build["run"])
        self.assertNotIn("--no-codesign", build["run"])
        self.assertEqual(build["env"]["FLUTTER_XCODE_CODE_SIGNING_ALLOWED"], "NO")
        self.assertEqual(build["env"]["FLUTTER_XCODE_CODE_SIGNING_REQUIRED"], "NO")
        self.assertEqual(build["env"]["PLEAZYNG_MACOS_MILKRUST_RUNNER_ENVIRONMENT"], "self-hosted")
        self.assertIn('for architecture in arm64 x86_64', build["run"])

    def test_checkout_fetches_bounded_tag_history_for_git_describe(self) -> None:
        checkout = self.steps[0]
        self.assertEqual(checkout["with"]["fetch-depth"], "1024")
        self.assertEqual(checkout["with"]["fetch-tags"], "true")
        version_probe = next(
            step for step in self.steps
            if step.get("name") == "Verify the build version tag is reachable"
        )
        self.assertIn("git describe --tags --match 'v[0-9]*'", version_probe["run"])

    def test_interaction_launches_the_real_app_and_retains_evidence(self) -> None:
        interaction = next(step for step in self.steps if step.get("name") == "Launch and click through macOS first-run and local library UI")
        self.assertEqual(interaction["if"], "${{ inputs.mode == 'interactive-qa' }}")
        self.assertIn("capture_apple_store_screenshots.py capture-macos", interaction["run"])
        self.assertIn("build/macos/Build/Products/Debug/Pleazyng.app", interaction["run"])
        artifact = self.steps[-1]
        self.assertEqual(artifact["uses"], "actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9")
        self.assertEqual(artifact["if"], "always()")
        self.assertIn("macos-${{ inputs.mode }}-universal-${{ github.run_id }}", artifact["with"]["name"])


if __name__ == "__main__":
    unittest.main()
