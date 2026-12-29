# SPDX-License-Identifier: GPL-3.0-or-later
import unittest

from ps5.hdmi import vendor_path as vp


class VendorPath(unittest.TestCase):
    avi = bytes.fromhex("82020de600200861000000000000000000")
    vsif = bytes.fromhex("81011b4b46d00002") + bytes(23)
    forum = "8101057dd85dc40102"

    def control(self, vsifs, **other):
        off = dict(avi=self.avi.hex(), vsifs=[])
        return vp.compare([off, dict(avi=self.avi.hex(), vsifs=vsifs, **other), off])

    def test_allm_vs_avi_content(self):
        self.assertTrue(self.control([self.forum])["allmControl"])
        game = vp.checked_frame(self.avi[:3], bytes.fromhex("0020886130") + bytes(8))
        obs = vp.observation(dict(avi=game.hex(), vsifs=[]))
        self.assertEqual(obs["content"], 3)
        self.assertFalse(obs["allm"])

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
