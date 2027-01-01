# SPDX-License-Identifier: GPL-3.0-or-later
import hashlib
import io
import json
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from ps5.hdmi import vendor_path as vp


class VendorPath(unittest.TestCase):
    avi = bytes.fromhex("82020de600200861000000000000000000")
    vsif = bytes.fromhex("81011b4b46d00002") + bytes(23)
    forum = "8101057dd85dc40102"

    def test_catalogue_tracks_unnamed_exports_outside_videoout_and_separates_history(self):
        with TemporaryDirectory() as tmp:
            data = Path(tmp) / "data"
            firmware = data / "firmware-13.60"
            history = data / "historical-3.20-only"
            firmware.mkdir(parents=True)
            history.mkdir()
            (data / "verified-name-map.jsonl").write_text('{"name":"sceVideoOutOpen"}')
            base = dict(library="libSceVideoOut", name="sceVideoOutOpen", nid="open",
                        name_status="verified_nid_binding", signature_status="unknown",
                        firmware_13_60_export_confirmed=True)
            (firmware / "libscevideoout-a.jsonl").write_text(json.dumps(base))
            other = dict(base, library="other", nid="90q+kTvx-NE", name=None, name_status="unknown")
            (firmware / "other-b.jsonl").write_text(json.dumps(other))
            old = dict(other, library="libSceDolbyVision", nid="old", firmware_13_60_export_confirmed=False)
            (history / "old-c.jsonl").write_text(json.dumps(old))
            report = vp.catalogue(Path(tmp))
            self.assertEqual(report["records"], 1)
            self.assertEqual(report["directNameMatches"], [])
            current = report["inventory"]["firmware-13.60"]
            self.assertEqual(current["records"], 2)
            self.assertEqual([c["nid"] for c in current["candidates"]], ["90q+kTvx-NE"])
            earlier = report["inventory"]["historical-3.20-only"]
            self.assertEqual([c["nid"] for c in earlier["candidates"]], ["old"])

    def control(self, vsifs, **other):
        off = dict(avi=self.avi.hex(), vsifs=[])
        return vp.compare([off, dict(avi=self.avi.hex(), vsifs=vsifs, **other), off])

    def onboard_measurements(self):
        run = dict(schema=1, dvControllerBound=True, dvBridgeOnboard=True, dvBridgeConsoleVsif=True,
                   dvBridgeRehearsal=False, dvBridgeAutomatic=True, dvBridgeModelEnabled=False,
                   dvBridgeModelRevealed=False, dvBridgeModelRestored=False, dvBridgeStatus="Stopped",
                   dvIccRequests=5, dvIccReplies=5, dvIccError="None", dvIccRemoteStatus=0, dvIccStale=0,
                   dvIccNotifications=1, dvIccPolled=0, dvIccLastId=65535, dvBridgeShown=240,
                   dvBridgeQueued=240, dvBridgeProfile=8, dvBridgeVic=97, dvBridgeMarker="519",
                   dvBridgeHeld=279, dvBridgeSkipped=0, dvBridgeDirectRequested=True,
                   dvBridgeDirectOffered=True, dvBridgeDirectFrames=239, dvBridgeDirectRc=0,
                   dvBridgeSpanUs=9958333, dvBridgeSourceUs=9958333, dvBridgeLongestGapUs=41667,
                   dvBridgeMinIntervalUs=41666, dvBridgeMaxIntervalUs=41667, dvBridgeOverInterval=0,
                   dvBridgeMissedNextPts=0, dvBridgeMaxEarlyUs=0, dvBridgeMaxLateUs=0)
        off = dict(avi=self.avi.hex(), vsifs=[])
        active = dict(off, vsifs=[self.vsif.hex()], bits=8, drm=None)
        return run, [off, active, off]

    def test_automatic_history_survives_handback_without_claiming_current_readiness(self):
        run, windows = self.onboard_measurements()
        self.assertIsNone(vp.onboard(run, windows)["automaticHistory"])
        history = dict(dvOfferGeneration="9007199254740997", dvOfferEdidBytes=256,
                       dvFirstAcceptedMarker="280", dvFirstAcceptedReplies=3)
        stopped = dict(run, **history, dvControllerReady=False)
        result = vp.onboard(stopped, windows, automatic=True)
        self.assertEqual(result["automaticHistory"], dict(generation="9007199254740997",
                         edidBytes=256, firstMarker="280", firstReplies=3))
        self.assertFalse(result["rasterVerified"])
        for key in history:
            with self.subTest(missing=key), self.assertRaises(ValueError):
                vp.onboard({k: v for k, v in stopped.items() if k != key}, windows)
        for change in (dict(dvBridgeAutomatic=False), dict(dvOfferGeneration="0"),
                       dict(dvOfferGeneration=str(1 << 64)), dict(dvOfferGeneration=7),
                       dict(dvOfferEdidBytes=255), dict(dvFirstAcceptedMarker="281"),
                       dict(dvFirstAcceptedMarker="0"), dict(dvFirstAcceptedReplies=5)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                vp.onboard(dict(stopped, **change), windows)

    def test_session_requires_complete_automatic_telemetry_without_wire_claims(self):
        run, _ = self.onboard_measurements()
        run.update(dvOfferGeneration="19", dvOfferEdidBytes=256, dvFirstAcceptedMarker="10",
                   dvFirstAcceptedReplies=3, dvDriverStartupFirmware=0x13600007,
                   dvDriverFirmwareStatus="eligible", dvIccManaged=True, dvIccDriverCalls=5,
                   dvIccDriverResult=0, dvIccNotifications=0, dvControllerReady=False)
        for version in (0x14000000, 0x14100000, 0x14200000, 0x14220000):
            current = dict(run, dvDriverStartupFirmware=version)
            self.assertFalse(vp.session(current, "p8-10s")["hardwareVerified"])
            with self.assertRaises(ValueError):
                vp.session(dict(current, dvDriverFirmwareStatus="unsupported"))
        report = vp.session(run, "p8-10s")
        self.assertTrue(report["automatic"] and report["consoleVsifSubmitted"])
        for field in ("hardwareVerified", "packetTransition", "rasterVerified"):
            self.assertFalse(report[field])
        for changes in (dict(dvBridgeRehearsal=True), dict(dvBridgeAutomatic=False),
                        dict(dvIccReplies=4), dict(dvIccDriverResult=1), dict(simulated=True),
                        dict(dvBridgeStatus="Playing"), dict(dvFirstAcceptedReplies=0)):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                vp.session(dict(run, **changes))
        for keys in (("dvIccDriverCalls", "dvIccDriverResult"),
                     ("dvDriverStartupFirmware", "dvDriverFirmwareStatus"),
                     ("dvOfferGeneration", "dvOfferEdidBytes", "dvFirstAcceptedMarker", "dvFirstAcceptedReplies")):
            with self.assertRaises(ValueError):
                vp.session({k: v for k, v in run.items() if k not in keys})

    def test_fel_evidence_tracks_unique_pictures_in_this_run(self):
        run, windows = self.onboard_measurements()
        run.update(dvBridgeProfile=7, felReconstructed=9999, felBase=1)
        legacy = vp.onboard(run, windows)
        self.assertIsNone(legacy["felPictures"])
        with self.assertRaises(ValueError):
            vp.require_fel(legacy)
        for count in (0, 1, 239, 240):
            report = vp.onboard(dict(run, dvBridgeFelShown=count), windows)
            self.assertEqual(report["felPictures"], count)
            if count == 240:
                vp.require_fel(report)
            else:
                with self.assertRaises(ValueError):
                    vp.require_fel(report)
        for count in (-1, 241, True, 0.0, None):
            with self.assertRaises(ValueError):
                vp.onboard(dict(run, dvBridgeFelShown=count), windows)
        for profile in (5, 8):
            with self.assertRaises(ValueError):
                vp.onboard(dict(run, dvBridgeProfile=profile, dvBridgeFelShown=1), windows)

    def test_require_fel_cli_rejects_mel_even_with_prior_reconstruction(self):
        run, _ = self.onboard_measurements()
        run.update(dvBridgeProfile=7, dvBridgeRehearsal=True, dvBridgeOnboard=False,
                   dvBridgeAutomatic=False, dvBridgeConsoleVsif=False, dvBridgeModelEnabled=True,
                   dvBridgeModelRevealed=True, dvBridgeModelRestored=True, dvIccLastId=2,
                   dvIccNotifications=0, dvIccPolled=1, felReconstructed=240)
        with TemporaryDirectory() as folder:
            source = Path(folder) / "playback.json"
            command = [sys.executable, "-B", vp.__file__, "rehearsal", str(source), "--require-fel"]
            for count in (240, 0):
                source.write_text(json.dumps(dict(run, dvBridgeFelShown=count)))
                check = subprocess.run(command, capture_output=True, text=True)
                if count:
                    self.assertEqual(check.returncode, 0, check.stderr)
                    result = json.loads(check.stdout)
                    self.assertEqual(result["felPictures"], 240)
                    self.assertFalse(result["hardwareVerified"])
                else:
                    self.assertEqual(check.returncode, 2)
                    self.assertIn("expected FEL reconstruction", check.stderr)

    def test_continuous_capture_matches_retired_metadata_through_rollover(self):
        from test_hdmi_capture import AVI, VENDOR, capture, samples
        run, windows = self.onboard_measurements()
        # zlib CRC over 240 records (ID mod 16, 00 52, L1 with body[1] = index).
        run.update(dvBridgeMetadataCrc32=0x285019b7, dvBridgeMetadataChanges=239)
        rows = list(samples("standard-dv", count=600))
        for row in rows:
            row.update(aviIsland=AVI, vsifIsland=VENDOR)
        rgb = io.BytesIO()
        for i in range(240):
            rgb.write(capture(i % 16, i) * (3 if i % 2 == 0 else 2))

        def match(probe, records):
            trace = io.StringIO("".join(json.dumps(row) + "\n" for row in records))
            rgb.seek(0)
            return vp.onboard_trace(probe, windows, "p8-10s", trace, rgb, 60, automatic=True)

        result = match(run, rows)
        self.assertTrue(result["continuousSignalMatched"])
        self.assertEqual(result["capture"]["islandRefreshes"], 600)
        self.assertFalse(result["hardwareVerified"] or result["rasterVerified"])
        for bad in (dict(dvBridgeMetadataChanges=238), dict(dvBridgeMetadataCrc32=42)):
            with self.assertRaisesRegex(ValueError, "differs from retired"):
                match(dict(run, **bad), rows)
        for changes in (dict(simulated=True), dict(vsifIsland=None, vsif=None), dict(vsifs=[]),
                        dict(aviIsland=None), dict(picture=122)):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                match(run, rows[:300] + [dict(rows[300], **changes)] + rows[301:])
        rgb.truncate(599 * vp.PREFIX_BYTES)
        with self.assertRaisesRegex(ValueError, "incomplete"):
            match(run, rows[:-1])

    def test_onboard_requires_a_real_controller_and_matching_transition(self):
        run, windows = self.onboard_measurements()
        off, active, _ = windows
        result = vp.onboard(run, windows, "p8-10s", automatic=True)
        self.assertTrue(result["automatic"] and result["packetTransition"] and result["consoleVsifSubmitted"])
        self.assertFalse(result["hardwareVerified"] or result["rasterVerified"] or result["simulatedController"])
        for vic in (93, 95, 96, 97):
            legacy = dict(run, dvBridgeVic=vic, dvHdmi14b=True, dvIccManaged=True, dvIccNotifications=0)
            signal = vp.hdmi14(vic)
            # Ordinary 4K24 HDMI VIC signaling must not be mistaken for
            # the extended HDMI 1.4b Dolby packet with the same prefix.
            short = vp.checked_frame(bytes.fromhex("810105"), signal[4:9])
            avi = vp.checked_frame(bytes.fromhex("82020d"), bytes([0, 32, 8, 0 if vic <= 95 else vic])+bytes(9))
            before = dict(avi=avi.hex(), vsifs=[short.hex()] if vic <= 95 else [])
            during = dict(active, avi=avi.hex(), vsifs=[signal.hex()])
            capture = [before, during, before]
            checked = vp.onboard(legacy, capture, automatic=True)
            self.assertTrue(checked["driverManaged"] and checked["hdmi14b"])
            reported = dict(legacy, dvIccDriverCalls=5, dvIccDriverResult=0)
            self.assertTrue(vp.onboard(reported, capture)["driverManaged"])
            self.assertFalse(vp.compare([before]*3)["dolbyControl"])
            for bad in (dict(legacy, dvHdmi14b=False), dict(legacy, dvIccPolled=1),
                        dict(reported, dvIccDriverCalls=6), dict(reported, dvIccDriverResult=-1),
                        dict(reported, dvIccManaged=False), dict(legacy, dvIccDriverCalls=5),
                        dict(legacy, dvIccManaged=1), dict(legacy, dvIccNotifications=1)):
                with self.assertRaises(ValueError):
                    vp.onboard(bad, capture)
            for bad in (dict(during, vsifs=[self.vsif.hex()]), dict(during, vsifs=[short.hex()]),
                        dict(during, vsifs=[vp.hdmi14(97 if vic==93 else 93).hex()]),
                        dict(during, bits=10), dict(during, vsifIsland=None)):
                with self.assertRaises(ValueError):
                    vp.onboard(legacy, [before, bad, before])
        current = dict(run, dvDriverStartupFirmware=0x13600007, dvDriverFirmwareStatus="eligible")
        self.assertEqual(vp.onboard(current, windows)["driverFirmwareStatus"], "eligible")
        with self.assertRaises(ValueError):
            vp.onboard(dict(run, dvDriverStartupFirmware=0x14220000,
                            dvDriverFirmwareStatus="unsupported"), windows)
        manual = dict(run, dvBridgeAutomatic=False)
        self.assertFalse(vp.onboard(manual, windows)["automatic"])
        for changes in (dict(simulated=True), dict(dvBridgeOnboard=False), dict(dvBridgeAutomatic=False),
                        dict(dvBridgeModelEnabled=True), dict(dvBridgeRehearsal=True), dict(dvIccStale=1),
                        dict(dvBridgeConsoleVsif=False), dict(dvBridgeStatus="Playing"), dict(dvIccReplies=4),
                        dict(dvBridgeVic=93), dict(dvControllerBound=False), dict(dvIccRemoteStatus=1),
                        dict(dvBridgeSkipped=1), dict(dvIccLastId=65536), dict(dvIccPolled=7)):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                vp.onboard(dict(run, **changes), windows, "p8-10s", automatic=True)
        for bad in (dict(active, simulated=True), dict(active, vsifs=[]), dict(active, bits=10),
                    dict(active, vsifs=[self.forum, self.vsif.hex()]), dict(active, vsifIsland=None),
                    dict(active, drm="00"), {k: v for k, v in active.items() if k != "drm"}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                vp.onboard(run, [off, bad, off])
        for bad in ([active, active, off], [off, active, active], [off, active],
                    [dict(off, vsifIsland=None), active, off]):
            with self.assertRaises(ValueError):
                vp.onboard(run, bad)

    def test_rehearsal_cannot_prove_a_signal(self):
        run = dict(schema=1, dvBridgeRehearsal=True, dvBridgeOnboard=False, dvBridgeConsoleVsif=False,
                   dvBridgeModelEnabled=True, dvBridgeModelRevealed=True, dvBridgeModelRestored=True,
                   dvBridgeStatus="Complete", dvBridgeShown=2880, dvBridgeVic=97, dvBridgeProfile=7,
                   dvBridgeQueued=2881, dvBridgeMarker="9007199254740995", dvBridgeSpanUs=120078292,
                   dvBridgeSourceUs=120078292, dvBridgeLongestGapUs=50000, dvBridgeOverInterval=1,
                   dvBridgeDirectRequested=True, dvBridgeDirectOffered=True, dvBridgeDirectRc=0,
                   dvBridgeDirectFrames=2879, dvBridgeHeld=2, dvBridgeSkipped=1)
        result = vp.rehearsal(run)
        self.assertTrue(result["fullRun"])
        self.assertFalse(result["mailboxExercised"])
        framed = dict(run, dvControllerBound=False, dvIccError="None", dvIccLastId=2,
                      dvIccRequests=5, dvIccReplies=5, dvIccNotifications=0, dvIccStale=0,
                      dvIccRemoteStatus=0, dvIccPolled=1)
        self.assertTrue(vp.rehearsal(framed)["mailboxExercised"])
        self.assertTrue(vp.rehearsal(dict(framed, dvHdmi14b=True))["hdmi14b"])
        for change in (dict(dvHdmi14b=1), dict(dvIccManaged=True)):
            with self.assertRaises(ValueError):
                vp.rehearsal(dict(framed, **change))
        paced = dict(framed, dvBridgeSkipped=0, dvBridgeMissedNextPts=0, dvBridgeMinIntervalUs=41708,
                     dvBridgeMaxIntervalUs=41709, dvBridgeMaxLateUs=8342, dvBridgeMaxEarlyUs=0)
        self.assertNotIn("missedNextPts", result)
        self.assertEqual(vp.rehearsal(paced, "p7-120s")["maxLateUs"], 8342)
        stalled = dict(paced, dvBridgeMissedNextPts=1, dvBridgeMaxLateUs=52000, dvBridgeLongestGapUs=93708)
        self.assertEqual(vp.rehearsal(stalled)["elapsedMinusSourceUs"], 0)
        for invalid in (framed, stalled, dict(paced, dvBridgeSkipped=1), dict(paced, dvBridgeProfile=8),
                        dict(paced, dvBridgeMaxEarlyUs=41709), dict(paced, dvBridgeMinIntervalUs=40000),
                        dict(paced, dvBridgeMaxLateUs=41709), dict(paced, dvBridgeSourceUs=120078290)):
            with self.assertRaises(ValueError):
                vp.rehearsal(invalid, "p7-120s")
        for key in ("MissedNextPts", "MinIntervalUs", "MaxIntervalUs", "MaxLateUs", "MaxEarlyUs"):
            with self.assertRaises(ValueError):
                vp.rehearsal({k: v for k, v in paced.items() if k != "dvBridge"+key})
        for profile, ticks in ((7, 1001000), (8, 1000000)):
            span = round(239*ticks/24)
            clip = dict(paced, dvBridgeShown=240, dvBridgeDirectFrames=239, dvBridgeStatus="Stopped",
                        dvBridgeProfile=profile, dvBridgeSpanUs=span, dvBridgeSourceUs=span,
                        dvBridgeMinIntervalUs=ticks//24, dvBridgeMaxIntervalUs=ticks//24+1)
            name = f"p{profile}-10s"
            self.assertEqual(vp.rehearsal(clip, name)["realtimeFixture"], name)
        for key in ("dvControllerBound", "dvIccRequests", "dvIccReplies", "dvIccError",
                    "dvIccLastId", "dvIccPolled", "dvIccStale", "dvIccRemoteStatus", "dvIccNotifications"):
            with self.assertRaises(ValueError):
                vp.rehearsal({k: v for k, v in framed.items() if k != key})
            with self.assertRaises(ValueError):
                vp.rehearsal(dict(framed, **{key: 9}))
        self.assertEqual(result["picturesPerSecond"], 23.976)
        self.assertFalse(result["hardwareVerified"] or result["consoleVsifSubmitted"])
        fallback = dict(run, dvBridgeDirectRc=-3, dvBridgeDirectFrames=0)
        self.assertEqual(vp.rehearsal(fallback)["registrationResult"], -3)
        short = dict(fallback, dvBridgeShown=24, dvBridgeStatus="Stopped",
                     dvBridgeSpanUs=959292, dvBridgeSourceUs=959292)
        self.assertFalse(vp.rehearsal(short)["fullRun"])
        for change in (dict(dvBridgeOnboard=True), dict(dvBridgeConsoleVsif=True),
                       dict(dvBridgeModelRestored=False), dict(dvBridgeShown=1),
                       dict(dvBridgeDirectRc=1), dict(dvBridgeDirectOffered=False),
                       dict(dvBridgeDirectFrames=2881), dict(dvBridgeLongestGapUs=3),
                       dict(dvBridgeMarker="18446744073709551616"), dict(dvBridgeSpanUs=0),
                       dict(dvBridgeStatus="Frame lost"), dict(dvBridgeRehearsal=1)):
            with self.assertRaises(ValueError):
                vp.rehearsal(dict(run, **change))

    def test_allm_vs_avi_content(self):
        self.assertTrue(self.control([self.forum])["allmControl"])
        game = vp.checked_frame(self.avi[:3], bytes.fromhex("0020886130") + bytes(8))
        obs = vp.observation(dict(avi=game.hex(), vsifs=[]))
        self.assertEqual(obs["content"], 3)
        self.assertFalse(obs["allm"])

    def test_sony_request_and_reception_are_independent(self):
        control = dict(complete=True, dolbyVsifSubmitted=False, hardwareVerified=False,
                       firmware=0x14220000, vic=97, hdmiError=0, controlError=0, offError=0,
                       acknowledged=3, offMs=247, onMs=2255, restoredMs=4262, endMs=6291)
        probe = dict(schema=1, sonyHdmi=control)
        rows = [dict(avi=self.avi.hex(), vsifs=[], elapsedMs=t) for t in (1000, 3000, 5000)]
        self.assertFalse(vp.sony_control(probe, rows)["allmObserved"])
        rows[1]["vsifs"] = [self.forum]
        for firmware in (0x13600000, 0x14220000):
            result = vp.sony_control(dict(probe, sonyHdmi=dict(control, firmware=firmware)), rows)
            self.assertTrue(result["driverAcknowledged"] and result["allmObserved"])
            self.assertFalse(result["hardwareVerified"] or result["dolbyVsifSubmitted"])
        for change in (dict(complete=False), dict(controlError=13), dict(offError=5), dict(vic=93),
                       dict(firmware=0x13600001), dict(firmware=0x14220001), dict(firmware=0x14230000),
                       dict(onMs=250), dict(acknowledged=2)):
            with self.assertRaises(ValueError):
                vp.sony_control(dict(probe, sonyHdmi=dict(control, **change)), rows)
        for change in (dict(elapsedMs=2010), dict(vsifs=[self.vsif.hex()]), dict(elapsedMs=5000)):
            with self.assertRaises(ValueError):
                vp.sony_control(probe, [rows[0], dict(rows[1], **change), rows[2]])

    def test_unknown_is_not_absence(self):
        result = self.control([self.vsif.hex()], bridge=self.vsif.hex())
        self.assertTrue(result["dolbyControl"])
        self.assertEqual(result["path"], "inconclusive")
        self.assertFalse(result["hardwareVerified"])
        observed = self.control([self.vsif.hex()], bridge=self.vsif.hex(), gsp3=None)
        self.assertEqual(observed["path"], "consistent with converter insertion")
        self.assertFalse(observed["hardwareVerified"])

    def test_dp_translation_and_collision(self):
        vsif = bytes.fromhex("00811d4c011b46d00002") + bytes(26)
        avi = bytes.fromhex("00821d4c020d00200861") + bytes(26)
        self.assertEqual(vp.sdp(self.vsif), vsif)
        self.assertEqual(vp.sdp(self.avi), avi)
        dp = dict(gsp3=vsif.hex(), gsp6=avi.hex())
        observed = self.control([self.vsif.hex()], bridge=None, **dp)
        self.assertEqual(observed["path"], "consistent with DP translation")
        both = self.control([self.vsif.hex()], bridge=self.vsif.hex(), **dp)
        self.assertEqual(both["path"], "both paths carry the packet")
        for bad in (vsif[:-1], vsif[:-1]+b"\1", b"\x81"+vsif[1:], vsif[:4]+b"\2"+vsif[5:]):
            with self.assertRaises(ValueError):
                vp.from_sdp(bad)

    def test_wrong_oui_payload_drop_and_replacement(self):
        dv = self.vsif
        other = vp.checked_frame(dv[:3], dv[4:-1]+b"\1")
        self.assertFalse(self.control([other.hex()])["dolbyControl"])
        self.assertFalse(self.control([self.forum], bridge=dv.hex())["dolbyControl"])
        self.assertFalse(self.control([], bridge=dv.hex())["dolbyControl"])
        self.assertEqual(self.control([self.forum, dv.hex()], bridge=dv.hex(), gsp3=None)["path"],
                         "inconclusive")
        on = dict(avi=self.avi.hex(), vsifs=[dv.hex()])
        self.assertFalse(vp.compare([on, on, on])["dolbyControl"])
        for bad in (dv[1:9], dv[:8], dv[:3]+b"\0"+dv[4:], dv[:-1], dv+b"\0"):
            with self.assertRaises(ValueError):
                self.control([bad.hex()])

    def test_timing_or_sample_loss(self):
        row = dict(avi=self.avi.hex(), vsifs=[])
        changed = vp.checked_frame(self.avi[:3], bytes.fromhex("0020085d") + bytes(9))
        for bad in (dict(avi=changed.hex(), vsifs=[]), dict(avi=self.avi.hex()),
                    dict(avi=self.avi.hex(), vsifs=[self.forum]*2)):
            with self.assertRaises(ValueError):
                vp.compare([row, bad, row])

    def test_reference_requires_live_edid_stable_flip_and_exact_bytes(self):
        sample = dict(vic=97)
        link = dict(active=sample, beforeFlip=sample, afterFlip=sample,
                    referenceTimingMatches=1, dolbyVsifSubmitted=0)
        packet = dict(vic=97, avi=list(self.avi), vendor=list(self.vsif))
        probe = dict(dvReferenceVic=97, dvLiveInfoFrames=[packet], dvEdidLiveRead=2, dvEdidLive=6,
                     dvTiledVerified=1, dvCarrierState=7, dvCarrierWidth=3840, dvCarrierHeight=2160,
                     dvReferencePts="0", dvReferenceRgbCrc32=1, videoOutLink=link)
        self.assertEqual(vp.reference(probe)["flava3Bank"], self.vsif.hex())
        for error in (dict(videoOutLink=dict(link, afterFlip=dict(vic=93))),
                      dict(videoOutLink=dict(link, referenceTimingMatches=0)),
                      dict(dvEdidLiveRead=0), dict(dvTiledVerified=0), dict(dvLiveInfoFrames=[packet]*2),
                      dict(dvLiveInfoFrames=[dict(packet, vendor=list(self.vsif[:-1]))])):
            with self.assertRaises(ValueError):
                vp.reference(dict(probe, **error))

    def test_kernel_inventory_parses_ioctl_dispatch(self):
        hdmi = """// ioctl__hdmi @ ffffffff80d82250  (PS5 kernel 14.22)
int ioctl__hdmi(undefined8 a, long cmd, uint *arg) {
  int i = -0x7fc8ffff;
  if (cmd == 0xc0088d0b) { return FUN_ffffffff808e13e0(*(undefined8 *)arg); }
  if (cmd == 0xc01e8d02) { return FUN_ffffffff806c0330(arg); }
  if (cmd == 0xc0028d29) { i = ref_setAllmVerde((ushort)*arg); }
  return i;
}
"""
        icc = """// ioctl__icc_hdmi @ ffffffff80d00970
ulong ioctl__icc_hdmi(undefined8 a, long cmd, undefined1 *arg) {
  if (cmd == 0x4001c301) { return 4; }
  if (cmd == 0xc401c302) { return 8; }
  return 0x4e;
}
"""
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            decomp = root / "details/kernel-decomp/decomp_ioctl"
            decomp.mkdir(parents=True)
            (decomp / "ioctl__hdmi.c").write_text(hdmi, encoding="utf-8")
            (decomp / "ioctl__icc_hdmi.c").write_text(icc, encoding="utf-8")
            tsv = root / "findings"
            tsv.mkdir(parents=True)
            (tsv / "kernel-14.22-function-names.tsv").write_text(
                "ea\tname\tsize\tthunk\n"
                "0xffffffff808e13e0\tsceKernelCopyout\t99\t0\n"
                "0xffffffff806c0330\thdmi_config_video_timing\t1369\t0\n"
                "0xffffffff806c0d80\thdmi_hdcp_apply_mode_change\t0\t0\n"
                "0xffffffff806c0d70\thdmi_set_allm_verde\t0\t0\n",
                encoding="utf-8")
            report = vp.kernel(root)
        self.assertEqual(report["ioctlCounts"]["ioctl__hdmi.c"], 3)
        self.assertEqual(report["ioctlCounts"]["ioctl__icc_hdmi.c"], 2)
        self.assertTrue(any(item["name"] == "hdmi_config_video_timing"
                            for item in report["dispatchTargets"]["0xc01e8d02"]))
        self.assertTrue(any(item["name"] == "sceKernelCopyout"
                            for item in report["dispatchTargets"]["0xc0088d0b"]))
        self.assertIn("hdmi_config_video_timing", report["namedSubset"])
        self.assertTrue(report["namedHdmiFunctions"] >= 3)
        self.assertIn("0xc0028d29", report["dispatchTargets"])
        self.assertIn("hdmi_config_video_timing", report["submissionLike"])

    def test_kernel_compares_driver_commands_only_for_reviewed_source(self):
        # Synthetic source with the two data directions. Results must be
        # withdrawn if even one assignment changes in a new revision.
        source = """// PS5 kernel 14.22
        if (param_2 == 0xc401c302) {
            local_817 = 0x10; local_816 = 0x101; local_810 = 0x20;
            local_80c = *param_3; memcpy(param_3 + 1,reply,0x400);
        } else if (param_2 == 0x4001c301) {
            local_817 = 0x10; local_816 = 0x100; local_810 = 0x20;
            *param_3 = result;
        }"""
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "details/kernel-decomp/decomp_ioctl/ioctl__icc_hdmi.c"
            path.parent.mkdir(parents=True)
            path.write_bytes(source.replace("\n", "\r\n").encode())
            mailbox = root / "frames.hex"
            # First record from reference.cpp --mailbox, including padding.
            mute = "421000000300feff2000e003040c00010208020101705f800000000000000000"
            mailbox.write_text(mute + "\n")
            with patch.dict(vp._REVIEWED, {path.name: hashlib.sha256(source.encode()).hexdigest()}):
                result = vp.kernel(root, mailbox)
                queries = result["iccHdmiQueries"]
                self.assertEqual([(q["service"], q["command"], q["inputBytes"], q["outputBytes"])
                                  for q in queries], [(16, 257, 1, 1024), (16, 256, 0, 1)])
                self.assertEqual(result["mailbox"]["serviceAndCommandMatches"], 0)
                self.assertEqual(result["mailbox"]["programBytes"], [12])
                self.assertFalse(result["mailbox"]["hardwareVerified"])
                hypothetical = vp.compare_mailbox([mute], [dict(service=16, command=0)])
                self.assertEqual(hypothetical["serviceAndCommandMatches"], 1)
                self.assertFalse(hypothetical["hardwareVerified"])
                for bad in ([], ["abc"], [mute[:-2]], [mute.replace("e003", "0000")],
                            [mute[:-2]+"01"], [mute, "invalid"]):
                    with self.assertRaises(ValueError):
                        vp.compare_mailbox(bad, queries)
                path.write_text(source.replace("0x101", "0x000"))
                self.assertNotIn("iccHdmiQueries", vp.kernel(root))
                with self.assertRaisesRegex(ValueError, "reviewed"):
                    vp.kernel(root, mailbox)

    def test_kernel_distinguishes_fallthrough_and_sleep_channel_from_request_data(self):
        details = vp._display_dispatch({
            "ioctl__av_control.c": """if (param_2 != 0xc00c9a17) return 1;
                x_caseD_c0089a01: b = FUN_02();
                if ((param_2 - 0xc0189a0fU < 0x1d) && ((0x18480003UL >> i) & 1)) goto x_caseD_c0089a12;
                x_caseD_c0089a12: a = FUN_01();""",
            "ioctl__hdmi.c": """if (param_2 == 0xc0088d0b) {
                ipmi_sleep_01(lock, "hdmi_data"); FUN_03(*(undefined8 *)param_3); }"""
        }, lambda name: name)
        mask, fallthrough = details["avControlIndirect"]
        self.assertEqual(mask["selectors"], ["0xc0189a0f", "0xc0189a10", "0xc0189a22",
                                             "0xc0189a25", "0xc0189a2a", "0xc0189a2b"])
        self.assertEqual(fallthrough["selectors"], ["0xc00c9a17"])
        self.assertEqual((mask["target"], fallthrough["target"]), ("FUN_01", "FUN_02"))
        self.assertEqual(details["hdmiData"]["target"], "FUN_03")
        self.assertEqual(details["hdmiData"]["sleepChannel"], "hdmi_data")
        self.assertEqual(details["hdmiData"]["pointeeDirection"], "unknown")

    def test_kernel_inventory_requires_research_tree(self):
        with TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(ValueError, "missing decomp_ioctl"):
                vp.kernel(Path(tmp))

    def test_kernel_inventory_does_not_infer_driver_or_invent_cases(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            tree = root / "details/kernel-decomp/decomp_ioctl"
            tree.mkdir(parents=True)
            with self.assertRaisesRegex(ValueError, "no explicit"):
                vp.kernel(root)
            path = tree / "ioctl__hdmi.c"
            path.write_text("""// PS5 kernel 14.22
            /* case 0xc0088d0b: ref_unused(); */
            if (cmd < 0xc0088d0b) {}
            case 0x20008d01: break;
            case 0x20008d01: break;
            default: ref_unrelated();
            if (cmd == 0xc0028d29) { ref_game(); } else if (cmd == 0xc0028d32) { ref_content(); }
            case 0x4001c301: break;
            """)
            report = vp.kernel(root)
            self.assertEqual(report["sourceFirmware"][path.name], "14.22")
            self.assertFalse(report["nameMapPresent"])
            self.assertIsNone(report["hdmiDataIoctl"])
            self.assertNotIn("residentDriver", report)
            self.assertEqual(report["ioctls"][path.name], ["0x20008d01", "0xc0028d29", "0xc0028d32"])
            self.assertNotIn("0x20008d01", report["dispatchTargets"])
            self.assertEqual(report["dispatchTargets"]["0xc0028d29"], [{"name": "", "symbol": "ref_game"}])
            self.assertEqual(report["missingSources"], ["ioctl__av_control.c", "ioctl__icc_hdmi.c"])

    def test_firmware_reports_distinguish_four_14_releases_from_other_versions(self):
        sample = dict(schema=1, dvControllerBound=False, dvControllerReady=False,
                      dvControllerStatus="no-transport", dvControllerVic=0, dvControllerEdidBytes=0,
                      videoOutLink=dict(active=dict(vic=0)))
        for minor in range(256):
            for build in (0, 7, 0xffff):
                sdk = 0x14000000 | (minor << 16) | build
                with self.subTest(sdk=hex(sdk)):
                    fallback = dict(sample, dvDriverStartupFirmware=sdk, dvDriverFirmwareStatus="unsupported")
                    self.assertEqual(vp.readiness(fallback)["driverFirmwareStatus"], "unsupported")
                    eligible = dict(fallback, dvDriverFirmwareStatus="eligible")
                    if minor in (0, 0x10, 0x20, 0x22):
                        report = vp.readiness(eligible)
                        self.assertEqual(report["driverStartupFirmware"], sdk)
                        self.assertEqual(report["driverFirmwareStatus"], "eligible")
                        self.assertFalse(report["ready"] or report["hardwareVerified"])
                    else:
                        with self.assertRaises(ValueError):
                            vp.readiness(eligible)
                    with self.assertRaises(ValueError):
                        vp.readiness(dict(fallback, dvControllerBound=True, dvControllerStatus="no-offer"))

    def test_readiness_distinguishes_access_offer_and_signal(self):
        sample = dict(schema=1, dvControllerBound=False, dvControllerReady=False,
                      dvControllerStatus="no-transport", dvControllerVic=97, dvControllerEdidBytes=256,
                      dvEdidLive=6, dvEdidLiveRead=2, sonyHdmi=dict(complete=True, acknowledged=3),
                      videoOutLink=dict(active=dict(vic=97, dynamicRange=1, flags="0")))
        self.assertFalse(vp.readiness(sample)["ready"])
        self.assertEqual(vp.readiness(sample)["driverFirmwareStatus"], "unreported")
        for sdk, status in ((0, "unknown"), (0x13600007, "eligible"), (0x14220000, "unsupported")):
            report = dict(sample, dvDriverStartupFirmware=sdk, dvDriverFirmwareStatus=status)
            self.assertEqual(vp.readiness(report)["driverFirmwareStatus"], status)
        for bad in (dict(dvDriverStartupFirmware=0), dict(dvDriverFirmwareStatus="eligible"),
                    dict(dvDriverStartupFirmware=False, dvDriverFirmwareStatus="unknown"),
                    dict(dvDriverStartupFirmware=0x14210000, dvDriverFirmwareStatus="eligible")):
            with self.assertRaises(ValueError):
                vp.readiness(dict(sample, **bad))
        offer = dict(sample, dvControllerBound=True, dvControllerReady=True, dvControllerStatus="ready")
        self.assertTrue(vp.readiness(offer)["ready"])
        self.assertFalse(vp.readiness(offer)["hardwareVerified"])
        for bad in (dict(dvControllerVic=93), dict(dvEdidLiveRead=1), dict(dvEdidLive=2),
                    dict(dvControllerEdidBytes=0), dict(dvControllerBound=False), dict(dvControllerReady=1),
                    dict(videoOutLink=dict(active=dict(vic=97, dynamicRange=1, flags="1")))):
            with self.assertRaises(ValueError):
                vp.readiness(dict(offer, **bad))
        active = dict(sample, dvControllerBound=True, dvControllerStatus="submitted", dvBridgeOnboard=True,
                      dvBridgeRehearsal=False, dvBridgeConsoleVsif=True)
        self.assertFalse(vp.readiness(active)["hardwareVerified"])
        for state in ("armed", "submitted"):
            session = dict(active, dvControllerStatus=state, dvBridgeConsoleVsif=state == "submitted")
            for bad in (dict(dvControllerEdidBytes=0), dict(dvEdidLive=2),
                        dict(videoOutLink=dict(active=dict(vic=97, dynamicRange=2, flags="0"))),
                        dict(videoOutLink=dict(active=dict(vic=97, dynamicRange=1, flags="1")))):
                with self.assertRaises(ValueError):
                    vp.readiness(dict(session, **bad))
        with self.assertRaises(ValueError):
            vp.readiness(dict(active, dvBridgeRehearsal=True))
