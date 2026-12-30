#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the fixed-pattern controller and serial protocol without HDMI hardware."""
import hashlib
import io
import json
import os
from pathlib import Path
import pty
import select
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
import zlib

import ps5_hdmi_capture as bench
from check_hdmi_capture import hdmi14

SAVED = bytes(32).hex(":")
STATE = {"model": "vertex fw 1.13", "original": SAVED}


class Model:
    def __init__(self):
        self.values = dict.fromkeys(bench.TOGGLES, "off")
        self.values.update(ver=STATE["model"], vsistr=SAVED)
        self.writes = []
        self.lost = False

    def get(self, key):
        return self.values[key]

    def change(self, key, value):
        if self.lost:
            raise OSError("Disconnected")
        self.writes.append((key, value))
        self.values[key] = value


class BenchTest(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.path = Path(self.folder.name) / "state.json"
        self.unit = Model()
        self.now = 0

    def picture(self, end):
        self.assertGreater(end, self.now)
        self.now += 0.25
        return bench.FIRST if self.now == 0.25 else bench.STEADY

    def run_bars(self, read=None, unit=None):
        unit = unit or self.unit
        return bench.run(unit, bench.snapshot(unit), self.path, read or self.picture, lambda: self.now)

    def test_reference(self):
        self.assertEqual(bench.avi_vic(bytes.fromhex("82020de600200861000000000000000000")), 97)
        for offset in (0, 2, 4, 5, 6, 7, 8):
            bad = bytearray.fromhex("82020de600200861000000000000000000")
            bad[offset] ^= {4: 32, 5: 128, 6: 4, 7: 4}.get(offset, 1)
            bad[3] = (bad[3] - sum(bad)) % 256
            with self.assertRaises(ValueError):
                bench.avi_vic(bad)
        for n in (31, 32):
            packet = bytes.fromhex(bench.packet_string(bytes(n).hex(":")).replace(":", ""))
            self.assertEqual(len(packet), n)
            self.assertEqual(packet[:31], bench.VSIF)
            self.assertEqual(sum(packet) % 256, 0)
            self.assertEqual(packet[2] + 4, 31)

    def test_complete(self):
        self.assertEqual(self.run_bars(), 24)
        self.assertEqual(self.unit.writes, [
            ("vsistr", bench.packet_string(SAVED)), ("vsicustom", "on"),
            ("vsicustom", "off"), ("vsistr", SAVED)])
        self.assertFalse(self.path.exists())

    def test_capture_and_console_report(self):
        reset, held, damaged = b"abc", b"xyz", b"xyw"
        with patch.multiple(bench, SIZE=len(reset), FIRST=hashlib.sha256(reset).hexdigest(),
                            STEADY=hashlib.sha256(held).hexdigest()):
            for bad in (b"", reset, damaged, held + b"x", held + reset, reset + damaged + held):
                with self.assertRaises(ValueError):
                    bench.inspect_rgb(io.BytesIO(bad))
            steady_only = bench.inspect_rgb(io.BytesIO(held))
            capture = bench.inspect_rgb(io.BytesIO(damaged + reset * 2 + held * 7 + damaged))
        self.assertEqual((capture["firstMatch"], capture["lastMatch"], capture["outside"]), (1, 9, 2))
        report = dict(schema=1, dvBarsStatus="Timer ended", dvBarsVic=97, dvBarsRetired=6,
                      dvBarsInitialCrc32=zlib.crc32(reset), dvBarsSteadyCrc32=zlib.crc32(held),
                      dvBarsConsoleVsif=False)
        self.assertEqual(bench.check_report(report, capture)["retiredFlips"], 6)
        for field, bad in dict(schema=True, dvBarsStatus="Interrupted", dvBarsVic=16, dvBarsRetired=1,
                               dvBarsInitialCrc32=0, dvBarsSteadyCrc32=0, dvBarsConsoleVsif=True).items():
            with self.assertRaises(ValueError):
                bench.check_report({**report, field: bad}, capture)
        for bad in (steady_only, dict(capture, vic=93)):
            with self.assertRaises(ValueError):
                bench.check_report(report, bad)

    def test_onboard_requires_retirement_restore_and_matching_hdmi(self):
        for vic in (93, 95, 96, 97):
            for legacy in (True, False):
                avi = bytearray.fromhex("82020de600200861000000000000000000")
                avi[7] = 0 if legacy and vic < 96 else vic
                avi[3] = (avi[3] - sum(avi)) % 256
                packet = hdmi14(vic) if legacy else bench.VSIF
                self.assertEqual(bench.avi_vic(avi, packet), vic)
                with self.assertRaises(ValueError):
                    bench.avi_vic(avi, packet[:-1])
                capture = dict(vic=vic, hdmi14b=legacy, sampledPacketsMatch=True, initialCrc32=1, steadyCrc32=2)
                report = dict(schema=1, dvBarsRoute="onboard", dvBarsConsoleVsif=True, dvControllerBound=True,
                              dvBarsStatus="Timer ended", dvBarsRetired=3, dvBarsVic=vic, dvBarsHdmi14b=legacy,
                              dvBarsRevealed=True, dvBarsRestored=True, dvBarsInitialCrc32=1, dvBarsSteadyCrc32=2,
                              dvBarsRequests=5, dvBarsReplies=5, dvBarsError="None")
                self.assertTrue(bench.check_report(report, capture)["consoleVsifSubmitted"])
                for key, value in dict(dvBarsRoute="rehearsal", dvBarsHdmi14b=not legacy, dvBarsReplies=4,
                                       dvBarsRestored=False, dvBarsRevealed=False, dvControllerBound=False,
                                       dvBarsError="Timeout", simulated=True).items():
                    with self.assertRaises(ValueError):
                        bench.check_report({**report, key: value}, capture)
                with self.assertRaises(ValueError):
                    bench.check_report(report, dict(capture, sampledPacketsMatch=False))

    def test_no_overwrite(self):
        for key in bench.TOGGLES:
            self.unit.values[key] = "on"
            with self.assertRaises(ValueError):
                self.run_bars()
            self.unit.values[key] = "off"
        self.path.write_text("pending recovery")
        with self.assertRaises(FileExistsError):
            self.run_bars()
        self.assertFalse(self.unit.writes)

    def test_display_held_and_configuration_race(self):
        def held(end):
            self.picture(end)
            return bench.FIRST if self.now <= 0.75 else bench.STEADY

        self.assertEqual(self.run_bars(held), 24)
        self.unit.writes.clear()
        for key in (*bench.TOGGLES, "ver", "vsistr"):
            self.now = 0
            self.unit = Model()

            def changed(end):
                frame = self.picture(end)
                self.unit.values[key] = "on"
                return frame

            with self.assertRaises(ValueError):
                self.run_bars(changed)
            self.assertFalse(self.unit.writes)
        self.now = 0
        self.unit = Model()

        def stalled(end):
            self.picture(end)
            return bench.FIRST

        with self.assertRaises(ValueError):
            self.run_bars(stalled)
        self.assertFalse(self.unit.writes)

    def test_reject_wrong_signal(self):
        for where in (1, 2, 3, 4, 5):
            self.unit = Model()
            self.now = 0

            def read(end):
                value = self.picture(end)
                return "bad" if self.now == (where + 1) / 4 else value

            with self.assertRaises(ValueError):
                self.run_bars(read)
            if where < 4:
                self.assertFalse(self.unit.writes)
            if where == 4:
                self.assertNotIn(("vsicustom", "on"), self.unit.writes)
            self.assertEqual(bench.snapshot(self.unit), STATE)
            self.assertFalse(self.path.exists())

    def test_timed_out_enable(self):
        def timeout(key, value):
            Model.change(self.unit, key, value)
            if value == "on":
                raise TimeoutError

        self.unit.change = timeout
        with self.assertRaises(TimeoutError):
            self.run_bars()
        self.assertEqual(bench.snapshot(self.unit), STATE)
        self.assertFalse(self.path.exists())

    def test_unplug_and_recover(self):
        def lost(end):
            if self.unit.get("vsicustom") == "on":
                self.unit.lost = True
                raise TimeoutError
            return self.picture(end)

        with self.assertRaises(OSError):
            self.run_bars(lost)
        self.assertEqual(json.loads(self.path.read_text()), STATE)
        self.unit.lost = False
        self.unit.values["ver"] = "integral 2"
        with self.assertRaises(ValueError):
            bench.recover(self.unit, self.path)
        self.unit.values["ver"] = STATE["model"]
        bench.recover(self.unit, self.path)
        self.assertEqual(bench.snapshot(self.unit), STATE)
        self.assertFalse(self.path.exists())

    def test_serial_protocol(self):
        for raw in (b"#get vsicustom", b"#set vsicustom off", b"on\roff", b"off?", b""):
            with self.assertRaises(ValueError):
                bench.parse_reply("vsicustom", raw)
        for raw in (b"Vertex 2 fw 1.13", b"Unknown Vertex", b"Vertex-2", b"Integral"):
            with self.assertRaises(ValueError):
                bench.parse_reply("ver", raw)
        self.assertEqual(bench.parse_reply("ver", b"VER HDfury Integral2 fw 1"), "hdfury integral2 fw 1")
        master, slave = pty.openpty()
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        stop = threading.Event()

        def serve():
            data = b""
            while not stop.is_set():
                if not select.select([master], [], [], 0.1)[0]:
                    continue
                data += os.read(master, 512)
                while b"\r" in data:
                    line, data = data.split(b"\r", 1)
                    command, key, *args = line.decode().split()
                    if command == "#get":
                        response = f"{key} {self.unit.get(key)}\r\n".encode()
                        os.write(master, response[:4])
                        time.sleep(0.005)
                        os.write(master, response[4:])
                    elif command == "#set":
                        self.unit.change(key, args[0])
                        os.write(master, b"OK\r\n")

        thread = threading.Thread(target=serve)
        thread.start()
        try:
            with bench.connect(os.ttyname(slave)) as unit:
                self.assertEqual(self.run_bars(unit=unit), 24)
                self.assertEqual(bench.snapshot(unit), STATE)
        finally:
            stop.set()
            thread.join(2)
        self.assertEqual(len(self.unit.writes), 4)

    def test_video_acquisition(self):
        guard = bench.VideoGuard()
        guard.observe(None)
        guard.observe((1, 0, b"00"))
        guard.observe((2, 1, b"0\1"))
        self.assertEqual(guard.frames, 0)
        guard.observe((3, 0, b"0\1"))
        guard.observe((3, 0, b"0\1"))
        guard.observe((4, 1, b"0\0"))
        self.assertEqual(guard.changes, 2)  # The fixed bars never arm video.
        guard.observe((5, 1, b"0\0"))
        self.assertEqual(guard.wait(), 4)
        for n in range(2, 35):
            guard.observe((n+4, n & 15, bytes([0, 0, n])))
        for invalid in (None, (45, 2, b"0\0"), (46, 4, bytes([0, 0, 34]))):
            with self.assertRaises(ValueError):
                guard.observe(invalid)

    def test_inflight_picture_cannot_enable_override(self):
        # A read across the serial acknowledgement still sees the old input.
        programming = threading.Event()
        reading = threading.Event()
        acknowledged = threading.Event()
        change = self.unit.change

        def program(key, value):
            change(key, value)
            if key == "vsistr" and value != SAVED:
                programming.set()
                self.assertTrue(reading.wait(1))
                acknowledged.set()

        def picture(end):
            if acknowledged.is_set():
                time.sleep(0.025)
                return None
            if programming.is_set():
                reading.set()
                self.assertTrue(acknowledged.wait(1))
            time.sleep(0.003)
            return time.monotonic_ns(), 0, b"0\1"

        with patch.object(self.unit, "change", program):
            with self.assertRaisesRegex(ValueError, "Lost"):
                bench.run_video(self.unit, STATE, self.path, picture)
        self.assertNotIn(("vsicustom", "on"), self.unit.writes)
        self.assertEqual(bench.snapshot(self.unit), STATE)
        self.assertFalse(self.path.exists())

    def test_video_restores_on_loss(self):
        for fail in ("before", "during", "after"):
            unit = Model()
            def picture(end):
                time.sleep(0.005)
                if fail == "before" or fail == "during" and unit.writes or unit.get("vsicustom") == "on":
                    return None
                return time.monotonic_ns(), 0, b"0\1"
            if fail == "before":
                with self.assertRaises(TimeoutError):
                    bench.run_video(unit, STATE, self.path, lambda _: self.timeout())
            else:
                with self.assertRaisesRegex(ValueError, "Lost"):
                    bench.run_video(unit, STATE, self.path, picture)
            self.assertEqual(("vsicustom", "on") in unit.writes, fail == "after")
            self.assertEqual(bench.snapshot(unit), STATE)
            self.assertFalse(self.path.exists())

    @staticmethod
    def timeout():
        raise TimeoutError("No capture")

    def test_lost_capture(self):
        rd, wr = os.pipe()
        try:
            with self.assertRaises(TimeoutError):
                bench.live_frame(rd, time.monotonic() + 0.01)
            os.write(wr, b"truncated")
            os.close(wr)
            wr = None
            with self.assertRaises(ValueError):
                bench.live_frame(rd, time.monotonic() + 1)
        finally:
            os.close(rd)
            if wr is not None:
                os.close(wr)


if __name__ == "__main__":
    unittest.main()
