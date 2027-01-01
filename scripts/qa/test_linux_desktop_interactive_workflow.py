import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW_PATH = ROOT / ".github/workflows/linux-desktop-interactive-qa.yml"
sys.path.insert(0, str(ROOT / "scripts/qa"))
import linux_desktop_interactive_qa  # noqa: E402


class LinuxDesktopInteractiveWorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.workflow = yaml.load(WORKFLOW_PATH.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)
        cls.steps = cls.workflow["jobs"]["linux-ui"]["steps"]

    def test_manual_dispatch_uses_the_private_jit_admission_contract(self):
        self.assertEqual(self.workflow["permissions"], {"contents": "read"})
        dispatch = self.workflow["on"]["workflow_dispatch"]["inputs"]
        self.assertEqual(dispatch["action"]["options"], ["interactive-qa"])
        self.assertEqual(dispatch["runner_pool"]["options"], ["private"])
        self.assertEqual(
            self.workflow["run-name"],
            "action:${{ inputs.action }}:pool:${{ inputs.runner_pool }}",
        )
        self.assertNotIn("push", self.workflow["on"])

    def test_native_x64_and_arm64_lanes_are_distinct(self):
        lanes = self.workflow["jobs"]["linux-ui"]["strategy"]["matrix"]["include"]
        self.assertEqual([lane["arch"] for lane in lanes], ["x64", "arm64"])
        self.assertTrue(self.workflow["jobs"]["linux-ui"]["runs-on"].startswith("${{ fromJSON(format("))
        self.assertIn('"group":"ng-shared-main-jit"', self.workflow["jobs"]["linux-ui"]["runs-on"])
        self.assertIn('"gha-{0}-{1}-linux-desktop-ui"', self.workflow["jobs"]["linux-ui"]["runs-on"])
        self.assertEqual(set(lanes[0]), {"arch"})
        self.assertEqual(set(lanes[1]), {"arch"})

    def test_guest_ui_unit_tests_run_after_native_atspi_dependencies_are_installed(self):
        dependency_step = next(
            i for i, step in enumerate(self.steps) if step.get("name") == "Verify desktop and accessibility dependencies"
        )
        test_step = next(
            i for i, step in enumerate(self.steps) if step.get("name") == "Test the native AT-SPI guest UI helper"
        )

        self.assertLess(dependency_step, test_step)
        self.assertEqual(self.steps[test_step]["run"], "python3 scripts/aerynos/test_guest_ui.py -v")
        guard_script = (ROOT / "scripts/ci_guard_checks.sh").read_text(encoding="utf-8")
        self.assertIn('if [[ "$guard_test" == "scripts/aerynos/test_guest_ui.py" ]]', guard_script)

    def test_linux_prerequisites_are_prebootstrapped_without_guest_sudo(self):
        dependencies = next(
            step for step in self.steps if step.get("name") == "Verify desktop and accessibility dependencies"
        )
        rust = next(step for step in self.steps if step.get("name") == "Verify Rust launcher for MilkRust")
        self.assertIn("dpkg-query", dependencies["run"])
        self.assertNotIn("sudo", dependencies["run"])
        self.assertNotIn("apt-get", dependencies["run"])
        self.assertNotIn("sudo", rust["run"])
        self.assertNotIn("apt-get", rust["run"])

    def test_native_download_token_is_scoped_to_build_step(self):
        build = next(step for step in self.steps if step.get("name") == "Build same-source Linux desktop debug app")
        self.assertEqual(build["env"], {"GH_TOKEN": "${{ github.token }}"})
        self.assertNotIn("GH_TOKEN", self.workflow.get("env", {}))

    def test_pinned_jellyfin_fixture_provisions_docker_and_checks_container_identity(self):
        docker_setup = next(
            i for i, step in enumerate(self.steps)
            if step.get("name") == "Prepare Docker for the pinned Jellyfin UI fixture"
        )
        fixture = next(
            i for i, step in enumerate(self.steps)
            if step.get("name") == "Prepare the pinned Jellyfin container and media fixture"
        )
        launch = next(
            step for step in self.steps
            if step.get("name") == "Launch Jellyfin and interact with Pleazyng under Xvfb"
        )

        self.assertLess(docker_setup, fixture)
        self.assertIn("sudo apt-get install -y --no-install-recommends -o Acquire::Retries=3 docker.io", self.steps[docker_setup]["run"])
        self.assertIn("sudo systemctl start docker", self.steps[docker_setup]["run"])
        self.assertIn("sudo docker info", self.steps[docker_setup]["run"])
        self.assertIn("sudo docker pull --platform", self.steps[fixture]["run"])
        self.assertIn("@sha256:${jellyfin_digest}", self.steps[fixture]["run"])
        self.assertIn("sudo docker image inspect", self.steps[fixture]["run"])
        self.assertIn('[[ "$actual_platform" == "$expected_platform" ]]', self.steps[fixture]["run"])
        self.assertIn('[[ "$version" == "10.11.11" ]]', self.steps[fixture]["run"])
        self.assertIn("sudo docker run --detach", launch["run"])
        self.assertIn('--volume "$media_root:/media:ro"', launch["run"])
        self.assertIn("--media-root /media", launch["run"])
        self.assertIn("sudo docker logs", launch["run"])
        self.assertIn("sudo docker stop", launch["run"])
        self.assertIn("sudo docker rm", launch["run"])

    def test_private_network_go_toolchain_is_ready_before_flutter_build_hooks(self):
        go_setup = next(
            step
            for step in self.steps
            if step.get("name") == "Set up the private-network Go toolchain for Linux native assets"
        )
        build = next(step for step in self.steps if step.get("name") == "Build same-source Linux desktop debug app")

        self.assertEqual(
            go_setup["uses"],
            "actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5",
        )
        self.assertEqual(go_setup["with"]["go-version-file"], "native/private_network/go.mod")
        self.assertEqual(go_setup["with"]["cache"], "false")
        self.assertLess(self.steps.index(go_setup), self.steps.index(build))

    def test_pinned_visualizer_runtime_is_built_before_flutter(self):
        runtime = next(i for i, step in enumerate(self.steps) if step.get("name") == "Build the pinned Linux MilkRust runtime")
        build = next(i for i, step in enumerate(self.steps) if step.get("name") == "Build same-source Linux desktop debug app")
        self.assertLess(runtime, build)
        self.assertIn("scripts/visualizer/build_runtime.py", self.steps[runtime]["run"])
        self.assertIn('--architectures "${{ matrix.arch }}"', self.steps[runtime]["run"])

    def test_evidence_identity_is_created_before_any_fallible_build_step(self):
        identity = next(i for i, step in enumerate(self.steps) if step.get("name") == "Record source and app identity")
        build = next(i for i, step in enumerate(self.steps) if step.get("name") == "Build same-source Linux desktop debug app")
        self.assertLess(identity, build)
        self.assertIn('mkdir -p "$RUNNER_TEMP/pleazyng-linux-ui"', self.steps[identity]["run"])

    def test_actual_app_is_launched_under_xvfb_with_loopback_fixture(self):
        ui = next(step for step in self.steps if step.get("name") == "Launch Jellyfin and interact with Pleazyng under Xvfb")
        self.assertIn("dbus-run-session -- bash", ui["run"])
        self.assertIn("--jellyfin-url http://127.0.0.1:8096", ui["run"])
        self.assertIn("scripts/qa/linux_desktop_interactive_qa.py", ui["run"])
        self.assertIn("gnome-keyring-daemon --unlock --components=secrets", ui["run"])
        self.assertIn("org.freedesktop.secrets", ui["run"])
        self.assertIn('export PLEAZYNG_APP="$app"', ui["run"])
        self.assertIn('--app "$PLEAZYNG_APP"', ui["run"])
        dependencies = next(step for step in self.steps if step.get("name") == "Verify desktop and accessibility dependencies")
        self.assertIn("gnome-keyring", dependencies["run"])
        self.assertIn("gir1.2-atspi-2.0", dependencies["run"])
        self.assertNotIn("gir1.2-at-spi-2.0", dependencies["run"])

    def test_fresh_desktop_profile_selects_start_fresh_before_server_onboarding(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        choice = harness.index('("Start fresh", "Connect to Jellyfin", "Sign in with Plex", "Plex")')
        dismiss = harness.index('self.click("Start fresh")', choice)
        server_onboarding = harness.index('self.wait_any(("Connect to Jellyfin", "Sign in with Plex", "Plex"), timeout=90)')
        self.assertLess(choice, dismiss)
        self.assertLess(dismiss, server_onboarding)

    def test_server_form_falls_back_when_helper_rejects_text_readback(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        self.assertIn("except (RuntimeError, subprocess.CalledProcessError):", harness)
        self.assertIn('self.request("length", label) == len(value)', harness)

    def test_password_field_without_accessible_bounds_uses_a_verified_pointer_target(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.events = []
        session.pointer_click = Mock()
        session.click = Mock()
        session.key = Mock()
        session.type_text = Mock()
        session.request = Mock(return_value=len("maestro"))

        session.fill_secret("Password", "maestro", position=(100, 278))

        session.pointer_click.assert_called_once_with(
            100, 278, purpose="focus Password without AT-SPI bounds"
        )
        session.click.assert_not_called()
        self.assertEqual(session.key.call_args_list, [unittest.mock.call("ctrl+a")])
        session.type_text.assert_called_once_with("maestro")
        session.request.assert_called_once_with("length", "Password")
        self.assertEqual(
            session.events,
            [{"action": "fill-protected-field", "control": "Password", "characters": 7}],
        )

    def test_server_result_click_has_an_accessible_bounds_fallback_and_capture(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        helper = (ROOT / "scripts/aerynos/guest_ui.py").read_text(encoding="utf-8")
        self.assertIn('self.request("bounds-visible", label)', harness)
        self.assertIn('self.request("click-visible", label)', harness)
        self.assertIn('self.request("dump-visible")', harness)
        self.assertIn('"mousemove", "--sync"', harness)
        self.assertIn('self.capture("server-discovery")', harness)
        self.assertIn("elif command in ('bounds', 'bounds-visible'):", helper)
        self.assertIn("elif command in ('click', 'click-visible'):", helper)
        self.assertIn("if command == 'dump-visible':", helper)
        self.assertIn("component.get_extents(Atspi.CoordType.SCREEN)", helper)

    def test_search_fallback_accepts_a_pointer_click_that_opens_search_directly(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.wait_until_visible = Mock(side_effect=(False, True))
        session.pointer_click = Mock()
        session.click = Mock()
        session.wait = Mock()

        self.assertEqual(session.open_search(), "Search everything")

        session.pointer_click.assert_called_once_with(
            68, 118, purpose="open or select Search in the collapsed navigation rail"
        )
        session.click.assert_not_called()
        session.wait.assert_called_once_with("Search everything")

    def test_search_fallback_clicks_the_accessible_row_when_pointer_only_expands_rail(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.wait_until_visible = Mock(side_effect=(False, False))
        session.pointer_click = Mock()
        session.click = Mock()
        session.wait = Mock()

        self.assertEqual(session.open_search(), "Search everything")

        session.wait_until_visible.assert_has_calls(
            [
                unittest.mock.call("Search", timeout=2),
                unittest.mock.call("Search everything", timeout=10),
            ]
        )
        session.wait.assert_has_calls(
            [unittest.mock.call("Search", timeout=10), unittest.mock.call("Search everything")]
        )
        session.click.assert_called_once_with("Search")

    def test_accessibility_wait_can_verify_a_picker_option_disappeared(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.process = None
        session.visible_labels = Mock(side_effect=({"Release Year"}, set()))

        with patch.object(linux_desktop_interactive_qa.time, "sleep", return_value=None):
            self.assertTrue(session.wait_until_hidden("Release Year", timeout=1))

        self.assertEqual(session.visible_labels.call_count, 2)

    def test_linux_watchlist_journey_exercises_sort_filter_clear_and_search(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.wait = Mock()
        session.wait_any = Mock(return_value="Recent searches · Edit")
        session.click = Mock()
        session.pointer_click = Mock()
        session.capture = Mock()
        session.wait_until_hidden = Mock(return_value=True)

        session.browse_watchlist_controls()

        session.pointer_click.assert_called_once_with(
            68, 188, purpose="open Watchlist from the collapsed navigation rail"
        )
        self.assertEqual(
            [call.args[0] for call in session.click.call_args_list],
            [
                "Sort",
                "Title",
                "Title",
                "Release Year",
                "All",
                "Movies",
                "Clear",
                "Add to Watchlist",
            ],
        )
        self.assertEqual(
            [call.args[0] for call in session.wait.call_args_list[:3]],
            ["Watchlist", "Nothing here yet", "Sort By"],
        )
        self.assertEqual(
            [call.args[0] for call in session.wait_until_hidden.call_args_list],
            ["Release Year", "Title", "TV Shows", "No items match the active filters"],
        )
        session.wait_any.assert_called_once_with(("Search everything", "Recent searches · Edit"))
        self.assertEqual(
            [call.args[0] for call in session.capture.call_args_list],
            [
                "watchlist-empty",
                "watchlist-sort-picker",
                "watchlist-sort-title",
                "watchlist-sort-release-year",
                "watchlist-type-filter-picker",
                "watchlist-filter-movies-empty",
                "watchlist-add-opens-search",
            ],
        )

    def test_settings_uses_the_visible_gear_when_collapsed_rail_hides_its_label(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.wait_until_visible = Mock(return_value=False)
        session.pointer_click = Mock()
        session.click = Mock()
        session.wait = Mock()

        session.open_settings()

        session.pointer_click.assert_called_once_with(
            68, 674, purpose="open Settings from the collapsed navigation rail"
        )
        session.click.assert_not_called()
        session.wait.assert_called_once_with("Video Playback")

    def test_settings_uses_its_accessible_label_when_the_rail_is_expanded(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.wait_until_visible = Mock(return_value=True)
        session.pointer_click = Mock()
        session.click = Mock()
        session.wait = Mock()

        session.open_settings()

        session.click.assert_called_once_with("Settings")
        session.pointer_click.assert_not_called()
        session.wait.assert_called_once_with("Video Playback")

    def test_search_navigation_waits_for_the_page_field_not_the_rail_label(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        leave = harness.index("self.hover(300, 118)")
        hover = harness.index("self.hover(68, 118)", leave)
        settle = harness.index("time.sleep(0.25)", hover)
        hover_wait = harness.index('self.wait_until_visible("Search", timeout=2)', settle)
        fallback = harness.index(
            'self.pointer_click(68, 118, purpose="open or select Search in the collapsed navigation rail")', hover_wait
        )
        wait = harness.index('self.wait(search_field)', fallback)
        self.assertLess(leave, hover)
        self.assertLess(hover, hover_wait)
        self.assertLess(hover, settle)
        self.assertLess(settle, hover_wait)
        self.assertLess(hover_wait, fallback)
        self.assertGreater(wait, fallback)
        self.assertIn("time.sleep(0.25)", harness[leave:hover])
        self.assertIn("beyond even its 220px expanded width", harness)
        self.assertIn('("xdotool", "mousemove", str(x), str(y), "click", "1")', harness)
        self.assertIn('search_field = "Search everything"', harness)
        self.assertIn('self.fill(search_field, "Maestro Movie")', harness)
        self.assertNotIn('self.request("fill", search_field, "Maestro Movie")', harness)
        self.assertIn('"purpose": purpose', harness)

    def test_pointer_click_moves_to_the_requested_target_before_clicking(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.environment = {}
        session.events = []
        with patch.object(linux_desktop_interactive_qa.subprocess, "run") as run:
            session.pointer_click(68, 118, purpose="select Search in the expanded navigation rail")

        self.assertEqual(
            run.call_args.args[0],
            ("xdotool", "mousemove", "68", "118", "click", "1"),
        )
        self.assertEqual(
            session.events,
            [
                {
                    "action": "click",
                    "purpose": "select Search in the expanded navigation rail",
                    "position": {"x": 68, "y": 118},
                    "method": "pointer",
                }
            ],
        )

    def test_search_text_uses_keyboard_entry_and_verifies_field_value(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.events = []
        calls = []
        session.click = lambda label: calls.append(("click", label))
        session.key = lambda key: calls.append(("key", key))
        session.type_text = lambda value: calls.append(("type", value))
        session.request = lambda action, label: (
            calls.append((action, label)) or "Maestro Movie"
            if action == "form-text"
            else None
        )
        with patch.object(linux_desktop_interactive_qa.time, "sleep", return_value=None):
            session.fill("Search everything", "Maestro Movie")

        self.assertEqual(
            calls,
            [
                ("click", "Search everything"),
                ("key", "ctrl+a"),
                ("type", "Maestro Movie"),
                ("form-text", "Search everything"),
            ],
        )
        self.assertEqual(
            session.events,
            [{"action": "fill", "control": "Search everything", "characters": 13}],
        )

    def test_accessibility_labels_keep_short_actions_from_multiline_names(self):
        labels = linux_desktop_interactive_qa.DesktopUiSession.labels(
            [{"name": "Play, Maestro Jellyfin · SD\nPlay\nMaestro Jellyfin · SD"}, {"name": ""}]
        )

        self.assertEqual(labels, {"Play, Maestro Jellyfin · SD", "Play", "Maestro Jellyfin · SD"})

    def test_movie_details_and_back_follow_the_visible_search_journey(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        click_result = harness.index('self.click("Maestro Movie")')
        play_action = harness.index('self.wait_any(("Play", "Resume"))', click_result)
        back_flow = harness.index('self.return_from_movie_details(\'1 result · “Maestro Movie”\')', play_action)
        back_method = harness.index("def return_from_movie_details(", back_flow)
        accessible_back = harness.index('self.click("Back")', back_method)
        pointer_back = harness.index('self.pointer_click(\n                26,\n                34,', accessible_back)
        search_return = harness.index("self.wait(return_label)", back_method)
        returned_search_capture = harness.index('self.capture("search-results-after-movie-details-back")', back_flow)
        settings = harness.index("self.open_settings()", back_flow)
        playback_wait = harness.index('self.wait("Audio")', settings)
        playback_capture = harness.index('self.capture("settings-video-playback")', playback_wait)

        self.assertLess(click_result, play_action)
        self.assertLess(play_action, back_flow)
        self.assertLess(back_flow, back_method)
        self.assertLess(accessible_back, pointer_back)
        self.assertLess(pointer_back, search_return)
        self.assertLess(back_flow, returned_search_capture)
        self.assertLess(returned_search_capture, settings)
        self.assertGreater(settings, back_flow)
        self.assertLess(settings, playback_wait)
        self.assertLess(playback_wait, playback_capture)
        self.assertNotIn('self.wait("Player")', harness)
        self.assertNotIn('self.wait("Overview")', harness)

    def test_appearance_back_waits_for_destination_semantics(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        theme_capture = harness.index('self.capture("settings-appearance-theme-dark")')
        theme_back = harness.index('self.click("Back")', theme_capture)
        appearance_heading = harness.index('self.wait("Appearance")', theme_back)
        appearance_back = harness.index('self.wait("Back")', appearance_heading)
        parent_back = harness.index('self.click("Back")', appearance_back)

        self.assertLess(theme_back, appearance_heading)
        self.assertLess(appearance_heading, appearance_back)
        self.assertLess(appearance_back, parent_back)

    def test_download_queue_uses_navigation_rail_from_settings_categories(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        categories = harness.index('self.wait("Video Playback")')
        downloads = harness.index(
            'self.pointer_click(68, 470, purpose="open Downloads from the collapsed navigation rail")',
            categories,
        )
        empty_state = harness.index(
            'empty_label = self.wait_any(("No downloads yet", "No downloads", "Nothing is downloading"))',
            downloads,
        )

        self.assertNotIn('self.click("Back")', harness[categories:downloads])
        self.assertNotIn('self.click("Downloads")', harness[downloads:empty_state])
        self.assertLess(downloads, empty_state)

    def test_unnamed_linux_back_semantics_is_recorded_before_pointer_fallback(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(
            linux_desktop_interactive_qa.DesktopUiSession
        )
        session.findings = []
        session.events = []
        session.last_nodes = [
            {"name": "org.snapetech.pleazyng", "role": "application"},
            {"name": "", "role": "push button"},
            {"name": "More", "role": "push button"},
        ]
        session.request = Mock()
        session.capture = Mock()
        session.wait_until_visible = Mock(return_value=False)
        session.pointer_click = Mock()
        session.wait = Mock()
        session.click = Mock()
        with tempfile.TemporaryDirectory() as evidence_root:
            session.evidence = Path(evidence_root)

            session.return_from_movie_details("Maestro Movie")

            self.assertEqual(
                json.loads((session.evidence / "movie-details-atspi-snapshot.json").read_text(encoding="utf-8")),
                session.last_nodes,
            )

        self.assertEqual(
            session.findings,
            [
                {
                    "screen": "movie details",
                    "control": "Back",
                    "issue": "visible Back control has no accessible name in the AT-SPI tree",
                    "position": {"x": 26, "y": 34},
                    "unnamed_button_nodes": [{"tree_index": 1, "name": "", "role": "push button"}],
                }
            ],
        )
        session.capture.assert_has_calls(
            [
                unittest.mock.call("movie-details"),
                unittest.mock.call("movie-details-back-missing-accessibility"),
            ]
        )
        session.request.assert_not_called()
        session.pointer_click.assert_called_once_with(
            26,
            34,
            purpose="return from movie details after recording the unnamed Back control",
        )
        session.click.assert_not_called()
        session.wait.assert_called_once_with("Maestro Movie")

    def test_wait_retries_a_transient_accessibility_dump_error(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.process = SimpleNamespace(poll=lambda: None)
        session.last_nodes = []
        session.last_accessibility_error = None
        calls = 0

        def dump_nodes():
            nonlocal calls
            calls += 1
            if calls == 1:
                raise subprocess.CalledProcessError(1, ("guest_ui.py", "dump-visible"), stderr="temporary AT-SPI error")
            return [{"name": "Search"}]

        session.request = Mock(side_effect=lambda action: dump_nodes() if action == "dump-visible" else None)
        with patch.object(linux_desktop_interactive_qa.time, "sleep", return_value=None):
            session.wait("Search", timeout=1)

        self.assertEqual(calls, 2)
        self.assertIsNone(session.last_accessibility_error)

    def test_timed_out_read_restarts_accessibility_service_without_replaying_actions(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.environment = {}
        session.service = SimpleNamespace(poll=lambda: None)
        session._restart_accessibility_service = Mock()
        results = [
            subprocess.CalledProcessError(
                1,
                ("guest_ui.py", "dump"),
                stderr="TimeoutError: timed out while reading AT-SPI response",
            ),
            SimpleNamespace(stdout="[]"),
        ]
        with patch.object(linux_desktop_interactive_qa.subprocess, "run", side_effect=results) as run:
            self.assertEqual(session.request("dump"), [])

        session._restart_accessibility_service.assert_called_once_with()
        self.assertEqual(run.call_count, 2)

        session._restart_accessibility_service.reset_mock()
        with patch.object(
            linux_desktop_interactive_qa.subprocess,
            "run",
            side_effect=subprocess.CalledProcessError(
                1,
                ("guest_ui.py", "click", "Search"),
                stderr="TimeoutError: timed out while reading AT-SPI response",
            ),
        ):
            with self.assertRaises(subprocess.CalledProcessError):
                session.request("click", "Search")
        session._restart_accessibility_service.assert_not_called()

    def test_discovered_single_jellyfin_server_uses_its_visible_credentials_form(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        self.assertIn('if "Username" not in self.labels(self.nodes()):', harness)
        self.assertIn('self.click("Maestro Jellyfin")', harness)
        self.assertIn('self.fill_secret("Password", "maestro", position=(100, 278))', harness)

    def test_startup_timeout_preserves_the_last_tree_and_screen_evidence(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        self.assertIn("startup-timeout-accessibility.json", harness)
        self.assertIn("startup-timeout-button-details.json", harness)
        button_details = harness.index('self.request("dump-buttons")')
        fresh_client_dump = harness.index('(sys.executable, str(GUEST_UI), "dump")')
        full_diagnostics = harness.index('self.request("dump-diagnostics")')
        self.assertLess(button_details, full_diagnostics)
        self.assertLess(button_details, fresh_client_dump)
        self.assertIn('"button_details_error": button_details_error', harness)
        self.assertIn('"fresh_client_tree_error": fresh_tree_error', harness)
        self.assertIn("startup-timeout-fresh-client-accessibility.json", harness)
        self.assertIn("startup-timeout-accessibility-details.json", harness)
        self.assertIn("startup-timeout-diagnostics.json", harness)
        self.assertIn("startup-timeout.png", harness)
        self.assertIn("last_accessible_labels", harness)
        helper = (ROOT / "scripts/aerynos/guest_ui.py").read_text(encoding="utf-8")
        self.assertIn("def diagnostic_node(node, tree_index=None):", helper)
        self.assertIn("if command == 'dump-buttons':", helper)
        self.assertIn("buttons = [(index, node) for index, node in enumerate(nodes) if node.get_role_name() == 'push button']", helper)
        self.assertIn("'tree_index': tree_index", helper)
        self.assertIn("enumerate(nodes)", helper)
        for field in ("description", "actions", "states", "bounds", "parents"):
            self.assertIn(f"'{field}':", helper)

    def test_protected_field_readback_waits_for_slow_accessibility(self):
        session = linux_desktop_interactive_qa.DesktopUiSession.__new__(linux_desktop_interactive_qa.DesktopUiSession)
        session.events = []
        session.click = Mock()
        session.key = lambda _value: None
        session.type_text = lambda _value: None
        values = iter((0, len("maestro")))
        session.request = lambda _action, _label: next(values)
        with patch.object(linux_desktop_interactive_qa.time, "sleep", return_value=None):
            session.fill_secret("Password", "maestro")
        session.click.assert_called_once_with("Password")
        self.assertEqual(
            session.events,
            [{"action": "fill-protected-field", "control": "Password", "characters": 7}],
        )
        self.assertNotIn("maestro", str(session.events))

    def test_failed_interaction_captures_the_last_screen(self):
        harness = (ROOT / "scripts/qa/linux_desktop_interactive_qa.py").read_text(encoding="utf-8")
        self.assertIn('session.capture("failure")', harness)
        self.assertIn('"failure-capture-error.txt"', harness)


if __name__ == "__main__":
    unittest.main()
