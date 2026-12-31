"""Keep iPhone and iPad interactive qualification on the complete app flow suite."""

from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/ios-interactive-qa.yml"


class IOSInteractiveWorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_iphone_and_ipad_run_the_complete_maestro_suite(self) -> None:
        self.assertIn("Run the complete iPhone Maestro flow suite", self.workflow)
        self.assertIn("Run the complete iPad Maestro flow suite", self.workflow)
        self.assertEqual(self.workflow.count(".maestro/flows\n"), 2)
        self.assertEqual(self.workflow.count("-e JELLYFIN_URL=http://127.0.0.1:8096"), 4)

    def test_iphone_and_ipad_run_codec_track_selection_flows(self) -> None:
        expected = (
            (
                "Run the iPhone codec and track-selection flow suite",
                "IOS_SIMULATOR_ID",
                "maestro-ios-media",
            ),
            (
                "Run the iPad codec and track-selection flow suite",
                "IPADOS_SIMULATOR_ID",
                "maestro-ipados-media",
            ),
        )
        for label, simulator_id, output_dir in expected:
            with self.subTest(label=label):
                start = self.workflow.index(f"- name: {label}")
                end = self.workflow.index("\n      - name:", start + 1)
                step = self.workflow[start:end]
                self.assertIn(f'maestro --device "${simulator_id}" test', step)
                self.assertIn("--config .maestro/media-config.yaml", step)
                self.assertIn(".maestro/media_flows", step)
                self.assertIn(f'--test-output-dir "$RUNNER_TEMP/{output_dir}"', step)
                self.assertIn("JELLYFIN_URL=http://127.0.0.1:8096", step)

    def test_codec_flows_finish_before_each_apple_simulator_is_released(self) -> None:
        iphone_codec = self.workflow.index(
            "Run the iPhone codec and track-selection flow suite"
        )
        release_iphone = self.workflow.index("Release iPhone simulator resources before iPad")
        ipad_codec = self.workflow.index(
            "Run the iPad codec and track-selection flow suite"
        )
        diagnostics = self.workflow.index("Capture iOS simulator diagnostics")
        self.assertLess(iphone_codec, release_iphone)
        self.assertLess(ipad_codec, diagnostics)
        self.assertIn("maestro-ios-media/", self.workflow)
        self.assertIn("maestro-ipados-media/", self.workflow)

    def test_ios_suite_uses_a_seeded_local_jellyfin_fixture(self) -> None:
        self.assertIn("brew install colima docker qemu", self.workflow)
        self.assertIn("colima start --vm-type=qemu", self.workflow)
        self.assertIn("colima-start.log", self.workflow)
        self.assertIn("colima-ha.stderr.log", self.workflow)
        self.assertIn("colima-serial.log", self.workflow)
        self.assertIn(".maestro/jellyfin-demo/Dockerfile", self.workflow)
        self.assertIn("pleazyng-ios-jellyfin", self.workflow)
        self.assertIn("Preserve and stop the iOS Jellyfin fixture", self.workflow)
        self.assertIn("ios-jellyfin.log", self.workflow)

    def test_iphone_simulator_is_released_before_the_ipad_suite(self) -> None:
        iphone = self.workflow.index("Run the complete iPhone Maestro flow suite")
        release = self.workflow.index("Release iPhone simulator resources before iPad", iphone)
        ipad = self.workflow.index("Create and install the iPad simulator app", release)
        self.assertLess(iphone, release)
        self.assertLess(release, ipad)
        self.assertIn('xcrun simctl shutdown "$IOS_SIMULATOR_ID"', self.workflow[release:ipad])
        self.assertIn("ios-iphone-complete.png", self.workflow)

    def test_completed_source_app_checkpoint_can_be_reused_with_its_producer(self) -> None:
        self.assertIn("inputs.source_app_run_id != ''", self.workflow)
        self.assertIn("iOS interactive qualification / iOS source app build", self.workflow)
        source_gate = self.workflow.split(
            "- name: Verify the completed release run", maxsplit=1
        )[1].split("- name: Verify the successful iOS app producer attempt", maxsplit=1)[0]
        self.assertIn("SOURCE_APP_RUN_ID: ${{ inputs.source_app_run_id }}", source_gate)
        self.assertIn("not source_app_run_id", source_gate)

    def test_manual_dispatch_uses_the_private_jit_admission_contract(self) -> None:
        workflow = yaml.load(self.workflow, Loader=yaml.BaseLoader)
        dispatch = workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["action"]["options"], ["interactive-qa"])
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(
            workflow["run-name"],
            "action:${{ inputs.action || 'interactive-qa' }}:pool:${{ inputs.runner_pool || 'private' }}",
        )

    def test_apple_jobs_use_the_main_private_jit_runner_group(self) -> None:
        self.assertEqual(self.workflow.count('"group":"ng-shared-main-jit"'), 2)
        self.assertNotIn('"group":"private-apple-builds"', self.workflow)


if __name__ == "__main__":
    unittest.main()
