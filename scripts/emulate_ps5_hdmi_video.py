#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Replay 24 emulator readbacks into the real movie controller and a private virtual serial port."""
import argparse
import json
import os
from pathlib import Path
import pty
import select
import subprocess
import sys
import tempfile
import threading
import time

from ps5_hdmi_capture import PREFIX_BYTES, TOGGLES, require

SIZE = PREFIX_BYTES + 3840 * 3
ORIGINAL = bytes(32).hex(":")
DOLBY = (bytes.fromhex("81011b4b46d00002") + bytes(24)).hex(":")


def replay(path):
    require(path.stat().st_size == SIZE * 24, "Expected 24 five-row UHD readbacks")
    movie = path.read_bytes()
    data = dict.fromkeys(TOGGLES, "off")
    data.update(ver="Vertex fw 1.13", vsistr=ORIGINAL)
    writes = []
    master, slave = pty.openpty()
    try:
        with tempfile.TemporaryDirectory() as tmp:
            command = [sys.executable, "-B", str(Path(__file__).with_name("ps5_hdmi_capture.py").resolve()),
                       "--run-video", "--sample-rows", "--port", os.ttyname(slave),
                       "--avi", "82020de600200861000000000000000000"]
            with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, cwd=tmp) as child:
                def feed():
                    # Hold the final picture for serial round trips, then cut
                    # back to a blank menu. The override must auto-restore.
                    try:
                        for index in range(96):
                            pos = min(index, 23) * SIZE
                            child.stdin.write(movie[pos:pos+SIZE])
                            child.stdin.flush()
                            time.sleep(1 / 24)
                        child.stdin.write(bytes(SIZE))
                        child.stdin.flush()
                    except BrokenPipeError:
                        pass
                    finally:
                        try:
                            child.stdin.close()
                        except BrokenPipeError:
                            pass
                worker = threading.Thread(target=feed, daemon=True)
                worker.start()
                deadline = time.monotonic() + 20
                packet = b""
                try:
                    while child.poll() is None:
                        require(time.monotonic() < deadline, "Emulation timed out")
                        if not select.select([master], [], [], 0.1)[0]:
                            continue
                        packet += os.read(master, 1024)
                        while b"\r" in packet:
                            line, packet = packet.split(b"\r", 1)
                            verb, key, *args = line.decode("ascii").split()
                            if verb == "#get":
                                os.write(master, f"{key} {data[key]}\r\n".encode("ascii"))
                            else:
                                require(verb == "#set" and key in ("vsistr", "vsicustom") and len(args) == 1,
                                        "Unexpected serial command")
                                data[key] = args[0]
                                writes.append((key, args[0]))
                                os.write(master, b"OK\r\n")
                finally:
                    if child.poll() is None:
                        child.kill()
                        child.wait()
                    worker.join(2)
                errors = child.stderr.read().decode()
                require(child.returncode == 2 and "Lost the packed Dolby picture" in errors, errors)
                require(writes == [("vsistr", DOLBY), ("vsicustom", "on"), ("vsicustom", "off"),
                                   ("vsistr", ORIGINAL)], "Incorrect override or restoration")
                require(not (Path(tmp) / "ps5-vsi-recovery.json").exists(), "Recovery file still present")
    finally:
        os.close(master)
        os.close(slave)
    return {"mode": "virtual serial port", "readbacks": 24, "lossRestored": True,
            "hardwareVerified": False, "consoleVsifSubmitted": False}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rows", type=Path)
    print(json.dumps(replay(parser.parse_args().rows)))
