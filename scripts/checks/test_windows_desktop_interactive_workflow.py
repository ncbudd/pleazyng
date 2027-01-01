from pathlib import Path
import json
import re
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github/workflows/windows-desktop-interactive-qa.yml"
WINDOWS_UIA_WORKFLOW_PATH = ROOT / ".github/workflows/windows-uia-provider-probe.yml"
INTERACTIVE_QA_PATH = ROOT / "scripts/qa/windows_desktop_interactive_qa.ps1"
WINDOWS_RUNNER_CMAKE_PATH = ROOT / "windows/runner/CMakeLists.txt"
WINDOWS_CMAKE_PATH = ROOT / "windows/CMakeLists.txt"


class WindowsDesktopInteractiveWorkflowTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow_source = WORKFLOW_PATH.read_text(encoding="utf-8")
        self.workflow = yaml.load(self.workflow_source, Loader=yaml.BaseLoader)
        self.windows_uia_source = WINDOWS_UIA_WORKFLOW_PATH.read_text(encoding="utf-8")
        self.windows_uia_workflow = yaml.load(
            self.windows_uia_source, Loader=yaml.BaseLoader
        )
        self.interactive_qa = INTERACTIVE_QA_PATH.read_text(encoding="utf-8")
        self.windows_runner_cmake = WINDOWS_RUNNER_CMAKE_PATH.read_text(encoding="utf-8")
        self.windows_cmake = WINDOWS_CMAKE_PATH.read_text(encoding="utf-8")

    def test_windows_ffi_jni_delays_optional_jvm_until_used(self) -> None:
        plugin_import = self.windows_cmake.index("include(flutter/generated_plugins.cmake)")
        jni_delay_load = self.windows_cmake.index("if(MSVC AND TARGET jni)")
        self.assertGreater(jni_delay_load, plugin_import)
        self.assertIn('target_link_options(jni PRIVATE "/DELAYLOAD:jvm.dll")', self.windows_cmake)
        self.assertIn("target_link_libraries(jni delayimp)", self.windows_cmake)

    def test_steam_opus_runtime_is_installed_beside_the_windows_app(self) -> None:
        self.assertIn("add_dependencies(${BINARY_NAME} opus)", self.windows_runner_cmake)
        self.assertIn(
            'install(TARGETS opus\n    RUNTIME DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"\n    COMPONENT Runtime)',
            self.windows_cmake,
        )
        verify = next(
            step for step in self.workflow["jobs"]["windows-ui"]["steps"]
            if step.get("name") == "Verify the installed Windows QA runtime bundle"
        )
        self.assertIn("opus.dll", verify["run"])
        self.assertIn("Windows Steam Opus runtime was not installed", verify["run"])

    def test_manual_dispatch_uses_the_private_jit_admission_contract(self) -> None:
        self.assertTrue(self.workflow_source.startswith("# packer-windows-jit-v1\n"))
        self.assertEqual(self.workflow["permissions"], {"contents": "read"})
        dispatch = self.workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["action"]["options"], ["interactive-qa"])
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(
            self.workflow["run-name"],
            "action:${{ inputs.action }}:pool:${{ inputs.runner_pool }}",
        )
        self.assertNotIn("push", self.workflow["on"])

    def test_manual_engine_probe_selects_one_native_architecture(self) -> None:
        dispatch = self.workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["engine"]["options"], ["patched", "stock"])
        self.assertEqual(dispatch["engine"]["default"], "patched")
        self.assertEqual(dispatch["arch"]["options"], ["x64", "arm64", "both"])
        self.assertEqual(dispatch["arch"]["default"], "x64")
        job = self.workflow["jobs"]["windows-ui"]
        matrix_include = job["strategy"]["matrix"]["include"]
        self.assertIn("fromJSON", matrix_include)
        self.assertIn("inputs.arch == 'both'", matrix_include)
        self.assertIn("inputs.arch == 'arm64'", matrix_include)
        self.assertNotIn("if", job)
        matrix_variants = [json.loads(value) for value in re.findall(r"'(\[.*?\])'", matrix_include)]
        self.assertEqual(
            {
                tuple(sorted((entry["arch"], entry["flutter_setup"]) for entry in variant))
                for variant in matrix_variants
            },
            {
                (
                    ("arm64", "git"),
                    ("x64", "action"),
                ),
                (("arm64", "git"),),
                (("x64", "action"),),
            },
        )
        self.assertIn('"group":"packer-windows"', job["runs-on"])
        self.assertIn('"gha-{0}-{1}-windows-desktop-ui"', job["runs-on"])
        self.assertNotIn("windows-2025", job["runs-on"])
        self.assertNotIn("windows-11-vs2026-arm", job["runs-on"])
        steps = job["steps"]
        identity = next(step for step in steps if step.get("name") == "Record source and app identity")
        precache = next(step for step in steps if step.get("name") == "Precache Flutter Windows engine")
        install = next(step for step in steps if step.get("name") == "Install patched Flutter engine")
        self.assertIn("engine=${{ inputs.engine || 'patched' }}", identity["run"])
        self.assertEqual(install["if"], "github.event_name != 'workflow_dispatch' || inputs.engine == 'patched'")
        self.assertEqual(precache["run"], "flutter precache --windows")
        self.assertLess(steps.index(precache), steps.index(install))

    def test_both_windows_build_architectures_launch_the_actual_app(self) -> None:
        matrix_include = self.workflow["jobs"]["windows-ui"]["strategy"]["matrix"]["include"]
        self.assertIn('"arch":"x64"', matrix_include)
        self.assertIn('"arch":"arm64"', matrix_include)
        steps = self.workflow["jobs"]["windows-ui"]["steps"]
        build = next(step for step in steps if step.get("name") == "Prepare and build the Windows desktop app")
        stage = next(step for step in steps if step.get("name") == "Stage the Windows debug runtime bundle")
        runtime_audit = next(
            step for step in steps if step.get("name") == "Capture initial Windows runtime dependency report"
        )
        debug_runtime = next(
            step for step in steps
            if step.get("name") == "Stage the architecture-matched debug CRT beside the Windows UI app"
        )
        all_debug_runtimes = next(
            step for step in steps if step.get("name") == "Stage all architecture-matched Windows debug runtimes"
        )
        reconfigure_runtime = next(
            step for step in steps if step.get("name") == "Reconfigure and reinstall the Windows QA runtime bundle"
        )
        verify_runtime = next(
            step for step in steps if step.get("name") == "Verify the installed Windows QA runtime bundle"
        )
        prepare_desktop = next(
            step for step in steps
            if step.get("name") == "Prepare the Windows runner desktop for UI automation"
        )
        native_probe = next(
            step for step in steps
            if step.get("name") == "Probe Pleazyng through native Windows accessibility"
        )
        loader_diagnostics = next(
            step for step in steps if step.get("name") == "Capture Windows loader snaps after startup failure"
        )
        integration = next(
            step for step in steps
            if step.get("name") == "Launch and interact with Pleazyng through Flutter integration_test"
        )
        outcomes = next(
            step for step in steps if step.get("name") == "Record Windows interaction driver outcomes"
        )
        self.assertIn("cmake --build $buildDir --config Debug --parallel 2", build["run"])
        self.assertIn("cmake --build $buildDir --config Debug --parallel 2 --target pleazyng", build["run"])
        self.assertLess(
            build["run"].index("--target pleazyng"),
            build["run"].index("$app = Join-Path $buildDir 'runner/Debug/pleazyng.exe'"),
        )
        self.assertIn("cmake --install", stage["run"])
        self.assertLess(steps.index(build), steps.index(stage))
        self.assertLess(steps.index(stage), steps.index(runtime_audit))
        self.assertIn("runtime-bundle-files.txt", runtime_audit["run"])
        self.assertIn("runtime-dependents.txt", runtime_audit["run"])
        self.assertIn("vcomp140d.dll", debug_runtime["run"])
        self.assertIn("Copy-Item", debug_runtime["run"])
        self.assertIn("$bundle $name", debug_runtime["run"])
        self.assertIn("staged_$name", debug_runtime["run"])
        self.assertIn("$env:GITHUB_PATH", debug_runtime["run"])
        self.assertIn("$architecture", debug_runtime["run"])
        self.assertIn("DebugCRT", all_debug_runtimes["run"])
        self.assertIn("DebugOpenMP", all_debug_runtimes["run"])
        self.assertIn("PLEAZYNG_QA_DEBUG_CRT_MANIFEST", all_debug_runtimes["run"])
        self.assertIn("cmake -S windows -B $buildDir", reconfigure_runtime["run"])
        self.assertIn("cmake --build $buildDir --config Debug --target opus --parallel 2", reconfigure_runtime["run"])
        self.assertIn("runner/steam/opus/Debug/opus.dll", reconfigure_runtime["run"])
        self.assertIn("cmake --install $buildDir --config Debug", reconfigure_runtime["run"])
        self.assertLess(
            reconfigure_runtime["run"].index("cmake --build $buildDir --config Debug --target opus --parallel 2"),
            reconfigure_runtime["run"].index("cmake --install $buildDir --config Debug"),
        )
        self.assertIn("Get-Content -LiteralPath $manifest", verify_runtime["run"])
        self.assertIn("runtime-bundle-files.txt", verify_runtime["run"])
        self.assertIn("PLEAZYNG_QA_DEBUG_CRT_MANIFEST", self.windows_runner_cmake)
        self.assertIn("TARGET_FILE_DIR", self.windows_runner_cmake)
        self.assertIn("CONFIGURATIONS Debug", self.windows_runner_cmake)
        self.assertIn("file(TO_CMAKE_PATH", self.windows_runner_cmake)
        self.assertIn("FILES ${_pleazyng_qa_debug_crt_cmake_files}", self.windows_runner_cmake)
        self.assertNotIn("FILES ${_pleazyng_qa_debug_crt_files}", self.windows_runner_cmake)
        self.assertLess(steps.index(runtime_audit), steps.index(prepare_desktop))
        self.assertLess(steps.index(debug_runtime), steps.index(all_debug_runtimes))
        self.assertLess(steps.index(all_debug_runtimes), steps.index(reconfigure_runtime))
        self.assertLess(steps.index(reconfigure_runtime), steps.index(verify_runtime))
        self.assertLess(steps.index(verify_runtime), steps.index(prepare_desktop))
        self.assertLess(steps.index(prepare_desktop), steps.index(integration))
        self.assertLess(steps.index(integration), steps.index(native_probe))
        self.assertEqual(integration["id"], "flutter_integration")
        self.assertEqual(integration["continue-on-error"], "true")
        self.assertEqual(native_probe["id"], "native_accessibility")
        self.assertEqual(native_probe["if"], "always()")
        self.assertNotIn("continue-on-error", native_probe)
        self.assertEqual(loader_diagnostics["if"], "always() && steps.native_accessibility.outcome == 'failure'")
        self.assertIn("interaction-events.json", loader_diagnostics["run"])
        self.assertIn("@($receipt.events).Count -gt 0", loader_diagnostics["run"])
        self.assertIn("gflags /i 'pleazyng.exe' +sls", loader_diagnostics["run"])
        self.assertIn("gflags /i 'pleazyng.exe' -sls", loader_diagnostics["run"])
        self.assertIn("cdb.exe", loader_diagnostics["run"])
        self.assertIn("-logo", loader_diagnostics["run"])
        self.assertIn("APPDATA", loader_diagnostics["run"])
        self.assertIn("LOCALAPPDATA", loader_diagnostics["run"])
        self.assertIn("-WorkingDirectory (Split-Path -Parent $app)", loader_diagnostics["run"])
        self.assertIn("WaitForExit(30000)", loader_diagnostics["run"])
        self.assertLess(steps.index(native_probe), steps.index(loader_diagnostics))
        self.assertLess(steps.index(loader_diagnostics), steps.index(outcomes))
        self.assertIn("ScoobeSystemSettingEnabled", prepare_desktop["run"])
        self.assertIn("UserOOBEBroker", prepare_desktop["run"])
        self.assertIn("WWAHost", prepare_desktop["run"])
        self.assertIn("CASCADIA_HOSTING_WINDOW_CLASS", prepare_desktop["run"])
        self.assertLess(steps.index(stage), steps.index(integration))
        self.assertIn("windows_desktop_interactive_qa.ps1", native_probe["run"])
        self.assertIn("integration_test/windows_desktop_interactive_qa_test.dart", integration["run"])

        self.assertEqual(outcomes["if"], "always()")
        self.assertIn("steps.flutter_integration.outcome", outcomes["run"])
        self.assertIn("steps.native_accessibility.outcome", outcomes["run"])
        self.assertLess(steps.index(native_probe), steps.index(outcomes))

    def test_windows_uia_probe_uses_the_manual_private_windows_jit_route(self) -> None:
        self.assertTrue(self.windows_uia_source.startswith("# packer-windows-jit-v1\n"))
        self.assertEqual(set(self.windows_uia_workflow["on"]), {"workflow_dispatch"})
        dispatch = self.windows_uia_workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["action"]["options"], ["windows-uia-probe"])
        self.assertEqual(dispatch["action"]["required"], "true")
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(dispatch["runner_pool"]["required"], "true")
        self.assertEqual(
            self.windows_uia_workflow["run-name"],
            "action:${{ inputs.action }}:pool:${{ inputs.runner_pool }}",
        )
        job = self.windows_uia_workflow["jobs"]["probe"]
        self.assertIn('"group":"packer-windows"', job["runs-on"])
        self.assertIn('"gha-{0}-windows-uia-provider-probe"', job["runs-on"])

    def test_windows_interaction_uses_isolated_flutter_integration_runner(self) -> None:
        steps = self.workflow["jobs"]["windows-ui"]["steps"]
        integration = next(
            step for step in steps
            if step.get("name") == "Launch and interact with Pleazyng through Flutter integration_test"
        )
        self.assertEqual(integration["shell"], "pwsh")
        self.assertIn("PLEAZYNG_QA_PROFILE", integration["run"])
        self.assertIn("APPDATA", integration["run"])
        self.assertIn("LOCALAPPDATA", integration["run"])
        self.assertIn("PLEAZYNG_ARCH", integration["run"])
        test_source = (ROOT / "integration_test/windows_desktop_interactive_qa_test.dart").read_text(encoding="utf-8")
        self.assertIn("Platform.environment['PLEAZYNG_ARCH']", test_source)
        settings_selector = re.compile(r"^Settings.*", re.DOTALL)
        self.assertIn("find.bySemanticsLabel(RegExp(r'^Settings.*', dotAll: true))", test_source)
        self.assertNotIn("RegExp(r'(?s)", test_source)
        for label in ("Settings", "Settings\nSettings"):
            with self.subTest(label=label):
                self.assertRegex(label, settings_selector)
        self.assertIn("flutter test --verbose --no-pub -d windows --reporter expanded", integration["run"])

    def test_windows_flow_drives_the_built_bundle_with_ui_automation(self) -> None:
        for required in (
            "UIAutomationClient",
            "AutomationElement]::RootElement",
            "InvokePattern",
            "AccessibleObjectFromWindow",
            "get_accName",
            "accDoDefaultAction",
            "OBJID_CLIENT",
            "msaa-probe.json",
            "child_count = $null",
            "first_child = $null",
            "PleazyngWindowNative",
            "EnumChildWindows",
            "EnumerateChildWindows",
            "native child window class",
            "$bestScore = -1",
            "if ($score -gt $bestScore)",
            "ShowWindowAsync",
            "DismissShellOverlay",
            "keybd_event",
            "AttachThreadInput",
            "BringWindowToTop",
            "SetActiveWindow",
            "for ($attempt = 0; $attempt -lt 8; $attempt++)",
            "[PleazyngWindowNative]::ActivateWindow($handle)",
            "[PleazyngWindowNative]::GetForegroundWindow()",
            "Add-Event 'focus' 'Pleazyng native window'",
            "ConvertTo-Json -InputObject @($items)",
            "Start-Process -FilePath $app",
            "Wait-ForWindow",
            "Start fresh",
            "Use files and books",
            "Add source",
            "Video Playback",
            "Appearance",
            "Downloads",
            "interaction-events.json",
            "startup-stdout.log",
            "startup-stderr.log",
            "Save-StartupFailureEvents",
            "Get-WinEvent",
            "startup-application-events.json",
        ):
            with self.subTest(required=required):
                self.assertIn(required, self.interactive_qa)
        self.assertNotIn("$script:window.SetFocus()", self.interactive_qa)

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

if __name__ == "__main__":
    unittest.main()
