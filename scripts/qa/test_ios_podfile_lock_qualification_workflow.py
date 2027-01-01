from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class IOSPodfileLockQualificationWorkflowTests(unittest.TestCase):
    def test_exact_source_and_private_pinned_pod_resolution_are_preserved(self) -> None:
        workflow = (ROOT / ".github/workflows/ios-podfile-lock-qualification.yml").read_text()
        dispatcher = (ROOT / ".github/workflows/foldable-android.yml").read_text()

        self.assertIn("workflow_dispatch:", workflow)
        self.assertIn("workflow_call:", workflow)
        self.assertIn("run-name: action:${{ inputs.action }}:pool:${{ inputs.runner_pool }}", workflow)
        self.assertIn("ref: ${{ inputs.source_sha || github.sha }}", workflow)
        self.assertIn("SOURCE_SHA: ${{ inputs.source_sha || github.sha }}", workflow)
        self.assertIn("workflow_dispatch:\n    inputs:\n      action:", workflow)
        self.assertIn("      runner_pool:\n        type: string\n        required: false\n        default: private", workflow)
        self.assertIn("      action:\n        type: string\n        required: false\n        default: ios-pods", workflow)
        self.assertIn("        default: ios-pods", workflow)
        self.assertIn("      runner_pool:", workflow)
        self.assertIn("        default: private", workflow)
        self.assertIn("source_sha: ${{ github.sha }}", dispatcher)
        self.assertIn('[[ "$(git rev-parse HEAD)" == "$SOURCE_SHA" ]]', workflow)
        self.assertIn('"group":"ng-shared-main-jit"', workflow)
        self.assertIn('"labels":["self-hosted","macOS","ARM64","private-apple"', workflow)
        self.assertNotIn("runs-on: macos-26", workflow)
        self.assertIn("scripts/flutter/load_sdk_pin.py --github-env", workflow)
        self.assertIn("gem install cocoapods --version 1.17.0", workflow)
        self.assertIn("flutter pub get --enforce-lockfile --no-example", workflow)
        self.assertIn("(cd ios && pod install)", workflow)
        self.assertIn("camera_avfoundation", workflow)
        self.assertIn('git diff --name-only | tee "$RUNNER_TEMP/ios-podfile-lock-changed-paths.txt"', workflow)
        self.assertNotIn("grep -Fxq 'ios/Podfile.lock'", workflow)
        self.assertIn('"lock_changed": "ios/Podfile.lock" in changed_paths', workflow)
        self.assertIn('"changed_paths": changed_paths', workflow)
        self.assertIn("ios-podfile-lock-changed-paths.txt", workflow)
        self.assertNotIn('test "$(git diff --name-only)" =', workflow)
        self.assertIn("ios-podfile-lock-candidate-${{ github.run_id }}", workflow)
        self.assertNotIn("pod install --deployment", workflow)
        self.assertIn("- ios-podfile-lock", dispatcher)
        self.assertIn("inputs.target == 'ios-podfile-lock'", dispatcher)
        self.assertIn("uses: ./.github/workflows/ios-podfile-lock-qualification.yml", dispatcher)


if __name__ == "__main__":
    unittest.main()
