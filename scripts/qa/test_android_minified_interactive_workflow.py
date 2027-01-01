from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]


class AndroidMinifiedInteractiveWorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.foldable = yaml.load(
            (ROOT / ".github/workflows/foldable-android.yml").read_text(encoding="utf-8"),
            Loader=yaml.BaseLoader,
        )
        cls.headless = yaml.load(
            (ROOT / ".github/workflows/headless-interactive-qa.yml").read_text(encoding="utf-8"),
            Loader=yaml.BaseLoader,
        )
        cls.universal = yaml.load(
            (ROOT / ".github/workflows/android-universal-tablet-interactive-qa.yml").read_text(encoding="utf-8"),
            Loader=yaml.BaseLoader,
        )

    def test_minified_qualification_is_opt_in_for_reusable_and_manual_runs(self):
        for trigger in ("workflow_call", "workflow_dispatch"):
            input_value = self.foldable["on"][trigger]["inputs"]["minified_qa"]
            self.assertEqual(input_value["type"], "boolean")
            self.assertEqual(input_value["default"], "false")

    def test_headless_android_phone_runs_minified_instrumentation(self):
        android = self.headless["jobs"]["android"]
        dispatch = self.headless["on"]["workflow_dispatch"]["inputs"]
        targets = dispatch["target"]["options"]
        self.assertIn("phone", targets)
        self.assertEqual(android["with"]["minified_qa"], "${{ matrix.target == 'phone' }}")

    def test_headless_manual_dispatch_uses_the_private_jit_admission_contract(self):
        dispatch = self.headless["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["action"]["options"], ["interactive-qa"])
        self.assertEqual(dispatch["action"]["default"], "interactive-qa")
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(dispatch["runner_pool"]["default"], "private")
        self.assertEqual(
            self.headless["run-name"],
            "action:${{ inputs.action }}:pool:${{ inputs.runner_pool }}",
        )
        self.assertNotIn("push", self.headless["on"])

    def test_headless_dispatch_resumes_one_android_target_or_the_full_matrix(self):
        dispatch = self.headless["on"]["workflow_dispatch"]["inputs"]
        targets = dispatch["target"]["options"]
        self.assertEqual(
            targets,
            [
                "all",
                "fold",
                "phone",
                "firetv",
                "tablet",
                "tablet-universal",
                "automotive-universal",
                "automotive-amazon",
                "android-legacy",
            ],
        )
        matrix_target = self.headless["jobs"]["android"]["strategy"]["matrix"]["target"]
        self.assertIn("format('[\"{0}\"]', inputs.target)", matrix_target)
        for target in targets[1:]:
            self.assertIn(f'"{target}"', matrix_target)
        self.assertEqual(dispatch["mode"]["default"], "source-only")
        self.assertEqual(dispatch["include_ios"]["default"], "false")

    def test_manual_release_mode_uses_the_selected_producer_run(self):
        android = self.headless["jobs"]["android"]
        self.assertIn("inputs.release_run", android["with"]["release_run"])
        self.assertIn("inputs.build_source", android["with"]["build_source"])
        self.assertEqual(
            android["with"]["source_only"],
            "${{ github.event_name != 'workflow_dispatch' || inputs.mode == 'source-only' }}",
        )
        self.assertEqual(
            self.headless["jobs"]["ios"]["if"],
            "${{ github.event_name != 'workflow_dispatch' || inputs.include_ios }}",
        )

    def test_source_interaction_apk_sets_up_go_for_native_assets(self):
        steps = self.foldable["jobs"]["fold"]["steps"]
        go_setup = next(
            step
            for step in steps
            if step.get("name") == "Set up the private-network Go toolchain for native assets"
        )
        build = next(
            step
            for step in steps
            if step.get("name") == "Build same-source interaction-test APK"
        )
        self.assertEqual(go_setup["if"], "${{ inputs.build_source || inputs.source_only }}")
        self.assertEqual(
            go_setup["uses"],
            "actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5",
        )
        self.assertEqual(go_setup["with"]["go-version-file"], "native/private_network/go.mod")
        self.assertEqual(go_setup["with"]["cache"], "false")
        self.assertLess(steps.index(go_setup), steps.index(build))

    def test_source_interaction_apk_installs_the_pinned_native_cmake(self):
        steps = self.foldable["jobs"]["fold"]["steps"]
        cmake_setup = next(
            step
            for step in steps
            if step.get("name") == "Install pinned Android SDK CMake for native assets"
        )
        build = next(
            step
            for step in steps
            if step.get("name") == "Build same-source interaction-test APK"
        )
        self.assertEqual(cmake_setup["if"], "${{ inputs.build_source || inputs.source_only }}")
        self.assertEqual(cmake_setup["run"], "sdkmanager --install 'cmake;4.1.2'")
        self.assertLess(steps.index(cmake_setup), steps.index(build))

    def test_minified_instrumentation_runs_on_the_owned_emulator(self):
        steps = self.universal["jobs"]["tablet"]["steps"]
        instrumentation = next(
            step for step in steps if step.get("name") == "Run minified Android R8 reachability instrumentation"
        )
        self.assertEqual(
            instrumentation["if"],
            "${{ inputs.minified_qa && inputs.device_class == 'phone' }}",
        )
        self.assertIn("android-r8-reachability --fail-fast", instrumentation["run"])
        self.assertLess(
            next(
                i
                for i, step in enumerate(steps)
                if step.get("name") == "Create an Android ${{ inputs.device_class }} x86_64 emulator"
            ),
            steps.index(instrumentation),
        )
        self.assertEqual(self.foldable["jobs"]["phone"]["with"]["minified_qa"], "${{ inputs.minified_qa }}")

    def test_instrumentation_builds_the_minified_variant_and_release_snapshot(self):
        harness = (ROOT / "scripts/maestro/run_maestro_ci.py").read_text(encoding="utf-8")
        target = harness[harness.index("def run_android_r8_reachability") : harness.index("def run_recipes")]
        self.assertIn(":app:connectedMinifiedAndroidTest", target)
        self.assertIn("-Pplezy.testBuildType=minified", target)
        self.assertNotIn("-x", target)

    def test_minified_test_classpaths_align_flutter_integration_test_dependencies(self):
        gradle = (ROOT / "android/app/build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn('"minifiedRuntimeClasspath"', gradle)
        self.assertIn('"minifiedAndroidTestRuntimeClasspath"', gradle)
        self.assertIn('"androidx.test:runner" to "1.7.0"', gradle)
        self.assertIn('"androidx.test:rules" to "1.7.0"', gradle)
        self.assertIn('"androidx.test.espresso:espresso-core" to "3.7.0"', gradle)
        self.assertIn("resolutionStrategy.eachDependency", gradle)
        self.assertIn("Normal app variants", gradle)


if __name__ == "__main__":
    unittest.main()
