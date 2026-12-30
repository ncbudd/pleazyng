"""Exercise two browser players against an isolated Open Watch Party fixture.

Run python3 browser/test_rooms.py PATH_TO_SITE PATH_TO_KIT after building
the browser player. Requires Python Playwright with Chromium and FFmpeg.
"""
import functools
import http.server
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time


def now():
    return int(time.monotonic() * 1000)


class Relay:
    def __init__(self):
        self.clients = {}
        self.controls = []
        self.media = None
        self.room = dict(code="23A456", rev=1, epoch=0, phase="idle", rate=1, locked=False,
                         control="host", waitingOn=[], positionMs=0, atMs=now(), participants=[])

    def update(self):
        self.room["rev"] += 1
        for ws in self.clients.values():
            ws.send(json.dumps(dict(self.room, type="room", media=self.media)))

    def connect(self, ws):
        assert ws.url == "wss://na.relay.openwatch.party/v1/ws"

        def receive(raw):
            msg = json.loads(raw)
            kind = msg["type"]
            assert "://" not in raw and "blob:" not in raw
            if kind == "ping":
                ws.send(json.dumps(dict(type="pong", id=msg["id"], serverTime=now())))
            elif kind in ("create", "join"):
                peer = msg["name"]
                assert (kind == "create") == (peer == "Owner")
                if kind == "join":
                    assert msg["code"] == "23A456"
                self.clients[peer] = ws
                self.room["participants"].append(dict(peerId=peer, name=peer, player="idle",
                                                      connected=True, host=peer == "Owner"))
                ws.send(json.dumps(dict(type="joined", room=self.room, media=self.media, code="23A456",
                                        you=dict(peerId=peer, token="a"*43), serverTime=now())))
                self.update()
            elif kind == "setMedia":
                assert self.clients["Owner"] is ws
                self.media = msg["media"]
                assert set(self.media) == {"title", "durationMs", "kind"} and self.media["title"] == "Pulse"
                self.room.update(phase="paused", epoch=1, positionMs=msg["positionMs"], atMs=now())
                self.update()
            elif kind in ("play", "pause", "seek"):
                assert self.clients["Owner"] is ws
                if kind != "seek":
                    self.room["phase"] = "playing" if kind == "play" else "paused"
                self.room.update(positionMs=msg.get("positionMs", self.room["positionMs"]), atMs=now())
                self.controls.append(kind)
                self.update()
            else:
                assert kind in ("status", "leave")

        ws.on_message(receive)


def until(page, predicate):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        if page.evaluate(predicate):
            return
        page.wait_for_timeout(50)
    raise AssertionError((predicate, page.locator("#room-status").text_content()))


def exercise(browser, site, clip):
    relay = Relay()
    pages = []
    errors = []
    for name in ["Owner", "Viewer"]:
        page = browser.new_page()
        pages.append(page)
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.set_default_timeout(8000)
        page.route_web_socket("**/*", relay.connect)
        page.goto(site)
        page.set_input_files("#local-file", clip)
        until(page, "document.querySelector('video').currentTime > 0.05")
        if name == "Owner":
            page.get_by_text("Multiview", exact=True).click()
            for _ in range(3):
                page.set_input_files("#panes-file", clip)
            until(page, "document.querySelectorAll('video').length === 4 && "
                        "Array.from(document.querySelectorAll('video')).every(v => v.currentTime > 0.05)")
            assert page.locator("#panes-file").is_disabled()
            page.select_option("#panes-list", "2")
            page.click("#panes-audio")
            assert page.locator("video").evaluate_all("vs => vs.map(v => v.muted)") == [True, True, False, True]
            page.click("#panes-remove")
            assert page.locator("video").evaluate_all("vs => vs.map(v => v.muted)") == [False, True, True]
            page.click("#panes-clear")
            assert page.locator("video").count() == 1
            page.get_by_text("Multiview", exact=True).click()
            print("Four videos, audio selection, removal and cleanup passed")
        page.get_by_text("Watch Together", exact=True).click()
        page.fill("#room-name", name)
        page.fill("#room-title", "Pulse")
        if name == "Viewer":
            page.fill("#room-code", "23a-456")
        page.get_by_text("Host or join", exact=True).click()
        until(page, "document.querySelector('#room-status').textContent.includes('23A456')")
    owner, viewer = pages
    until(owner, "document.querySelector('#room-status').textContent.includes('2 connected')")
    owner.click("#toggle")
    until(viewer, "!document.querySelector('video').paused")
    owner.click("#toggle")
    until(viewer, "document.querySelector('video').paused")
    owner.locator("video").evaluate("v => { v.currentTime = 6; }")
    until(viewer, "Math.abs(document.querySelector('video').currentTime - 6) < 0.2")
    assert relay.controls == ["play", "pause", "seek"], relay.controls
    for page in pages:
        page.click("#room-leave")
        assert not page.locator("#room-leave").is_visible()
        page.close()
    assert not errors, errors
    print("Two-browser host, join, play, pause, seek and leave passed")


def main(site, kit):
    from playwright.sync_api import sync_playwright
    static = functools.partial(http.server.SimpleHTTPRequestHandler, directory=site)
    with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(("127.0.0.1", 0), static) as server:
        # Chromium builds may lack the H.264 decoder. Use a local WebM test copy.
        clip = Path(tmp) / "clip.webm"
        subprocess.run(["ffmpeg", "-v", "error", "-i", Path(kit)/"media/sync.mp4", "-an", "-vf", "scale=320:-2",
                        "-c:v", "libvpx", "-deadline", "realtime", clip], check=True)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as p:
                browser = p.chromium.launch(executable_path=os.environ.get("CHROME"),
                                            args=["--autoplay-policy=no-user-gesture-required"])
                exercise(browser, f"http://127.0.0.1:{server.server_port}/", clip)
                browser.close()
        finally:
            server.shutdown()


if __name__ == "__main__":
    main(*sys.argv[1:])
