#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline PS5 HDMI insertion experiments. No device access or packet submission."""
import argparse
from contextlib import nullcontext
from fractions import Fraction
import hashlib
import json
from pathlib import Path
import re
import sys
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from check_hdmi_capture import HDMI14_DV, hdmi14, inspect_trace
from check_hdmi_capture import PREFIX_BYTES, check_mode, check_reference, decode_carrier, number, packet, require

# Fixed observations for these experiments, not generic Dolby/Forum decoders.
DOLBY = bytes.fromhex("81011b4b46d00002") + bytes(23)
ALLM = bytes.fromhex("8101057dd85dc40102")
TIMINGS = (16, 31, 32, 33, 34, 93, 94, 95, 96, 97)


def checked_frame(header, payload):
    return header + bytes([(-sum(header + payload)) & 255]) + payload


def sdp(wire):
    # BC-250 patch 0048. The DP header and two leading data bytes replace
    # the HDMI header and PB0. Both SDP types use the same HB2.
    return (bytes([0, wire[0], 0x1d, 0x4c, wire[1], wire[2]]) + wire[4:]).ljust(36, b"\0")


def from_sdp(raw):
    require(len(raw) == 36 and raw[0] == 0 and raw[2:4] == b"\x1d\x4c", "invalid SDP")
    require((raw[1], raw[4], raw[5]) in ((0x81, 1, 27), (0x82, 2, 13)), "unexpected SDP type")
    end = 6 + raw[5]
    require(not any(raw[end:]), "non-zero SDP padding")
    return checked_frame(bytes([raw[1], raw[4], raw[5]]), raw[6:end])


def expected_signal(probe):
    require(isinstance(probe, dict), "expected a Pleazyng measurement export")
    vic = number(probe, "dvReferenceVic", 1, 127)
    require(vic in TIMINGS, "unsupported reference timing")
    width, height = (3840, 2160) if vic >= 93 else (1920, 1080)
    avi = checked_frame(bytes.fromhex("82020d"), bytes([0, 0x20, 8, vic]) + bytes(9))
    # Validate consistency of the app's reference, not a physical observation.
    check_reference(dict(width=width, height=height, pts=int(probe["dvReferencePts"]),
                         rgbCrc32=probe["dvReferenceRgbCrc32"]), avi, DOLBY, probe)
    return vic, avi


def scanout(probe, path):
    """Find a single VideoOut submission in a raw RGB24 capture, including held refreshes."""
    vic, _ = expected_signal(probe)
    require(probe.get("schema") == 1 and not probe.get("simulated") and
            probe.get("dvCompatibilityFlip") == 0 and probe.get("dvProbeVic") == vic,
            "expected the HDMI analyzer frame export")
    link = probe.get("videoOutLink")
    require(isinstance(link, dict) and link.get("analyzerStatus") == "Frame retired" and
            link.get("referenceTimingMatches") == 1 and link.get("dolbyVsifSubmitted") == 0 and
            "compatibilityMarker" not in link, "missing retired analyzer submission")
    marker = link.get("carrierMarker")
    require(isinstance(marker, str) and re.fullmatch("[1-9][0-9]{0,19}", marker) and
            int(marker) < 1 << 64, "invalid carrier marker")
    width, height = probe["dvCarrierWidth"], probe["dvCarrierHeight"]
    before, after = link.get("beforeFlip"), link.get("afterFlip")
    require(isinstance(before, dict) and isinstance(after, dict), "missing VideoOut readings")
    for field in ("modeRc", "portRc", "outputRc", "width", "height", "vic", "refresh", "portRefresh",
                  "encoding", "depth", "range", "colorimetry", "flags", "dynamicRange"):
        require(field in before and before[field] == after.get(field), "changed or missing " + field)
    rates = {93: ("1", "4"), 32: ("1", "4"), 96: ("2",), 31: ("2",), 97: ("3",),
             16: ("3",), 95: ("6",), 34: ("6",)}
    require(before["modeRc"] == before["portRc"] == before["outputRc"] == 0 and
            before["vic"] == vic and before["width"] == width and before["height"] == height and
            before["refresh"] == before["portRefresh"] and before["refresh"] in rates.get(vic, ()) and
            before["dynamicRange"] == 1 and not int(before["flags"]) & 1, "invalid SDR timing")
    size = width * height * 3
    count, extra = divmod(path.stat().st_size, size)
    require(count and not extra, f"expected complete {width} x {height} RGB24 frames")
    first = last = metadata = None
    # Bound memory to one active picture, even for a multi-second recording.
    frame = bytearray(size)
    with path.open("rb") as stream:
        for index in range(count):
            require(stream.readinto(frame) == size, "truncated capture")
            if zlib.crc32(frame) != probe["dvReferenceRgbCrc32"]:
                continue
            if first is None:
                first = index
                metadata, _ = decode_carrier(frame[:PREFIX_BYTES])
                require(metadata["packets"] == number(probe, "dvCarrierPackets", 1, 5),
                        "carrier packet count mismatch")
            else:
                require(index == last + 1, "nonconsecutive matches for a single flip")
            last = index
        require(not stream.read(1), "capture changed during analysis")
    require(first is not None, "no RGB CRC match. Check capture interval, RGB order, scaling and range conversion")
    return {"rgbMatched": True, "vic": vic, "carrierMarker": marker, "carrier": metadata,
            "frames": count, "firstFrame": first, "lastFrame": last,
            "dolbyVsifSubmitted": False, "hardwareVerified": False}


def reference(probe):
    vic, avi = expected_signal(probe)
    link = probe.get("videoOutLink")
    require(isinstance(link, dict) and link.get("referenceTimingMatches") == 1 and
            all(link[key]["vic"] == vic for key in ("active", "beforeFlip", "afterFlip")),
            "unstable or missing VideoOut timing")
    require(link.get("dolbyVsifSubmitted") == 0, "expected a compatibility flip")
    require(from_sdp(sdp(DOLBY)) == DOLBY and from_sdp(sdp(avi)) == avi, "SDP round trip failed")
    return {"vic": vic, "avi": avi.hex(), "vsif": DOLBY.hex(), "allmControl": ALLM.hex(),
            "flava3Bank": DOLBY.hex(), "verdeCandidate": DOLBY[1:].hex(),
            "dpExperiment": {"gsp3": sdp(DOLBY).hex(), "gsp6": sdp(avi).hex()},
            "referenceOnly": True, "hardwareVerified": False}


def sequence(probe, *, analyzer=False):
    """Validate a sample log without equating a retired flip with reception."""
    require(isinstance(probe, dict), "expected a measurement export")
    run = probe["dvSequence"]
    require(isinstance(run, dict) and run.get("simulation") is (not analyzer) and
            run.get("dolbyVsifSubmitted") is False, "wrong HDMI sequence type")
    require(run["status"] == "Complete" and run["sink"] in ("virtual", "live-edid"),
            "incomplete or unknown sequence")
    vic = number(run, "vic", 1, 127)
    require(vic in TIMINGS, "unsupported timing")
    avi = checked_frame(bytes.fromhex("82020d"), bytes([0, 0x20, 8, vic]) + bytes(9))
    require(run["avi"] == avi.hex() and run["flava3Bank"] == DOLBY.hex() and
            run["verdeCandidate"] == DOLBY[1:].hex(), "unexpected converter bytes")
    require(from_sdp(bytes.fromhex(run["gsp3"])) == DOLBY and
            from_sdp(bytes.fromhex(run["gsp6"])) == avi, "wrong DP packet")
    frames = run["samples"]
    require(isinstance(frames, list) and len(frames) == 24, "missing pictures")
    stable = number(run, "stableTiming", 0, len(frames))
    require(not stable or run["sink"] == "live-edid", "virtual timing marked as measured")
    if analyzer:
        require(number(probe, "schema", 1, 1) and not probe.get("simulated") and
                vic in (93, 95, 96, 97) and stable == len(frames), "expected 24 stable live UHD flips")
    last_pts, last_marker, last_id = -(1 << 63), 0, None
    key = "carrierMarker" if analyzer else "compatibilityMarker"
    for frame in frames:
        require(isinstance(frame, dict), "invalid sample")
        if analyzer:
            require("compatibilityMarker" not in frame, "ambiguous flip")
            number(frame, "rasterRgbCrc32", 0, 0xffffffff)
        pts, marker = int(frame["pts"]), int(frame[key])
        require(str(pts) == frame["pts"] and str(marker) == frame[key] and
                last_pts < pts < 1 << 63 and last_marker < marker < 1 << 64, "stale picture or flip")
        last_pts, last_marker = pts, marker
        require(number(frame, "profile", 5, 8) in (5, 7, 8), "unexpected profile")
        number(frame, "packets", 1, 5)
        number(frame, "prefixRgbCrc32", 0, 0xffffffff)
        identifier = number(frame, "metadataId", 0, 15)
        require(identifier in ((0,) if last_id is None else (last_id, (last_id + 1) % 16)),
                "discontinuous metadata history")
        last_id = identifier
    return {"pictures": len(frames), "vic": vic, "sink": run["sink"], "stableTiming": stable,
            "simulation": not analyzer, "hardwareVerified": False}


def fingerprints(path):
    """Stream UHD RGB24. Retain no active picture data outside the reader."""
    frame = bytearray(3840 * 2160 * 3)
    stream = nullcontext(sys.stdin.buffer) if str(path) == "-" else path.open("rb")
    with stream as source:
        while size := source.readinto(frame):
            require(size == len(frame), "truncated UHD picture")
            row = dict(rasterRgbCrc32=zlib.crc32(frame))
            try:
                metadata, _ = decode_carrier(frame[:PREFIX_BYTES])
            except ValueError:
                pass  # UI and ordinary playback can separate samples.
            else:
                prefix = memoryview(frame)[:metadata["packets"] * 3072 * 3]
                row.update(prefixRgbCrc32=zlib.crc32(prefix), packets=metadata["packets"],
                           metadataId=metadata["metadataId"])
            yield row


def record(output, path):
    """Write a bounded-memory index before the console report is available."""
    count = crc = 0
    with output.open("xb") as target:
        for row in fingerprints(path):
            line = (json.dumps(row, separators=(",", ":")) + "\n").encode()
            target.write(line)
            crc = zlib.crc32(line, crc)
            count += 1
        require(count, "empty capture")
        footer = dict(format="rgb24-3840x2160-v1", frames=count, crc32=crc)
        target.write((json.dumps(footer) + "\n").encode())
    return footer


def recorded(path):
    count = crc = 0
    with path.open("rb") as source:
        while line := source.readline(512):
            require(line.endswith(b"\n"), "invalid or incomplete capture record")
            row = json.loads(line)
            require(isinstance(row, dict), "invalid capture record")
            if "format" in row:
                require(count and row["format"] == "rgb24-3840x2160-v1" and
                        number(row, "frames") == count and number(row, "crc32") == crc and
                        not source.read(1), "damaged capture index")
                return
            crc = zlib.crc32(line, crc)
            count += 1
            yield row
    raise ValueError("incomplete capture index")


def burst(probe, path=None, *, index=None):
    """Match the sampled flips in order, accepting consecutive held refreshes."""
    require((index is None) != (path is None), "supply one capture or index")
    result = sequence(probe, analyzer=True)
    samples = probe["dvSequence"]["samples"]
    expected = {sample["rasterRgbCrc32"]: i for i, sample in enumerate(samples)}
    # Without distinct frames a held refresh could impersonate another flip.
    require(len(expected) == len(samples), "indistinguishable samples, use the marked test clip")
    intervals = []
    count = 0
    for row in recorded(index) if index is not None else fingerprints(path):
        tick = count
        count += 1
        slot = expected.get(number(row, "rasterRgbCrc32", 0, 0xffffffff))
        if slot is None:
            continue
        item = samples[slot]
        for key in ("packets", "metadataId", "prefixRgbCrc32"):
            require(number(row, key) == item[key], f"carrier {key} differs at refresh {tick}")
        if slot == len(intervals) - 1 and tick == intervals[-1][1] + 1:
            intervals[-1][1] = tick
            continue
        require(slot == len(intervals), "reordered, repeated or missing analyzer sample")
        intervals.append([tick, tick])
    require(len(intervals) == len(samples), f"matched {len(intervals)} of {len(samples)} analyzer samples")
    return dict(result, frames=count, frameIntervals=intervals, indexed=index is not None,
                rgbMatched=True, dolbyVsifSubmitted=False)


def vendor(raw):
    require(isinstance(raw, str) and len(raw) <= 128, "invalid vendor bytes")
    data = bytes.fromhex(raw)
    require(7 <= len(data) <= 31 and data[1] == 1, "invalid VSIF size/version")
    return packet(raw, 0x81, len(data) - 4)


def observation(row):
    require(isinstance(row, dict) and isinstance(row.get("vsifs"), list), "missing VSIF observation")
    avi = packet(row["avi"], 0x82, 13)
    vsifs = [vendor(raw) for raw in row["vsifs"]]
    hdmi = [v for v in vsifs if v[4:7] == bytes.fromhex("030c00")]
    require(len(hdmi) <= 1, "ambiguous HDMI vendor signaling")
    vic = avi[7]
    if not vic and hdmi and len(hdmi[0]) in (9, 28) and hdmi[0][7] == 32:
        vic = {1: 95, 2: 94, 3: 93}.get(hdmi[0][8])
    require(avi[1] in (2, 3, 4) and vic in TIMINGS, "unsupported AVI timing")
    # A normal five-byte HDMI 1.4 vendor packet can signal a 4K mode.
    # Only the exact extended packet with matching AVI signals the tunnel.
    legacy = bool(hdmi and vic >= 93 and avi[7] == (0 if vic <= 95 else vic) and hdmi[0] == hdmi14(vic))
    forum = [v for v in vsifs if v[4:7] == ALLM[4:7]]
    dolby = [v for v in vsifs if v[4:7] == DOLBY[4:7]]
    require(len(forum) <= 1 and len(dolby) <= 1, "ambiguous vendor packet")
    if forum:
        require(len(forum[0]) >= 9 and forum[0][7] == 1, "unsupported Forum VSIF")
    result = {"vic": vic, "hdmi14b": legacy, "content": (avi[8] >> 4) & 3 if avi[6] & 128 else None,
              "allm": bool(forum and forum[0][8] & 2), "dolbyOui": bool(dolby),
              "standardPacket": DOLBY in vsifs, "otherVsifs": len(vsifs) - len(forum) - len(dolby) - int(legacy)}
    # Absent key = unknown. Explicit null = observer saw no packet at this point.
    for key in ("bridge", "gsp3", "gsp6"):
        if key not in row:
            continue
        data = row[key]
        if data is None:
            result[key] = "absent"
            continue
        require(isinstance(data, str) and len(data) <= 128, "invalid upstream bytes")
        if key == "bridge":
            wire = vendor(data)
        else:
            wire = from_sdp(bytes.fromhex(data))
            require(wire[0] == (0x81 if key == "gsp3" else 0x82), "SDP in wrong slot")
        result[key] = "matches" if (wire == avi if key == "gsp6" else wire in vsifs) else "different"
    return result


def compare(rows):
    require(isinstance(rows, list) and len(rows) == 3, "expected before, during and after")
    observations = [observation(r) for r in rows]
    require(len({r["vic"] for r in observations}) == 1, "timing changed during control")
    def toggled(key):
        return [r[key] for r in observations] == [False, True, False]
    mid = observations[1]
    modern = toggled("standardPacket") and toggled("dolbyOui") and not any(r["hdmi14b"] for r in observations)
    legacy = toggled("hdmi14b") and not any(r["dolbyOui"] for r in observations)
    dolby = modern or legacy
    path = "inconclusive"
    if dolby and not mid["allm"] and not mid["otherVsifs"]:
        bridge, dp = mid.get("bridge"), mid.get("gsp3")
        if (bridge, dp) == ("matches", "absent"):
            path = "consistent with converter insertion"
        elif (bridge, dp) == ("absent", "matches") and mid.get("gsp6") == "matches":
            path = "consistent with DP translation"
        elif bridge == dp == "matches":
            path = "both paths carry the packet"
    return {"observations": observations, "allmControl": toggled("allm"),
            "dolbyControl": dolby, "path": path, "hardwareVerified": False}


REHEARSAL_CLIPS = {"p7-120s": (7, 2880, 1001000), "p7-10s": (7, 240, 1001000), "p8-10s": (8, 240, 1000000)}


def rehearsal(probe, realtime=None):
    """Validate a stopped normal-video run and summarize measured flip cadence."""
    require(isinstance(probe, dict) and probe.get("schema") == 1 and
            probe.get("dvBridgeRehearsal") is True and probe.get("dvBridgeOnboard") is False and
            probe.get("dvBridgeConsoleVsif") is False and probe.get("dvBridgeAutomatic", False) is False,
            "expected simulated controller, normal video")
    for key in ("ModelEnabled", "ModelRevealed", "ModelRestored"):
        require(probe.get("dvBridge"+key) is True, "missing controller phase "+key)
    # Old schema-1 exports predate the mailbox. Never upgrade those
    # results or accept a partial set of new transport measurements.
    framed = "dvControllerBound" in probe or any(k.startswith("dvIcc") for k in probe)
    if framed:
        require(type(probe.get("dvControllerBound")) is bool and probe.get("dvIccError") == "None",
                "missing controller binding or failed transaction")
        for suffix, value in (("Requests", 5), ("Replies", 5), ("Notifications", 0), ("Stale", 0),
                              ("LastId", 2), ("RemoteStatus", 0), ("Polled", 1)):
            number(probe, "dvIcc"+suffix, value, value)
    legacy = probe.get("dvHdmi14b", False)
    require(type(legacy) is bool and probe.get("dvIccManaged", False) is False,
            "invalid simulated controller flags")
    return {**_presentation(probe, realtime, framed, simulated=True),
            "hdmi14b": legacy, "driverManaged": False}


def driver_firmware(probe):
    """Check the bundled driver's startup decision independently of ALLM."""
    version, status = "dvDriverStartupFirmware", "dvDriverFirmwareStatus"
    if version not in probe and status not in probe:
        return {"driverFirmwareStatus": "unreported"}
    sdk = number(probe, version, 0, 0xffffffff)
    release = sdk >> 16
    listed14 = release in (0x1400, 0x1410, 0x1420, 0x1422)
    expected = "unknown" if not sdk else "eligible" if release == 0x1360 or listed14 else "unsupported"
    # Earlier builds exported the same schema and declined every 14.xx
    # release. Preserve their decision, without accepting a bound driver.
    if listed14 and probe.get(status) == "unsupported":
        expected = "unsupported"
    require(probe.get(status) == expected, "inconsistent driver firmware status")
    require(expected == "eligible" or probe.get("dvControllerBound") is False,
            "bundled driver bound on unknown or unsupported firmware")
    return {"driverStartupFirmware": sdk, "driverFirmwareStatus": expected}


def automatic_history(probe):
    """Read the first accepted flip from a completed automatic session."""
    fields = ("dvOfferGeneration", "dvOfferEdidBytes", "dvFirstAcceptedMarker", "dvFirstAcceptedReplies")
    if not any(key in probe for key in fields):
        return None  # Older reports only contain the final counters.
    require(probe.get("dvBridgeAutomatic") is True, "unexpected automatic history on a manual run")
    generation, first = probe.get(fields[0]), probe.get(fields[2])
    for value in (generation, first):
        require(isinstance(value, str) and re.fullmatch(r"[1-9][0-9]{0,19}", value)
                and int(value) < 1 << 64, "invalid automatic display generation or flip marker")
    edid = number(probe, fields[1], 128, 512)
    require(edid % 128 == 0, "incomplete display offer")
    replies = number(probe, fields[3], 3, 3)
    require(int(first) + probe["dvBridgeShown"] - 1 <= int(probe["dvBridgeMarker"]),
            "first accepted marker conflicts with retired picture count")
    return {"generation": generation, "edidBytes": edid, "firstMarker": first, "firstReplies": replies}


def _stopped_controller(probe, realtime, automatic):
    require(isinstance(probe, dict) and type(probe.get("schema")) is int and probe["schema"] == 1 and
            probe.get("simulated", False) is False and probe.get("dvControllerBound") is True and
            probe.get("dvBridgeRehearsal") is False and probe.get("dvBridgeOnboard") is True and
            probe.get("dvBridgeConsoleVsif") is True, "expected onboard controller submission")
    firmware = driver_firmware(probe)
    selected = probe.get("dvBridgeAutomatic")
    require(type(selected) is bool and (selected or not automatic), "automatic selection not confirmed")
    for key in ("ModelEnabled", "ModelRevealed", "ModelRestored"):
        require(probe.get("dvBridge"+key) is False, "simulator flags in onboard run")
    require(probe.get("dvIccError") == "None", "controller transaction failed")
    for key in ("Requests", "Replies"):
        number(probe, "dvIcc"+key, 5, 5)
    for key in ("Stale", "RemoteStatus"):
        number(probe, "dvIcc"+key, 0, 0)
    # A real controller shares its ID sequence and may deliver notifications.
    # Do not assume the deterministic rehearsal seed or missing IRQ.
    number(probe, "dvIccLastId", 0, 65535)
    notices = number(probe, "dvIccNotifications", 0, 40)
    number(probe, "dvIccPolled", 0, 5+notices)
    result = _presentation(probe, realtime, True, simulated=False)
    legacy = probe.get("dvHdmi14b", False)
    managed = probe.get("dvIccManaged", False)
    require(type(legacy) is bool and type(managed) is bool, "invalid controller transport flags")
    require(not managed or not (notices or probe["dvIccPolled"]), "inconsistent managed driver counters")
    # Older exports predate separate call accounting. Never accept half of
    # the new pair or a driver failure in an otherwise successful capture.
    if "dvIccDriverCalls" in probe or "dvIccDriverResult" in probe:
        require(managed, "driver counters on a direct mailbox session")
        number(probe, "dvIccDriverCalls", 5, 5)
        number(probe, "dvIccDriverResult", 0, 0)
    return {**result, **firmware, "automaticHistory": automatic_history(probe),
            "automatic": selected, "vic": probe["dvBridgeVic"], "packetTransition": False,
            "hdmi14b": legacy, "driverManaged": managed, "rasterVerified": False}


def session(probe, realtime=None):
    """Validate automatic playback telemetry without asserting a wire measurement."""
    result = _stopped_controller(probe, realtime, True)
    require(result["driverFirmwareStatus"] == "eligible" and result["automaticHistory"],
            "missing startup firmware or first accepted flip history")
    require(result["driverManaged"] and "dvIccDriverCalls" in probe,
            "missing managed controller call accounting")
    return result


def onboard(probe, rows, realtime=None, automatic=False):
    """Correlate a stopped controller session with independent HDMI observations."""
    result = _stopped_controller(probe, realtime, automatic)
    legacy = result["hdmi14b"]
    samples = compare(rows)
    mid = samples["observations"][1]
    require(mid["vic"] == probe["dvBridgeVic"] and samples["dolbyControl"] and
            len(rows[1]["vsifs"]) == 1 and mid["hdmi14b"] == legacy,
            "expected a matching off / Standard DV / off transition")
    for i, row in enumerate(rows):
        require(row.get("simulated", False) is False and "vsif" not in row,
                "expected analyzer observations with a single list of vendor packets")
        if i != 1:
            require("vsifIsland" not in row and "vsifTerc4" not in row,
                    "use vsifs alone for before and after observations")
    # Check every provided representation of the actual transmitted signal.
    capture = dict(rows[1], vsif=rows[1]["vsifs"][0])
    check_mode(capture, HDMI14_DV if legacy else "standard-dv")
    return {**result, "packetTransition": True, "path": samples["path"]}


def onboard_trace(probe, rows, realtime, trace, prefixes, refresh, automatic=False):
    """Match the entire stopped fixture to the analyzer, including every held refresh."""
    require(realtime in REHEARSAL_CLIPS and prefixes is not None, "missing fixture or prefixes")
    result = onboard(probe, rows, realtime, automatic)
    mode = HDMI14_DV if result["hdmi14b"] else "standard-dv"
    signal = bytes.fromhex(rows[1]["avi"]), bytes.fromhex(rows[1]["vsifs"][0])
    _, count, ticks = REHEARSAL_CLIPS[realtime]
    fps = Fraction(24000000, ticks)
    observed = inspect_trace(trace, mode, refresh, fps, 1, require_islands=True,
                             prefixes=prefixes, onboard_signal=signal)
    # The endpoints need not be aligned to vblank. A fractional refresh
    # rounds either way, but a whole missing or extra refresh is a failure.
    require(observed["pictures"] == count and abs(observed["refreshes"] - count*refresh/fps) < 1,
            "incomplete or overlong fixture capture")
    require(observed["metadataChanges"] == number(probe, "dvBridgeMetadataChanges", 0, count-1) and
            observed["metadataCrc32"] == number(probe, "dvBridgeMetadataCrc32", 0, 0xffffffff),
            "captured Dolby metadata differs from retired pictures")
    return {**result, "continuousSignalMatched": True, "capture": observed}


def _presentation(probe, realtime, framed, simulated):
    status = probe.get("dvBridgeStatus")
    shown = number(probe, "dvBridgeShown", 2, 2880 if simulated else (1 << 32)-1)
    expected_status = "Complete" if simulated and shown == 2880 else "Stopped"
    require(status == expected_status, "run incomplete or failed")
    require(number(probe, "dvBridgeVic") in (93, 95, 96, 97), "invalid 4K timing")
    profile = number(probe, "dvBridgeProfile")
    require(profile in (5, 7, 8), "unknown Dolby Vision profile")
    # App-wide decode totals include other titles, queued and skipped pictures.
    fel = None
    if "dvBridgeFelShown" in probe:
        fel = number(probe, "dvBridgeFelShown", 0, shown if profile == 7 else 0)
    number(probe, "dvBridgeQueued", shown)
    marker = probe.get("dvBridgeMarker")
    require(isinstance(marker, str) and re.fullmatch(r"[1-9][0-9]{0,19}", marker) and
            shown <= int(marker) < 1 << 64, "invalid flip marker")
    span = number(probe, "dvBridgeSpanUs", 1)
    source = number(probe, "dvBridgeSourceUs", 1)
    peak = number(probe, "dvBridgeLongestGapUs", 1, span)
    over = number(probe, "dvBridgeOverInterval", 0, shown-1)
    require(peak*(shown-1) >= span and (over or span <= source), "inconsistent intervals")
    requested = probe.get("dvBridgeDirectRequested")
    require(type(requested) is bool and probe.get("dvBridgeDirectOffered") is requested,
            "missing buffer registration result")
    code = number(probe, "dvBridgeDirectRc", -(1 << 31), (1 << 31)-1)
    direct = number(probe, "dvBridgeDirectFrames", 0, shown)
    require((requested or not code) and (not direct or (requested and not code)),
            "inconsistent buffer results")
    timings = {}
    fields = ("MinIntervalUs", "MaxIntervalUs", "MissedNextPts", "MaxLateUs", "MaxEarlyUs")
    if any("dvBridge"+field in probe for field in fields):
        shortest = number(probe, "dvBridgeMinIntervalUs", 1, source)
        longest = number(probe, "dvBridgeMaxIntervalUs", shortest, source)
        misses = number(probe, "dvBridgeMissedNextPts", 0, shown-2)
        late = number(probe, "dvBridgeMaxLateUs", max(0, span-source), span)
        early = number(probe, "dvBridgeMaxEarlyUs", max(0, source-span), source)
        require(shortest*(shown-1) <= source <= longest*(shown-1) and
                (not misses or late > shortest) and (not late or over) and
                peak <= longest+late+early, "inconsistent PTS measurements")
        timings = dict(minIntervalUs=shortest, maxIntervalUs=longest, missedNextPts=misses,
                       maxLateUs=late, maxEarlyUs=early)
    skipped = number(probe, "dvBridgeSkipped")
    if realtime is not None:
        require(realtime in REHEARSAL_CLIPS and timings and framed, "missing fixture or clock measurements")
        expected, count, ticks = REHEARSAL_CLIPS[realtime]
        require(shown == count and profile == expected and not skipped, "wrong profile, count or skipped frames")
        # The initial timestamp can have an arbitrary offset. Check every
        # source step and the total against the kit's rational frame rate.
        require(shortest == ticks//24 and longest == (ticks+23)//24 and
                abs(source*24 - ticks*(count-1)) < 24, "source cadence differs from fixture")
        require(not misses and max(late, early)*24 < ticks, "presentation outside one frame of source PTS")
        timings["realtimeFixture"] = realtime
    return {**timings, "simulatedController": simulated, "consoleVsifSubmitted": not simulated,
            "hardwareVerified": False, "mailboxExercised": framed,
            "fullRun": shown >= 2880, "profile": profile, "pictures": shown, "felPictures": fel,
            "directPacked": direct, "registrationResult": code if requested else None,
            "held": number(probe, "dvBridgeHeld"), "skipped": skipped,
            "intervalsOverSource": over, "longestGapUs": peak, "elapsedMinusSourceUs": span-source,
            "picturesPerSecond": round((shown-1)*1000000/span, 3)}


def require_fel(report):
    require(report["profile"] == 7 and report["felPictures"] == report["pictures"],
            "expected FEL reconstruction for every retired Profile 7 picture")


def readiness(probe):
    """Validate a snapshot without treating readiness or ALLM as wire evidence."""
    require(isinstance(probe, dict) and type(probe.get("schema")) is int and probe["schema"] == 1,
            "expected PS5 measurements")
    state = probe.get("dvControllerStatus")
    bound, ready = probe.get("dvControllerBound"), probe.get("dvControllerReady")
    require(state in ("no-transport", "changed", "no-live-edid", "timing", "sink", "mode", "no-offer",
                      "ready", "armed", "submitted"), "missing or invalid controller status")
    require(bound is (state != "no-transport") and ready is (state == "ready"),
            "inconsistent driver binding or availability")
    link = probe.get("videoOutLink")
    require(isinstance(link, dict) and isinstance(link.get("active"), dict), "missing live VideoOut sample")
    active = link["active"]
    vic = number(probe, "dvControllerVic", 0, 127)
    require(vic == number(active, "vic", 0, 127), "mixed controller and VideoOut samples")
    edid = number(probe, "dvControllerEdidBytes", 0, 512)
    require(edid % 128 == 0 and (not edid or number(probe, "dvEdidLiveRead", 0, 2) == 2),
            "invalid live EDID size or read status")
    if ready or state in ("armed", "submitted"):
        require(vic in (93, 95, 96, 97) and edid and number(probe, "dvEdidLive", 0, 6) in (3, 6)
                and number(active, "dynamicRange") == 1 and isinstance(active.get("flags"), str)
                and active["flags"].isdecimal() and not int(active["flags"]) & 1,
                "ineligible display or timing for controller state")
    if state in ("armed", "submitted"):
        require(probe.get("dvBridgeOnboard") is True and probe.get("dvBridgeRehearsal") is False
                and probe.get("simulated", False) is False
                and probe.get("dvBridgeConsoleVsif") is (state == "submitted"),
                "active session must match the onboard player")
    return {**driver_firmware(probe), "controller": state, "bound": bound, "ready": ready, "vic": vic,
            "liveEdidBytes": edid, "hardwareVerified": False}


def sony_control(probe, rows):
    """Compare an ALLM control run with a capture aligned to its first request."""
    require(isinstance(probe, dict) and probe.get("schema") == 1 and
            isinstance(probe.get("sonyHdmi"), dict), "expected Sony HDMI diagnostics")
    control = probe["sonyHdmi"]
    require(control.get("complete") is True and control.get("dolbyVsifSubmitted") is False and
            control.get("hardwareVerified") is False, "expected a completed ALLM test")
    require(number(control, "firmware") in (0x13600000, 0x14220000),
            "unsupported game mode firmware")
    number(control, "vic", 97, 97)
    for field in ("hdmiError", "controlError", "offError"):
        number(control, field, 0, 0)
    number(control, "acknowledged", 3, 3)
    times = [number(control, key) for key in ("offMs", "onMs", "restoredMs", "endMs")]
    require(all(2000 <= b-a <= 3000 for a, b in zip(times, times[1:])), "invalid test intervals")
    result = compare(rows)
    for i, (row, observed) in enumerate(zip(rows, result["observations"])):
        when = number(row, "elapsedMs")+times[0]
        require(times[i]+250 <= when < times[i+1]-250, "sample outside settled window")
        require(observed["vic"] == 97 and not observed["dolbyOui"] and not observed["otherVsifs"],
                "unexpected timing or competing packet")
    return {"driverAcknowledged": True, "allmObserved": result["allmControl"],
            "dolbyVsifSubmitted": False, "hardwareVerified": False,
            "observations": result["observations"]}


# Restrict this offline inventory to the three display sources. Count
# explicit case labels and equality tests, never range guards or comments.
_IOCTL_BRANCH = re.compile(
    r"(?:\bcase\s+|==\s*)(?P<value>0[xX][0-9a-fA-F]{8})[uUlL]*\b")
_IOCTL_GROUPS = {"ioctl__hdmi.c": 0x8d, "ioctl__av_control.c": 0x9a, "ioctl__icc_hdmi.c": 0xc3}
_SOURCE_NOISE = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', re.S)

# Reviewed 14.22 dispatch bodies at ZigZagBoi1/V14.00-v14.23-Research
# e19f11a96b68455773ddaad1f6eb6a9827a22cee, with universal newlines.
# The literal inventory works on other revisions. These additional control
# flow and copy-direction observations must not silently carry over.
_REVIEWED = {
    "ioctl__av_control.c": "2e88690bc9c94e3cdecb54505d8e22b2f49d6380ac45504459a57473fab47b08",
    "ioctl__hdmi.c": "d0f6026b14f087163ef9e49ff32f25e8f1face0061bbab2eb9c7ddf3f436fb4d",
    "ioctl__icc_hdmi.c": "79b5920057d2bf2d5e8f49fe3da5472d3acbcfe412a23e9190c1cd83e11a821c",
}


def _display_dispatch(reviewed, resolve):
    """Follow the non-literal branches separately from first-statement matches."""
    result = {"reviewedSources": sorted(reviewed)}
    av = reviewed.get("ioctl__av_control.c")
    if av:
        # Six set bits jump to the same label. A seventh selector reaches
        # another label by falling through a negated test in the default.
        branch = re.search(r"param_2 - (0x\w+)U < (0x\w+)\) &&\s*\(\((0x\w+)UL >>", av)
        base, width, mask = (int(value, 16) for value in branch.groups())
        cases = [hex(base + i) for i in range(width) if mask >> i & 1]
        other = re.search(r"param_2 != (0x\w+)\)", av)[1]

        def shared(label):
            return resolve(re.search(r"_caseD_" + label + r":\s*\w+ = (FUN_\w+)\(", av)[1])

        result["avControlIndirect"] = [
            {"branch": "mask", "selectors": cases, "target": shared("c0089a12")},
            {"branch": "fallthrough", "selectors": [other], "target": shared("c0089a01")},
        ]
    hdmi = reviewed.get("ioctl__hdmi.c")
    if hdmi:
        body = hdmi.split("param_2 == 0xc0088d0b", 1)[1].split("sx_xlock", 1)[0]
        target = re.search(r"(FUN_\w+)\(\*\(undefined8 \*\)param_3\)", body)[1]
        channel = re.search(r'ipmi_sleep_\w+\([^;]*?"(\w+)"', body)[1]
        result["hdmiData"] = {"argumentBytes": 8, "sleepChannel": channel,
                              "target": resolve(target), "pointeeDirection": "unknown"}
    icc = reviewed.get("ioctl__icc_hdmi.c")
    if icc:
        # Both paths clear a private request and set the service, type
        # and size before dispatch. Only one copies a byte from the caller.
        queries = []
        for body in icc.split("if (param_2 == ")[1:]:
            selector = body.split(")", 1)[0]
            fields = {local: int(value, 16) for local, value in
                      re.findall(r"(local_\w+) = (0x\w+);", body)}
            block = re.search(r"memcpy\(param_3 \+ 1,\w+,(0x\w+)\)", body)
            queries.append(dict(selector=selector, service=fields["local_817"],
                                command=fields["local_816"], requestBytes=fields["local_810"],
                                inputBytes=int("local_80c = *param_3;" in body),
                                outputBytes=int(block[1], 16) if block else 1))
        result["iccHdmiQueries"] = queries
    return result


def compare_mailbox(lines, queries):
    """Compare reference.cpp --mailbox with the two fixed ICC requests offline."""
    require(queries, "ICC HDMI source missing or different from reviewed 14.22 revision")
    sizes, commands = set(), set()
    count = matches = 0
    for count, line in enumerate(lines, 1):
        require(re.fullmatch(r"[\da-fA-F]{64,256}", line.strip()), f"invalid ICC record {count}")
        data = bytes.fromhex(line)
        service, command = data[1], int.from_bytes(data[2:4], "little")
        size = data[13]
        require(data[0] == 0x42 and data[4:6] == b"\x03\x00"
                and int.from_bytes(data[8:10], "little") == len(data)
                and int.from_bytes(data[10:12], "little") == sum(data[:10]) + sum(data[12:])
                and size >= 4 and len(data) == max(32, size + 12) and not any(data[size+12:]),
                f"invalid ICC framing at record {count}")
        sizes.add(size)
        commands.add((service, command))
        matches += any((service, command) == (q["service"], q["command"]) for q in queries)
    require(count, "missing mailbox records")
    return {"records": count, "programBytes": sorted(sizes),
            "requests": [dict(service=s, command=c) for s, c in sorted(commands)],
            "serviceAndCommandMatches": matches, "hardwareVerified": False}


def _named_tsv(path):
    """Parse the 14.22 ea/name/size/thunk TSV into address -> name."""
    result = {}
    with path.open(encoding="utf-8") as file:
        next(file, None)
        for line in file:
            fields = line.rstrip("\r\n").split("\t")
            if len(fields) >= 2 and re.fullmatch(r"0x[0-9a-fA-F]+", fields[0]):
                result[fields[0].lower()] = fields[1]
    return result


def kernel(root, mailbox=None):
    """Count literal dispatch cases. This does not verify a binary or infer driver availability."""
    decomp = root / "details/kernel-decomp/decomp_ioctl"
    require(decomp.is_dir(), "missing decomp_ioctl tree")
    ioctls, dispatch, versions, reviewed = {}, {}, {}, {}
    target_re = re.compile(r"\b((?:ref_|hdmi_|icc_|sce_|avctl_|set_|get_|config_|DisplayArbiter|FUN_)[A-Za-z0-9_]+)\(")
    for name, group in _IOCTL_GROUPS.items():
        path = decomp / name
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        if hashlib.sha256(text.encode()).hexdigest() == _REVIEWED[name]:
            reviewed[name] = text
        version = re.search(r"PS5 kernel (\d+\.\d+)", text[:256])
        versions[name] = version[1] if version else None
        values = set()
        source = _SOURCE_NOISE.sub(" ", text)
        branches = list(_IOCTL_BRANCH.finditer(source))
        for i, match in enumerate(branches):
            value = int(match["value"], 16)
            # Include IOC_VOID (no argument), as well as in/out calls.
            if value >> 29 not in (1, 2, 4, 6) or (value >> 8) & 255 != group:
                continue
            values.add(value)
            # Retain only a direct call in the first statement. Never
            # carry a match through a default, return, break or nested guard.
            stop = branches[i+1].start() if i+1 < len(branches) else len(source)
            statement = re.split(r"[;}]|\b(?:else|case|default|if|while|goto|switch)\b",
                                 source[match.end():stop], 1)[0]
            for target in target_re.finditer(statement):
                dispatch.setdefault(hex(value), []).append(target[1])
        ioctls[name] = [hex(value) for value in sorted(values)]
    require(any(ioctls.values()), "no explicit display ioctl cases in decomp_ioctl")
    names = {}
    tsv = root / "findings/kernel-14.22-function-names.tsv"
    if tsv.is_file():
        names.update(_named_tsv(tsv))

    def resolve(target):
        if re.fullmatch(r"FUN_[0-9a-fA-F]+", target):
            return {"name": names.get("0x" + target[4:].lower(), ""), "symbol": target}
        return {"name": "", "symbol": target}

    dispatch = {key: sorted((resolve(target) for target in set(targets)),
                            key=lambda item: item["symbol"]) for key, targets in dispatch.items()}
    hdmi_named = sorted({value for value in names.values() if value and (
        "hdmi" in value.lower() or "icc" in value.lower() or "avctl" in value.lower())})
    details = _display_dispatch(reviewed, resolve)
    if mailbox is not None:
        with mailbox.open(encoding="ascii") as records:
            details["mailbox"] = compare_mailbox(records, details.get("iccHdmiQueries"))
    return {**details, "libraries": sorted(ioctls), "sourceFirmware": versions,
            "missingSources": sorted(set(_IOCTL_GROUPS) - ioctls.keys()),
            "nameMapPresent": bool(names), "ioctlCounts": {k: len(v) for k, v in ioctls.items()},
            "ioctls": ioctls, "dispatchTargets": dispatch,
            "namedHdmiFunctions": len(hdmi_named),
            "namedSubset": hdmi_named,
            "vendorLike": sorted(n for n in hdmi_named
                                 if re.search(r"vsif|dolby|vendor|infoframe|packet|metadata|hdr|allm|link|signal",
                                              n, re.I)),
            "submissionLike": sorted(n for n in hdmi_named
                                     if re.search(r"submit|send|write|set|enqueue|transmit|pack|config", n, re.I)),
            "vsifLike": sorted(n for n in hdmi_named if re.search(r"vsif|dolby", n, re.I)),
            "hdmiDataIoctl": ("0xc0088d0b" if "0xc0088d0b" in ioctls.get("ioctl__hdmi.c", [])
                              else None)}


def catalogue(root):
    """Reproduce the name search on a local public JSONL catalogue, without loading code."""
    def lines(path):
        with path.open(encoding="utf-8") as file:
            for line in file:
                yield json.loads(line)
    names = [row["name"] for row in lines(root / "data/verified-name-map.jsonl")]
    direct = re.compile(r"infoframe|vsif|dolbyvision|vendorspecific|hdmi.*packet|packet.*hdmi|"
                        r"(?:set|get|enable|disable)allm(?![a-z])", re.I)
    # A system module ID can survive in the registry without an exported
    # library. Search every library, including unnamed entries, for the one
    # identifier in the PS4 5.05 libSceDolbyVision record (vendor-path.md).
    # Keep historical forwarders separate from confirmed PS5 exports.
    inventory, records, files = {}, [], set()
    for folder, confirmed in (("firmware-13.60", True), ("historical-3.20-only", False)):
        matches, total, libraries = [], 0, 0
        for path in sorted((root / "data" / folder).glob("*.jsonl")):
            libraries += 1
            for row in lines(path):
                if row["firmware_13_60_export_confirmed"] is not confirmed:
                    continue
                total += 1
                library = row["library"]
                if confirmed and (library.startswith("libSceVideoOut") or library == "libSceAvSetting"):
                    records.append(row)
                    files.add(path)
                if (row["nid"] == "90q+kTvx-NE" or "dolbyvision" in library.lower() or
                        direct.search(row["name"] or "")):
                    matches.append({key: row[key] for key in ("library", "nid", "name", "signature_status")})
        inventory[folder] = {"files": libraries, "records": total, "candidates": matches}
    require(names and records, "missing name map or firmware records")
    ids = {row["nid"] for row in records}
    known = {row["nid"] for row in records if row["name_status"] == "verified_nid_binding" and row["name"]}
    icc = [name for name in names if name.startswith("sceKernelIcc")]
    return {"inventory": inventory, "nameMapRows": len(names), "directNameMatches": sorted(n for n in names if direct.search(n)),
            "iccNames": len(icc), "iccDisplayMatches": sorted(n for n in icc if re.search(
                r"hdmi|display|monitor|video|i2c", n, re.I)), "libraries": len(files), "records": len(records),
            "distinctIds": len(ids), "named": len(known), "unresolved": len(ids - known),
            "signatureStates": sorted({row["signature_status"] for row in records}),
            "metadataNames": sorted({r["name"] for r in records if "metadata" in (r["name"] or "").lower()})}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("reference", "sequence", "compare", "sony-control", "rehearsal", "session", "onboard", "catalogue", "kernel", "readiness", "scanout", "burst", "record"))
    parser.add_argument("input", type=Path)
    parser.add_argument("--mailbox", type=Path, help="compare reference.cpp --mailbox output with ICC HDMI")
    capture = parser.add_mutually_exclusive_group()
    capture.add_argument("--index", type=Path, help="compact capture written by record")
    capture.add_argument("--rgb", type=Path, help="unscaled active RGB24 picture(s) from the analyzer")
    parser.add_argument("--windows", type=Path, help="three synchronized off/on/off capture samples")
    parser.add_argument("--require-realtime", choices=REHEARSAL_CLIPS,
                        help="require uninterrupted playback at the specified receiver kit cadence")
    parser.add_argument("--require-fel", action="store_true",
                        help="require every unique retired picture to use Profile 7 FEL reconstruction")
    parser.add_argument("--require-automatic", action="store_true",
                        help="reject manually armed onboard sessions")
    parser.add_argument("--trace", type=Path, help="complete per-refresh analyzer JSONL")
    parser.add_argument("--carrier-prefixes", type=Path, help="46,080 active RGB bytes per refresh")
    parser.add_argument("--refresh", type=Fraction, help="measured link rate, e.g. 60000/1001")
    args = parser.parse_args()
    if args.mailbox and args.operation != "kernel":
        parser.error("--mailbox needs kernel")
    continuous = (args.trace, args.carrier_prefixes, args.refresh)
    if any(item is not None for item in continuous) and not (
            all(continuous) and args.operation == "onboard" and args.require_realtime):
        parser.error("use --trace, --carrier-prefixes and --refresh together with onboard --require-realtime")
    if args.require_realtime and args.operation not in ("rehearsal", "session", "onboard"):
        parser.error("--require-realtime needs rehearsal, session or onboard")
    if args.require_fel and args.operation not in ("rehearsal", "session", "onboard"):
        parser.error("--require-fel needs rehearsal, session or onboard")
    if args.require_automatic and args.operation != "onboard":
        parser.error("--require-automatic needs onboard")
    if bool(args.windows) != (args.operation in ("sony-control", "onboard")):
        parser.error("use --windows only and always with sony-control or onboard")
    if args.index and args.operation != "burst":
        parser.error("--index is only valid for burst")
    if bool(args.rgb or args.index) != (args.operation in ("scanout", "burst", "record")):
        parser.error("scanout and record need --rgb, burst needs --rgb or --index")
    try:
        if args.operation == "record":
            report = record(args.input, args.rgb)
        elif args.operation == "catalogue":
            report = catalogue(args.input)
        elif args.operation == "kernel":
            report = kernel(args.input, args.mailbox)
        else:
            raw = json.loads(args.input.read_text(encoding="utf-8"))
            if args.operation == "readiness":
                report = readiness(raw)
            elif args.operation == "session":
                report = session(raw, args.require_realtime)
            elif args.operation == "sony-control":
                report = sony_control(raw, json.loads(args.windows.read_text(encoding="utf-8")))
            elif args.operation == "onboard":
                windows = json.loads(args.windows.read_text(encoding="utf-8"))
                if args.trace:
                    with args.trace.open("rb") as trace, args.carrier_prefixes.open("rb") as prefixes:
                        report = onboard_trace(raw, windows, args.require_realtime, trace, prefixes,
                                               args.refresh, args.require_automatic)
                else:
                    report = onboard(raw, windows, args.require_realtime, args.require_automatic)
            elif args.operation == "rehearsal":
                report = rehearsal(raw, args.require_realtime)
            elif args.operation == "burst":
                report = burst(raw, args.rgb, index=args.index)
            elif args.operation == "scanout":
                report = scanout(raw, args.rgb)
            else:
                report = {"reference": reference, "sequence": sequence, "compare": compare}[args.operation](raw)
        if args.require_fel:
            require_fel(report)
    except (ValueError, TypeError, KeyError, OSError, OverflowError, RecursionError) as error:
        parser.error(str(error))
    print(json.dumps(report, sort_keys=True))
