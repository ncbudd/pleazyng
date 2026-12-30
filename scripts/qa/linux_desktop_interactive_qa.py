#!/usr/bin/env python3
"""Exercise the current Linux desktop app through its native accessibility tree."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[2]
GUEST_UI = ROOT / "scripts/aerynos/guest_ui.py"


class DesktopUiSession:
    def __init__(self, app: Path, url: str, evidence: Path) -> None:
        self.app_path = app.resolve()
        self.url = url
        self.evidence = evidence.resolve()
        self.evidence.mkdir(parents=True, exist_ok=True)
        self.events: list[dict[str, object]] = []
        self.findings: list[dict[str, object]] = []
        self.temp_root = Path(tempfile.mkdtemp(prefix="pleazyng-linux-ui-"))
        self.runtime = self.temp_root / "runtime"
        self.runtime.mkdir(mode=0o700)
        self.app_log = (self.evidence / "app.log").open("w", encoding="utf-8")
        self.ui_log = (self.evidence / "accessibility.log").open("w", encoding="utf-8")
        self.environment = dict(os.environ)
        self.environment.update(
            XDG_RUNTIME_DIR=str(self.runtime),
            XDG_DATA_HOME=str(self.temp_root / "data"),
            XDG_CONFIG_HOME=str(self.temp_root / "config"),
            XDG_CACHE_HOME=str(self.temp_root / "cache"),
            GTK_A11Y="always",
            GDK_BACKEND="x11",
        )
        for key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            Path(self.environment[key]).mkdir(parents=True, exist_ok=True)
        self.service: subprocess.Popen[str] | None = None
        self.process: subprocess.Popen[str] | None = None
        self.last_nodes: list[dict[str, object]] = []
        self.last_accessibility_error: str | None = None

    def start(self) -> None:
        self._start_accessibility_service()
        self.process = subprocess.Popen(
            (str(self.app_path),),
            cwd=self.app_path.parent,
            env=self.environment,
            stdout=self.app_log,
            stderr=subprocess.STDOUT,
            text=True,
        )
        first_run_choice = self.wait_any(
            ("Start fresh", "Connect to Jellyfin", "Sign in with Plex", "Plex"), timeout=60
        )
        if first_run_choice == "Start fresh":
            # The isolated profile has no existing database to import. Make
            # the app's explicit fresh-profile choice before server onboarding.
            self.click("Start fresh")
        self.wait_any(("Connect to Jellyfin", "Sign in with Plex", "Plex"), timeout=90)
        self.capture("fresh-onboarding")

    def _start_accessibility_service(self) -> None:
        self.service = subprocess.Popen(
            (sys.executable, str(GUEST_UI), "serve"),
            env=self.environment,
            stdout=self.ui_log,
            stderr=subprocess.STDOUT,
            text=True,
        )

    def _restart_accessibility_service(self) -> None:
        service = self.service
        if service is not None and service.poll() is None:
            service.terminate()
            try:
                service.wait(timeout=5)
            except subprocess.TimeoutExpired:
                service.kill()
                service.wait(timeout=5)
        self.events.append(
            {"action": "restart", "component": "AT-SPI service", "reason": "accessibility dump timed out"}
        )
        self._start_accessibility_service()

    def request(self, action: str, *arguments: str) -> object:
        if self.service is not None and self.service.poll() is not None:
            raise RuntimeError("Linux accessibility service exited; see accessibility.log")
        for attempt in range(2):
            try:
                result = subprocess.run(
                    (sys.executable, str(GUEST_UI), "request", action, *arguments),
                    cwd=ROOT,
                    env=self.environment,
                    check=True,
                    capture_output=True,
                    text=True,
                    timeout=40,
                )
                return json.loads(result.stdout)
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                detail = str(getattr(error, "stderr", "") or error).lower()
                if action != "dump" or attempt > 0 or "timed out" not in detail:
                    raise
                # A stale AT-SPI client can stop replying while the live Flutter
                # tree changes during navigation. Reconnect once for this
                # read-only tree query; never replay clicks or text entry.
                self._restart_accessibility_service()
        raise RuntimeError("Linux accessibility dump retry exhausted")

    def nodes(self) -> list[dict[str, object]]:
        result = self.request("dump")
        if not isinstance(result, list):
            raise RuntimeError("Linux accessibility service returned a malformed tree")
        self.last_nodes = result
        return result

    @staticmethod
    def labels(nodes: list[dict[str, object]]) -> set[str]:
        return {
            line.strip()
            for node in nodes
            for line in str(node.get("name") or "").splitlines()
            if line.strip()
        }

    def visible_labels(self) -> set[str] | None:
        try:
            self.last_accessibility_error = None
            nodes = self.request("dump-visible")
            if not isinstance(nodes, list):
                raise RuntimeError("Linux accessibility service returned a malformed visible tree")
            self.last_nodes = nodes
            return self.labels(nodes)
        except subprocess.CalledProcessError as error:
            detail = (error.stderr or "").strip()
            self.last_accessibility_error = f"accessibility dump exited {error.returncode}: {detail[-1000:]}"
        except subprocess.TimeoutExpired as error:
            self.last_accessibility_error = f"accessibility dump exceeded {error.timeout} seconds"
        return None

    def wait_until_visible(self, label: str, timeout: float = 45) -> bool:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.process is not None and self.process.poll() is not None:
                raise RuntimeError(f"Pleazyng exited with status {self.process.returncode} while waiting for {label}")
            visible = self.visible_labels()
            if visible is not None and label in visible:
                return True
            time.sleep(0.25)
        return False

    def wait_until_hidden(self, label: str, timeout: float = 10) -> bool:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.process is not None and self.process.poll() is not None:
                raise RuntimeError(f"Pleazyng exited with status {self.process.returncode} while hiding {label}")
            visible = self.visible_labels()
            if visible is not None and label not in visible:
                return True
            time.sleep(0.25)
        return False

    def wait(self, label: str, timeout: float = 45) -> None:
        if self.wait_until_visible(label, timeout):
            return
        self._capture_startup_timeout((label,))
        raise TimeoutError(
            f"Pleazyng did not expose the expected control: {label}; "
            f"last_accessibility_error={self.last_accessibility_error}"
        )

    def wait_any(self, labels: tuple[str, ...], timeout: float = 45) -> str:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.process is not None and self.process.poll() is not None:
                raise RuntimeError(f"Pleazyng exited with status {self.process.returncode}")
            visible = self.visible_labels()
            if visible is None:
                time.sleep(0.25)
                continue
            for label in labels:
                if label in visible:
                    return label
            time.sleep(0.25)
        self._capture_startup_timeout(labels)
        visible = sorted(self.labels(self.last_nodes))
        app_status = None if self.process is None else self.process.poll()
        service_status = None if self.service is None else self.service.poll()
        raise TimeoutError(
            "Pleazyng did not expose any expected control: "
            + ", ".join(labels)
            + f"; app_exit={app_status}; accessibility_service_exit={service_status}; "
            + f"last_accessible_labels={json.dumps(visible[:80], ensure_ascii=False)}"
        )

    def _capture_startup_timeout(self, expected: tuple[str, ...]) -> None:
        tree_path = self.evidence / "startup-timeout-accessibility.json"
        tree_path.write_text(json.dumps(self.last_nodes, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        button_details_path = self.evidence / "startup-timeout-button-details.json"
        button_details_error = None
        try:
            button_details = self.request("dump-buttons")
            if not isinstance(button_details, list):
                raise RuntimeError("AT-SPI button diagnostic dump returned a malformed tree")
            button_details_path.write_text(
                json.dumps(button_details, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
            )
        except (RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
            button_details_error = str(error)
        fresh_tree_path = self.evidence / "startup-timeout-fresh-client-accessibility.json"
        fresh_tree_error = None
        try:
            fresh_dump = subprocess.run(
                (sys.executable, str(GUEST_UI), "dump"),
                env=self.environment,
                check=True,
                capture_output=True,
                text=True,
                timeout=30,
            )
            fresh_nodes = json.loads(fresh_dump.stdout)
            if not isinstance(fresh_nodes, list):
                raise RuntimeError("Fresh AT-SPI client returned a malformed tree")
            fresh_tree_path.write_text(
                json.dumps(fresh_nodes, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
            )
        except (OSError, RuntimeError, json.JSONDecodeError, subprocess.SubprocessError) as error:
            fresh_tree_error = str(error)
        detailed_tree_path = self.evidence / "startup-timeout-accessibility-details.json"
        detailed_tree_error = None
        try:
            detailed_nodes = self.request("dump-diagnostics")
            if not isinstance(detailed_nodes, list):
                raise RuntimeError("AT-SPI diagnostic dump returned a malformed tree")
            detailed_tree_path.write_text(
                json.dumps(detailed_nodes, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
            )
        except (RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
            detailed_tree_error = str(error)
        screenshot_path = self.evidence / "startup-timeout.png"
        screenshot_error = None
        try:
            subprocess.run(
                ("import", "-window", "root", str(screenshot_path)),
                env=self.environment,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=30,
            )
        except (OSError, subprocess.SubprocessError) as error:
            screenshot_error = str(error)
        self.app_log.flush()
        self.ui_log.flush()
        diagnostic = {
            "expected_controls": list(expected),
            "app_exit": None if self.process is None else self.process.poll(),
            "accessibility_service_exit": None if self.service is None else self.service.poll(),
            "last_accessible_labels": sorted(self.labels(self.last_nodes)),
            "tree_file": tree_path.name,
            "button_details_file": button_details_path.name if button_details_path.is_file() else None,
            "button_details_error": button_details_error,
            "fresh_client_tree_file": fresh_tree_path.name if fresh_tree_path.is_file() else None,
            "fresh_client_tree_error": fresh_tree_error,
            "detailed_tree_file": detailed_tree_path.name if detailed_tree_path.is_file() else None,
            "detailed_tree_error": detailed_tree_error,
            "screenshot_file": screenshot_path.name if screenshot_path.is_file() else None,
            "screenshot_error": screenshot_error,
            "last_accessibility_error": self.last_accessibility_error,
            "app_log_tail": Path(self.app_log.name).read_text(encoding="utf-8", errors="replace")[-8000:],
            "accessibility_log_tail": Path(self.ui_log.name).read_text(encoding="utf-8", errors="replace")[-4000:],
        }
        (self.evidence / "startup-timeout-diagnostics.json").write_text(
            json.dumps(diagnostic, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )

    def click(
        self,
        label: str,
        *,
        fallback_role: str | None = None,
        form_anchors: tuple[str, ...] = (),
    ) -> None:
        try:
            self.request("click-visible", label)
        except subprocess.CalledProcessError:
            bounds_command = "bounds-visible"
            if fallback_role is not None:
                visible = self.visible_labels()
                if visible is None or not set(form_anchors).issubset(visible):
                    raise RuntimeError(f"Linux form field lacks its visible form anchors: {label}")
                same_name = [
                    node for node in self.nodes()
                    if str(node.get("name") or "").split("\n", 1)[0] == label
                ]
                if len(same_name) != 1 or same_name[0].get("role") != fallback_role:
                    raise RuntimeError(f"Linux form field is not unique with role {fallback_role}: {label}")
                bounds_command = "bounds"
            bounds = self.request(bounds_command, label)
            if not isinstance(bounds, dict) or bounds.get("width", 0) <= 0 or bounds.get("height", 0) <= 0:
                raise RuntimeError(f"Linux accessibility control has no clickable bounds: {label}")
            x = int(bounds["x"] + bounds["width"] / 2)
            y = int(bounds["y"] + bounds["height"] / 2)
            subprocess.run(
                ("xdotool", "mousemove", "--sync", str(x), str(y), "click", "1"),
                env=self.environment,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=10,
            )
            method = (
                "AT-SPI form-field bounds"
                if bounds_command == "bounds"
                else "accessible-bounds pointer fallback"
            )
            self.events.append(
                {"action": "click", "control": label, "method": method}
            )
        else:
            self.events.append({"action": "click", "control": label, "method": "AT-SPI action"})

    def key(self, value: str) -> None:
        subprocess.run(
            ("xdotool", "key", "--clearmodifiers", value),
            env=self.environment,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=10,
        )
        self.events.append({"action": "key", "key": value})

    def hover(self, x: int, y: int) -> None:
        subprocess.run(
            ("xdotool", "mousemove", "--sync", str(x), str(y)),
            env=self.environment,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=10,
        )
        self.events.append({"action": "hover", "position": {"x": x, "y": y}})

    def pointer_click(self, x: int, y: int, *, purpose: str) -> None:
        subprocess.run(
            # `--sync` waits for a pointer-motion event. When the preceding
            # hover already placed the pointer here, xdotool can wait until
            # timeout even though the requested coordinates are correct.
            ("xdotool", "mousemove", str(x), str(y), "click", "1"),
            env=self.environment,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=10,
        )
        self.events.append(
            {"action": "click", "purpose": purpose, "position": {"x": x, "y": y}, "method": "pointer"}
        )

    def type_text(self, value: str) -> None:
        subprocess.run(
            ("xdotool", "type", "--clearmodifiers", "--delay", "35", value),
            env=self.environment,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=20,
        )

    def fill(self, label: str, value: str) -> None:
        self.click(label)
        self.key("ctrl+a")
        self.type_text(value)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            try:
                retained = self.request("form-text", label) == value
            except (RuntimeError, subprocess.CalledProcessError):
                # The shared guest helper deliberately limits text readback to
                # its authored fields, and exits non-zero for an unsupported
                # form-text request. For the server URL and username fields,
                # verify only the character count through AT-SPI.
                retained = self.request("length", label) == len(value)
            if retained:
                self.events.append({"action": "fill", "control": label, "characters": len(value)})
                return
            time.sleep(0.1)
        raise RuntimeError(f"Linux form field did not retain the entered value: {label}")

    def fill_secret(
        self,
        label: str,
        value: str,
        *,
        fallback_role: str | None = None,
        form_anchors: tuple[str, ...] = (),
    ) -> None:
        self.click(label, fallback_role=fallback_role, form_anchors=form_anchors)
        self.key("ctrl+a")
        self.type_text(value)
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if self.request("length", label) == len(value):
                self.events.append({"action": "fill-protected-field", "control": label, "characters": len(value)})
                return
            time.sleep(0.1)
        raise RuntimeError(f"Linux protected field did not retain the entered value: {label}")

    def capture(self, name: str) -> None:
        self.evidence.joinpath(f"{name}.json").write_text(
            json.dumps(self.nodes(), indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        subprocess.run(
            ("import", "-window", "root", str(self.evidence / f"{name}.png")),
            env=self.environment,
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=30,
        )
        self.events.append({"action": "capture", "stage": name})

    def sign_in(self) -> None:
        self.wait("Connect to Jellyfin")
        self.click("Connect to Jellyfin")
        self.wait("Server URLs")
        self.wait("Find server")
        self.capture("jellyfin-server-form")
        self.fill("Server URLs", self.url)
        self.click("Find server")
        self.wait("Maestro Jellyfin", timeout=60)
        self.capture("server-discovery")
        # Jellyfin discovery selects a single reachable server automatically
        # and presents its credentials form. The result row is informational,
        # not an actionable control, on that route.
        if "Username" not in self.labels(self.nodes()):
            self.click("Maestro Jellyfin")
        self.wait("Username")
        self.wait("Sign in")
        self.fill("Username", "maestro")
        self.fill_secret(
            "Password",
            "maestro",
            fallback_role="password text",
            form_anchors=("Username", "Sign in"),
        )
        self.click("Sign in")
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline:
            visible = self.labels(self.nodes())
            if "Allow HTTP" in visible:
                self.click("Allow HTTP")
                break
            if "Recently Added in Maestro Movies" in visible:
                break
            time.sleep(0.25)
        self.wait("Recently Added in Maestro Movies", timeout=60)
        self.capture("signed-in-home")

    def browse_search_and_settings(self) -> None:
        # Use the app's visible navigation and input field so this exercises
        # the same route users take on desktop, without relying on shortcuts
        # that belong to the TV shell.
        # The collapsed desktop rail expands on pointer hover and intentionally
        # keeps its icon rows from receiving clicks until that animation ends.
        # Xvfb can leave the pointer inside the rail after onboarding. Move
        # beyond even its 220px expanded width so this always emits an exit,
        # whether the rail starts collapsed or hovered open.
        self.hover(300, 118)
        # Let the rail's 150ms delayed collapse finish before re-entering. A
        # faster return cancels the timer while _isHovered is still true, so
        # _onHoverEnter treats it as a duplicate and leaves the rail open.
        time.sleep(0.25)
        self.hover(68, 118)
        # Let the 250ms rail expansion animation and its accessibility-tree
        # update finish before AT-SPI starts walking the live Flutter tree.
        time.sleep(0.25)
        search_field = self.open_search()
        self.click(search_field)
        self.fill(search_field, "Maestro Movie")
        self.wait("Maestro Movie")
        self.capture("search-results")
        self.click("Maestro Movie")
        self.wait_any(("Play", "Resume"))
        self.return_from_movie_details('1 result · “Maestro Movie”')
        self.capture("search-results-after-movie-details-back")
        self.open_settings()
        self.click("Video Playback")
        # The Player section is initially scrolled out of view when desktop
        # focus lands on the first interactive playback setting. Audio is the
        # first section that remains visible in the viewport.
        self.wait("Audio")
        self.capture("settings-video-playback")
        self.click("Back")
        self.wait("Appearance")
        self.click("Appearance")
        self.wait("Theme")
        self.capture("settings-appearance")
        self.click("Theme")
        self.wait("System")
        self.click("Dark")
        self.capture("settings-appearance-theme-dark")
        self.click("Back")
        # The Appearance screen includes a Theme settings tile, so waiting for
        # "Theme" here matches the page we're leaving. Wait for the destination
        # heading and its Back action to enter the accessibility tree before
        # activating the second route-level Back button.
        self.wait("Appearance")
        self.wait("Back")
        self.click("Back")
        self.wait("Video Playback")
        # The Settings category list is a top-level screen and has no Back
        # action. Its Downloads row is a settings category, not the queue. Use
        # the Downloads destination in the collapsed navigation rail instead.
        self.pointer_click(68, 470, purpose="open Downloads from the collapsed navigation rail")
        empty_label = self.wait_any(("No downloads yet", "No downloads", "Nothing is downloading"))
        self.capture("downloads-empty")
        self.events.append({"action": "assert-empty-downloads", "control": empty_label})

    def browse_watchlist_controls(self) -> None:
        # More opens the current screen's action sheet. Use the visible
        # bookmark destination in the collapsed rail to open Watchlist.
        self.pointer_click(68, 188, purpose="open Watchlist from the collapsed navigation rail")
        self.wait("Watchlist")
        self.wait("Nothing here yet")
        self.capture("watchlist-empty")

        # Exercise the sort picker with no configured catalog provider. The
        # selection remains useful for the local watchlist and must not depend
        # on a remote account.
        self.click("Sort")
        self.wait("Sort By")
        self.wait("Title")
        self.wait("Release Year")
        self.capture("watchlist-sort-picker")
        self.click("Title")
        if not self.wait_until_hidden("Release Year"):
            raise TimeoutError("Watchlist sort picker did not close after choosing Title")
        self.capture("watchlist-sort-title")
        self.click("Title")
        self.wait("Release Year")
        self.click("Release Year")
        if not self.wait_until_hidden("Title"):
            raise TimeoutError("Watchlist sort picker did not close after choosing Release Year")
        self.capture("watchlist-sort-release-year")

        # Apply a movie-only filter, verify its empty state, then clear it and
        # follow the empty-state action back to Search.
        self.click("All")
        self.wait("Movies")
        self.wait("TV Shows")
        self.capture("watchlist-type-filter-picker")
        self.click("Movies")
        if not self.wait_until_hidden("TV Shows"):
            raise TimeoutError("Watchlist type filter did not close after choosing Movies")
        self.wait("No items match the active filters")
        self.capture("watchlist-filter-movies-empty")
        self.click("Clear")
        self.wait("Nothing here yet")
        if not self.wait_until_hidden("No items match the active filters"):
            raise TimeoutError("Watchlist filter empty state remained after clearing filters")
        self.click("Add to Watchlist")
        self.wait_any(("Search everything", "Recent searches · Edit"))
        self.capture("watchlist-add-opens-search")

    def return_from_movie_details(self, return_label: str) -> None:
        self.capture("movie-details")
        if self.wait_until_visible("Back", timeout=3):
            self.click("Back")
        else:
            # Reuse the tree from the final label poll. Separate AT-SPI
            # subprocesses can see different/transient trees, which made prior
            # button-detail dumps contradict the full tree. Keep one stable
            # snapshot and identify unnamed buttons from that observation.
            snapshot = list(self.last_nodes)
            (self.evidence / "movie-details-atspi-snapshot.json").write_text(
                json.dumps(snapshot, indent=2, ensure_ascii=False) + "\n",
                encoding="utf-8",
            )
            unnamed_buttons = [
                {
                    "tree_index": index,
                    "name": str(node.get("name") or ""),
                    "role": str(node.get("role") or ""),
                }
                for index, node in enumerate(snapshot)
                if str(node.get("role") or "").lower() in ("button", "push button")
                and not str(node.get("name") or "").strip()
            ]
            # Preserve the app-level accessible-name defect while using the
            # visible control to continue qualifying independent destinations.
            # The arrow is at the stable top-left position in this workflow's
            # 1600x1200 Xvfb desktop, as captured in movie-details.png.
            finding = {
                "screen": "movie details",
                "control": "Back",
                "issue": "visible Back control has no accessible name in the AT-SPI tree",
                "position": {"x": 26, "y": 34},
                "unnamed_button_nodes": unnamed_buttons,
            }
            self.findings.append(finding)
            self.events.append({"action": "accessibility-finding", **finding})
            self.capture("movie-details-back-missing-accessibility")
            self.pointer_click(
                26,
                34,
                purpose="return from movie details after recording the unnamed Back control",
            )
        self.wait(return_label)

    def open_settings(self) -> None:
        if self.wait_until_visible("Settings", timeout=2):
            self.click("Settings")
        else:
            # The desktop rail hides labels while collapsed. Its Settings gear
            # remains visible at this fixed Xvfb size even when AT-SPI has no
            # Settings node to activate by name.
            self.pointer_click(68, 674, purpose="open Settings from the collapsed navigation rail")
        self.wait("Video Playback")

    def open_search(self) -> str:
        search_field = "Search everything"
        if self.wait_until_visible("Search", timeout=2):
            self.click("Search")
        else:
            # Some Xvfb window-manager combinations deliver pointer clicks
            # reliably but do not turn the initial hover into the rail's
            # expanded state. Tap the visible Search row. Depending on the
            # current animation state, this either opens Search immediately or
            # expands the rail so its accessible Search control can be clicked.
            self.pointer_click(68, 118, purpose="open or select Search in the collapsed navigation rail")
            if not self.wait_until_visible(search_field, timeout=10):
                self.wait("Search", timeout=10)
                self.click("Search")
        self.wait(search_field)
        return search_field

    def close(self) -> None:
        if self.process is not None and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)
        if self.service is not None and self.service.poll() is None:
            self.service.terminate()
            try:
                self.service.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.service.kill()
                self.service.wait(timeout=5)
        self.app_log.close()
        self.ui_log.close()
        self.evidence.joinpath("interaction-events.json").write_text(
            json.dumps(self.events, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        shutil.rmtree(self.temp_root, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--jellyfin-url", required=True)
    parser.add_argument("--evidence-dir", required=True, type=Path)
    args = parser.parse_args()
    if not args.app.is_file():
        raise FileNotFoundError(f"Linux application binary is missing: {args.app}")
    parsed = urlsplit(args.jellyfin_url)
    if parsed.scheme != "http" or parsed.hostname not in {"127.0.0.1", "localhost"}:
        raise ValueError("The UI fixture must be an HTTP service bound to loopback")

    session = DesktopUiSession(args.app, args.jellyfin_url, args.evidence_dir)
    try:
        session.start()
        session.sign_in()
        session.browse_search_and_settings()
        session.browse_watchlist_controls()
        if session.findings:
            raise AssertionError(
                "Linux UI walkthrough reached its final destinations with unresolved accessibility findings: "
                + json.dumps(session.findings, ensure_ascii=False)
            )
        print(f"Linux desktop UI qualification passed; evidence: {session.evidence}", flush=True)
        return 0
    except Exception as error:
        try:
            session.capture("failure")
        except Exception as capture_error:
            session.evidence.joinpath("failure-capture-error.txt").write_text(
                str(capture_error) + "\n",
                encoding="utf-8",
            )
        raise error
    finally:
        session.close()


if __name__ == "__main__":
    raise SystemExit(main())
