#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check PS5 UHD bars or operate a monitored inline transmitter for packed UHD video."""
import argparse
from contextlib import contextmanager, nullcontext
import hashlib
import json
import os
from pathlib import Path
import re
import select
import signal
import stat
import sys
import time
import threading
import zlib

if __package__:
    from .check_hdmi_capture import PREFIX_BYTES, decode_carrier, legacy_vic
else:
    from check_hdmi_capture import PREFIX_BYTES, decode_carrier, legacy_vic

# Independent renderer readbacks. Each hash covers all active RGB24 bytes,
# including the three embedded metadata copies. No alpha or row padding.
FIRST = "4f37cb2eab235a1cd1cf2dd498d4775aab5ad658b891d3f48a61c80552ce78ef"
STEADY = "5094c38c97ae24ffafe70eb76ba409e73a4ab2509677257ccb0361874f7bc616"
SIZE = 3840 * 2160 * 3
VSIF = bytes.fromhex("81011b4b46d00002") + bytes(23)
TOGGLES = ("vsicustom", "vsidisable", "avicustom", "avidisable", "hdrcustom", "hdrdisable")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def avi_vic(avi, vendor=None):
    require(len(avi) == 17 and avi[0] == 0x82 and avi[1] in (2, 3, 4) and
            avi[2] == 13 and not sum(avi) % 256, "Bad AVI length, header or checksum")
    vic = avi[7]
    if vendor is not None and vendor != VSIF:
        require(len(vendor) == 28, "Invalid Dolby VSIF")
        vic = legacy_vic(avi, vendor)
    require(not avi[4] & 0xe0 and not avi[5] & 0xc0 and avi[6] & 12 == 8 and
            vic in (93, 95, 96, 97) and not avi[8] & 15,
            "Expected full-range RGB, default colorimetry, no repetition and supported UHD timing")
    return vic


def inspect_rgb(src):
    # A half-minute at 60 Hz is nearly 45 GB. Accept a finite stream and
    # keep one active raster even when reading from a pipe.
    buf = bytearray(SIZE)
    first = last = None
    steady = count = 0
    checksums = {}
    while n := src.readinto(buf):
        require(n == SIZE, "Short RGB read")
        i = count
        count += 1
        digest = hashlib.sha256(buf).hexdigest()
        if digest not in (FIRST, STEADY):
            continue
        if digest not in checksums:
            checksums[digest] = zlib.crc32(buf)
        if first is None:
            first = i
        require(last is None or i == last + 1, "Damaged picture between matching frames")
        require(not steady or digest == STEADY, "Unexpected scene reset")
        steady += digest == STEADY
        last = i
    require(steady, "No exact steady picture")
    return dict(firstMatch=first, lastMatch=last, steady=steady, outside=count - (last - first + 1),
                initialCrc32=checksums.get(FIRST), steadyCrc32=checksums[STEADY])


def check_report(report, capture):
    require(isinstance(report, dict) and type(report.get("schema")) is int and report["schema"] == 1
            and report.get("simulated", False) is False, "Expected Sony OS test bars report")
    route = report.get("dvBarsRoute", "external")
    onboard = route == "onboard"
    require(route in ("external", "onboard") and report.get("dvBarsConsoleVsif") is onboard,
            "A simulation or inconsistent report cannot verify a capture")
    if onboard:
        require(report.get("dvControllerBound") is True and report.get("dvBarsRevealed") is True and
                report.get("dvBarsRestored") is True and report.get("dvBarsError") == "None" and
                all(type(report.get(k)) is int and report[k] == 5 for k in ("dvBarsRequests", "dvBarsReplies")),
                "Incomplete onboard controller transaction")
        require(capture.get("sampledPacketsMatch") is True and
                type(report.get("dvBarsHdmi14b")) is bool and
                report["dvBarsHdmi14b"] is capture.get("hdmi14b") and "vic" in capture,
                "Onboard bars require matching measured AVI and Dolby VSIF")
    else:
        require(not capture.get("hdmi14b"), "External bars use the Dolby OUI packet")
    retired = report.get("dvBarsRetired")
    require(report.get("dvBarsStatus") == "Timer ended" and type(retired) is int and retired >= 2,
            "Incomplete console test")
    vic = report.get("dvBarsVic")
    require(type(vic) is int and vic in (93, 95, 96, 97) and vic == capture.get("vic", vic), "Console timing mismatch")
    require(capture.get("initialCrc32") is not None, "Include the initial picture to compare with the console")
    for key in ("initialCrc32", "steadyCrc32"):
        measured = report.get("dvBars" + key[0].upper() + key[1:])
        require(type(measured) is int and measured == capture[key], "Console CRC mismatch for " + key)
    return {"consoleReportMatches": True, "consoleVic": vic, "retiredFlips": retired,
            "consoleVsifSubmitted": onboard}


def parse_reply(key, raw):
    # Some firmware echoes the command. Never accept an echo as readback.
    lines = [s.strip().lower() for s in raw.decode("ascii").splitlines()
             if s.strip() and not s.strip().lower().startswith(("#get ", "#set "))]
    require(len(lines) == 1, f"Ambiguous or missing {key} reply")
    value = re.sub(rf"^#?{key}(?:\s*[:=]\s*|\s+)", "", lines[0])
    if key == "ver":
        require(re.fullmatch(r"(?:hd\s*fury\s+)?(?:vertex|integral\s*2)\b[^\r\n]*", value) and
                not re.search(r"vertex[\s-]*2\b", value), "Expected original Vertex or Integral 2 identity")
        return value
    if key == "vsistr":
        require(re.fullmatch(r"[a-f0-9]{2}(?::[a-f0-9]{2}){30,31}", value), "Unrecognized VSI storage")
        return value
    require(key in TOGGLES and value in ("on", "off"), f"Unknown {key} setting")
    return value


class Serial:
    """Local 19200 8N1, one bounded transaction at a time."""
    def __init__(self, fd):
        self.fd = fd

    def send(self, command):
        import termios
        termios.tcflush(self.fd, termios.TCIFLUSH)
        cmd = ("#" + command + "\r").encode("ascii")
        require(os.write(self.fd, cmd) == len(cmd), "Short serial write")

    def get(self, key):
        self.send("get " + key)
        reply = bytearray()
        end = time.monotonic() + 0.8
        while (left := end - time.monotonic()) > 0:
            timeout = min(left, 0.08) if reply.endswith((b"\n", b"\r")) else left
            if not select.select([self.fd], [], [], timeout)[0]:
                break
            chunk = os.read(self.fd, 512)
            require(chunk and len(reply) + len(chunk) <= 1024, "Serial stream lost or too long")
            reply.extend(chunk)
        require(reply.endswith((b"\n", b"\r")), "Timed out reading " + key)
        return parse_reply(key, reply)

    def change(self, key, value):
        self.send(f"set {key} {value}")
        time.sleep(0.16)
        require(self.get(key) == value, "Failed to verify " + key)


@contextmanager
def connect(port):
    import fcntl
    import termios
    import tty
    fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    try:
        require(os.isatty(fd) and all(not os.isatty(i) or os.fstat(i).st_rdev != os.fstat(fd).st_rdev
                                     for i in (0, 1, 2)), "Select the instrument's serial port")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        old = termios.tcgetattr(fd)
        try:
            tty.setraw(fd, termios.TCSANOW)
            attr = termios.tcgetattr(fd)
            attr[2] = termios.CLOCAL | termios.CREAD | termios.CS8
            attr[4] = attr[5] = termios.B19200
            termios.tcsetattr(fd, termios.TCSANOW, attr)
            yield Serial(fd)
        finally:
            termios.tcsetattr(fd, termios.TCSANOW, old)
    finally:
        os.close(fd)


def snapshot(unit):
    model = unit.get("ver")
    for key in TOGGLES:
        require(unit.get(key) == "off", f"{key} already active. Keep the existing configuration.")
    return {"model": model, "original": unit.get("vsistr")}


def packet_string(original):
    # Device configuration examples use a 32-byte slot. HDMI sends only
    # header (3), checksum (1) and the 27-byte payload. Preserve slot length.
    return (VSIF + (b"\x00" if original.count(":") == 31 else b"")).hex(":")


def restore(unit, state):
    # Disable first, even when the command enabling the override timed out.
    # Retry transient errors before touching the saved packet.
    for attempt in range(3):
        try:
            unit.change("vsicustom", "off")
            unit.change("vsistr", state["original"])
            require(unit.get("vsicustom") == "off", "VSI override still enabled")
            return
        except (OSError, ValueError):
            if attempt == 2:
                raise


def recover(unit, path):
    state = json.loads(path.read_text())
    require(isinstance(state, dict) and unit.get("ver") == state.get("model"), "Different device identity")
    saved = state.get("original")
    require(isinstance(saved, str) and re.fullmatch(r"[a-f0-9]{2}(?::[a-f0-9]{2}){30,31}", saved),
            "Invalid recovery file")
    require(unit.get("vsistr") in (saved, packet_string(saved)), "VSI changed since the test")
    restore(unit, state)
    path.unlink()


def live_frame(fd, deadline, video=False, witness=False):
    # Stream the hash in chunks. A stalled analyzer must not leave the test
    # enabled indefinitely. Do not accumulate old frames in an app buffer.
    digest = hashlib.sha256()
    prefix = bytearray()
    crc = 0
    # A frame grabber may send the first four RGB rows followed by one
    # unmodified center row, in order, from the same refresh.
    remaining = PREFIX_BYTES + 3840 * 3 if witness else SIZE
    while remaining:
        left = deadline - time.monotonic()
        if left <= 0 or not select.select([fd], [], [], left)[0]:
            raise TimeoutError("No timely capture")
        data = os.read(fd, min(remaining, 262144))
        require(data, "Capture ended")
        if video:
            if len(prefix) < PREFIX_BYTES:
                prefix.extend(data[:PREFIX_BYTES - len(prefix)])
            crc = zlib.crc32(data, crc)
        else:
            digest.update(data)
        remaining -= len(data)
    if video:
        try:
            header, payload = decode_carrier(prefix)
        except ValueError:
            return None
        return crc, header["metadataId"], bytes(payload)
    return digest.hexdigest()


def save_original(path, state):
    with path.open("x", encoding="utf8") as dst:
        json.dump(state, dst)
        dst.flush()
        os.fsync(dst.fileno())


class VideoGuard:
    # Continue draining and validating the capture during serial round trips.
    # Only counters and the last validated metadata survive each refresh.
    def __init__(self):
        self.condition = threading.Condition()
        self.stop = threading.Event()
        self.previous = None
        self.error = None
        self.frames = self.changes = 0
        self.started_ns = 0
        self.last = 0

    def observe(self, sample):
        if self.previous is None:
            if sample is None or sample[1] != 0 or sample[2][1] != 1:
                return
        else:
            require(sample is not None, "Lost the packed Dolby picture")
            _, last_id, last_payload = self.previous
            expected = (last_id + (sample[2] != last_payload)) & 15
            require(sample[1] == expected, "Discontinuous Dolby metadata")
        if self.previous != sample:
            self.changes += 1
        self.previous = sample
        self.frames += 1
        self.last = time.monotonic()

    def capture(self, read_picture):
        start = time.monotonic()
        try:
            while not self.stop.is_set():
                started_ns = time.monotonic_ns()
                sample = read_picture(time.monotonic() + 0.75)
                with self.condition:
                    self.observe(sample)
                    self.started_ns = started_ns
                    require(self.changes >= 3 or time.monotonic() - start < 75,
                            "No moving Dolby carrier within 75 seconds")
                    self.condition.notify_all()
        except Exception as exc:
            with self.condition:
                self.error = exc
                self.condition.notify_all()

    def wait(self, after=0, *, since_ns=0):
        with self.condition:
            while not self.error and (self.changes < 3 or self.frames <= after
                                      or self.started_ns < since_ns):
                self.condition.wait(0.25)
                if self.last:
                    require(time.monotonic() - self.last < 0.75, "Stalled video")
            if self.error:
                raise self.error
            require(time.monotonic() - self.last < 0.25, "Stale video")
            return self.frames


def run_video(unit, state, path, read_picture):
    guard = VideoGuard()
    reader = threading.Thread(target=guard.capture, args=(read_picture,), daemon=True)
    reader.start()
    try:
        seen = guard.wait()
        require(snapshot(unit) == state, "Device configuration changed while waiting")
        seen = guard.wait(seen, since_ns=time.monotonic_ns())
        save_original(path, state)
        try:
            unit.change("vsistr", packet_string(state["original"]))
            # A read already in progress can still carry the pre-command picture.
            seen = guard.wait(seen, since_ns=time.monotonic_ns())
            unit.change("vsicustom", "on")
            print("Inline override enabled. Press Ctrl-C before stopping playback.", file=sys.stderr)
            try:
                while True:
                    seen = guard.wait(seen)
            except KeyboardInterrupt:
                return seen
        finally:
            restore(unit, state)
            path.unlink()
    finally:
        guard.stop.set()
        reader.join(timeout=1)


def run(unit, state, path, read_picture, clock=time.monotonic):
    # This is a short bench test, not an output mode. Require reset, then
    # three steady readbacks. Arbitrary video or the UI never triggers it.
    limit = clock() + 45
    while read_picture(limit) != FIRST:
        require(clock() < limit, "Did not see the initial picture")
    start = clock()
    # The first flip may be visible for several refreshes. A second reset
    # after reaching steady state would be a new run, so refuse it.
    first_steady = read_picture(clock() + 1)
    while first_steady == FIRST:
        require(clock() - start < 2, "Initial picture held too long")
        first_steady = read_picture(clock() + 1)
    require(first_steady == STEADY, "Not the steady PS5 test picture")
    for _ in range(2):
        require(read_picture(clock() + 1) == STEADY, "Not the steady PS5 test picture")
    require(snapshot(unit) == state, "Device configuration changed while waiting")
    require(clock() - start < 4, "Stale capture before setup")
    save_original(path, state)
    try:
        unit.change("vsistr", packet_string(state["original"]))
        require(read_picture(clock() + 1) == STEADY and clock() - start < 5, "Signal changed during setup")
        unit.change("vsicustom", "on")
        stop = clock() + 6
        matches = 0
        while clock() < stop:
            require(read_picture(clock() + 0.75) == STEADY, "Carrier lost during test")
            matches += 1
        return matches
    finally:
        restore(unit, state)
        path.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--capture", type=Path, help="raw UHD RGB24 file or - for a finite stream")
    mode.add_argument("--inspect", action="store_true", help="read serial configuration only")
    mode.add_argument("--run-bars", action="store_true", help="temporary inline VSI using live RGB on stdin")
    mode.add_argument("--run-video", action="store_true", help="monitor live upstream UHD RGB24 and set inline VSI")
    mode.add_argument("--recover", action="store_true", help="disable the test and restore saved VSI")
    parser.add_argument("--sample-rows", action="store_true",
                        help="with --run-video, use RGB24 rows 0 through 3 and 1080 from every refresh")
    parser.add_argument("--avi", help="measured full input AVI hex, including checksum")
    parser.add_argument("--vsif", help="measured downstream VSIF hex for offline inspection")
    parser.add_argument("--report", type=Path, help="compare the full bars capture with pleazyng-playback.json")
    parser.add_argument("--port", help="local serial device for an HDfury Vertex or Integral 2")
    parser.add_argument("--state", type=Path, default=Path("ps5-vsi-recovery.json"))
    args = parser.parse_args()
    out = {"hardwareVerified": False, "consoleVsifSubmitted": False}
    try:
        require(not args.sample_rows or args.run_video, "--sample-rows requires --run-video")
        if args.avi:
            vendor = bytes.fromhex(args.vsif.replace(":", "")) if args.vsif else None
            out["vic"] = avi_vic(bytes.fromhex(args.avi.replace(":", "")), vendor)
            if vendor is not None:
                out.update(sampledPacketsMatch=True, hdmi14b=vendor != VSIF)
        if args.capture:
            require(not args.port and (not args.vsif or args.avi),
                    "Use --capture without a port and supply --avi with --vsif")
            stream = nullcontext(sys.stdin.buffer) if str(args.capture) == "-" else args.capture.open("rb")
            with stream as src:
                out.update(inspect_rgb(src))
            if args.report:
                out.update(check_report(json.loads(args.report.read_text(encoding="utf-8")), out))
        else:
            require(args.port and not args.vsif and not args.report, "Use --port, without --vsif or --report")
            if args.run_bars or args.run_video:
                require(not args.state.exists(), "Pending recovery file. Check the instrument first.")
                require(args.avi and stat.S_ISFIFO(os.fstat(0).st_mode),
                        "Need measured --avi and an upstream live raw RGB24 pipe")
            with connect(args.port) as unit:
                if args.recover:
                    recover(unit, args.state)
                    out["restored"] = True
                else:
                    state = snapshot(unit)
                    out.update(state)
                    if args.run_video:
                        print("Arm External Dolby Vision and play a movie. Keep the live tap running.", file=sys.stderr)
                        out["monitoredFrames"] = run_video(unit, state, args.state, lambda end: live_frame(0, end, True, args.sample_rows))
                        out["restored"] = True
                    elif args.run_bars:
                        print("Waiting for 4K HDMI test bars. Keep the upstream capture running.", file=sys.stderr)
                        out["steadySamples"] = run(unit, state, args.state, lambda end: live_frame(0, end))
                        out["restored"] = True
        print(json.dumps(out, indent=2))
    except (OSError, ValueError, KeyboardInterrupt, ImportError) as exc:
        if args.state.exists() and (args.run_bars or args.run_video or args.recover):
            print("Restore unconfirmed. Check Custom VSI is off. Keep " + str(args.state), file=sys.stderr)
        parser.error(str(exc) or "Interrupted")


if __name__ == "__main__":
    def stop(*_):
        raise KeyboardInterrupt
    for sig in {signal.SIGTERM, getattr(signal, "SIGHUP", signal.SIGTERM)}:
        signal.signal(sig, stop)
    main()
