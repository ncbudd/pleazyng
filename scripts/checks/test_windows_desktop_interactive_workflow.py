from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github/workflows/windows-desktop-interactive-qa.yml"
INTEGRATION_TEST_PATH = ROOT / "integration_test/windows_desktop_interactive_qa_test.dart"


class WindowsDesktopInteractiveWorkflowTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow = yaml.load(WORKFLOW_PATH.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)
        self.integration_test = INTEGRATION_TEST_PATH.read_text(encoding="utf-8")

    def test_push_is_limited_to_the_qa_branch_and_relevant_sources(self) -> None:
        self.assertEqual(
            self.workflow["on"]["push"]["branches"],
            ["qa/headless-build-qualification-20261218"],
        )
        paths = self.workflow["on"]["push"]["paths"]
        self.assertIn("integration_test/**", paths)
        self.assertIn(".github/workflows/windows-desktop-interactive-qa.yml", paths)
        self.assertEqual(self.workflow["permissions"], {"contents": "read"})

    def test_both_windows_build_architectures_launch_the_actual_app(self) -> None:
        targets = self.workflow["jobs"]["windows-ui"]["strategy"]["matrix"]["include"]
        self.assertEqual({target["arch"] for target in targets}, {"x64", "arm64"})
        steps = self.workflow["jobs"]["windows-ui"]["steps"]
        build = next(step for step in steps if step.get("name") == "Prepare and build the Windows desktop app")
        stage = next(step for step in steps if step.get("name") == "Stage the Windows debug runtime bundle")
        launch = next(
            step for step in steps
            if step.get("name") == "Launch and interact with Pleazyng through Flutter integration testing"
        )
        self.assertIn("cmake --build $buildDir --config Debug --parallel 2", build["run"])
        self.assertNotIn("--target pleazyng", build["run"])
        self.assertIn("cmake --install", stage["run"])
        self.assertLess(steps.index(build), steps.index(stage))
        self.assertLess(steps.index(stage), steps.index(launch))
        self.assertIn("flutter test --verbose --no-pub -d windows", launch["run"])
        self.assertIn("Start-Process -FilePath $app", launch["run"])
        self.assertIn("startup-stdout.log", launch["run"])
        self.assertIn("startup-stderr.log", launch["run"])
        self.assertIn("startup-process.json", launch["run"])
        self.assertIn('architecture = $env:PLEAZYNG_ARCH', launch["run"])
        self.assertNotIn('architecture = $env:PLEZYNG_ARCH', launch["run"])
        self.assertIn('pleazyng-windows-ui-$env:PLEAZYNG_ARCH', launch["run"])
        self.assertIn("flutter-test-verbose.log", launch["run"])
        self.assertIn("--verbose", launch["run"])
        self.assertIn("integration_test/windows_desktop_interactive_qa_test.dart", launch["run"])
        self.assertIn("APPDATA", launch["run"])
        self.assertIn("LOCALAPPDATA", launch["run"])

    def test_patched_engine_installer_has_read_only_github_api_auth(self) -> None:
        install = next(
            step for step in self.workflow["jobs"]["windows-ui"]["steps"]
            if step.get("name") == "Install patched Flutter engine"
        )
        self.assertEqual(install["env"], {"GH_TOKEN": "${{ github.token }}"})

    def test_arm64_whisper_is_prepared_before_flutter_configures_the_app(self) -> None:
        steps = self.workflow["jobs"]["windows-ui"]["steps"]
        whisper = next(step for step in steps if step.get("name") == "Build the pinned Whisper ARM64 backend with Clang")
        app_build = next(step for step in steps if step.get("name") == "Prepare and build the Windows desktop app")
        self.assertEqual(whisper["if"], "matrix.arch == 'arm64'")
        self.assertIn("scripts/prepare_windows_arm64_whisper.py", whisper["run"])
        self.assertLess(steps.index(whisper), steps.index(app_build))

    def test_hosted_native_downloads_use_checksum_verified_direct_routes(self) -> None:
        download = next(
            step for step in self.workflow["jobs"]["windows-ui"]["steps"]
            if step.get("name") == "Download and verify pinned Windows native dependencies"
        )
        self.assertEqual(download["env"]["PLEZYNG_ALLOW_DIRECT_DOWNLOADS"], "1")
        for script in (
            "download-pinned-mpv.ps1",
            "download-pinned-simdutf.ps1",
            "download-pinned-winsparkle.ps1",
            "download-pinned-sdl3.ps1",
            "download-pinned-torrent-dependencies.ps1",
        ):
            with self.subTest(script=script):
                self.assertIn(script, download["run"])

    def test_windows_app_build_allows_pinned_vulkan_runtime_download(self) -> None:
        build = next(
            step for step in self.workflow["jobs"]["windows-ui"]["steps"]
            if step.get("name") == "Prepare and build the Windows desktop app"
        )
        self.assertEqual(build["env"]["PLEZYNG_ALLOW_DIRECT_DOWNLOADS"], "1")
        self.assertIn("cmake --build $buildDir", build["run"])

    def test_integration_flow_exercises_local_first_run_and_settings(self) -> None:
        for required in (
            "IntegrationTestWidgetsFlutterBinding",
            "app.main()",
            "Start fresh",
            "Use files and books",
            "Add source",
            "Video Playback",
            "Appearance",
            "Downloads",
            "interaction-events.json",
        ):
            with self.subTest(required=required):
                self.assertIn(required, self.integration_test)


if __name__ == "__main__":
    unittest.main()
