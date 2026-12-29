# SPDX-License-Identifier: GPL-3.0-or-later
"""Synthetic traces exercise the reader only. They are not device evidence."""
from fractions import Fraction
import io
import json
from pathlib import Path
import tempfile
import unittest

from check_hdmi_capture import inspect_trace, rgb_crc


def frame(tag, version, size, *body):
    data = bytearray((tag, version, size, 0, *body)) + bytes(size - len(body))
    data[3] = (-sum(data)) & 255
    return data.hex()


def samples(mode, fps=24, refresh=60, count=60):
    for i in range(count):
        picture = int(i * fps / refresh)
        row = dict(ns=int(i * 10**9 / refresh), picture=picture, width=3840, height=2160,
                   avi=frame(0x82, 2, 13, 0, 0xe0, 0x60, 97), vsif=None, drm=None, bits=10)
        if mode == "standard-dv":
            row.update(bits=8, avi=frame(0x82, 2, 13, 0, 0x20, 8, 97),
                       vsif=frame(0x81, 1, 27, 0x46, 0xd0, 0, 2))
        elif mode == "low-latency-dv":
            row.update(bits=12, avi=frame(0x82, 2, 13, 0x20, 0xe0, 0x60, 97),
                       vsif=frame(0x81, 1, 27, 0x46, 0xd0, 0, 3))
        elif mode == "sdr":
            row.update(bits=8, avi=frame(0x82, 2, 13, 0, 0xa0, 0, 97))
        else:
            row.update(drm=frame(0x87, 1, 26, 3 if mode == "hlg" else 2, 0))
            if mode == "hdr10plus":
                row.update(vsif=frame(0x81, 1, 27, 0x8b, 0x84, 0x90, 0x40, 1 + picture % 253))
        yield row


def validate(rows, mode="standard-dv", probe=None, fps=24, refresh=60):
    stream = io.StringIO("".join(json.dumps(row) + "\n" for row in rows))
    return inspect_trace(stream, mode, refresh, fps, 1, probe)


class HdmiCaptureTests(unittest.TestCase):
    def test_modes(self):
        for mode in ("standard-dv", "low-latency-dv", "sdr", "hlg", "hdr10", "hdr10plus"):
            with self.subTest(mode=mode):
                report = validate(samples(mode), mode)
                self.assertEqual(report["pictures"], 24)
                self.assertFalse(report["hardwareVerified"])

    def test_player_led_rejects_tunnel_or_wrong_link(self):
        mode = "low-latency-dv"
        for change in ({"bits": 8}, {"drm": frame(0x87, 1, 26, 2)},
                       {"vsif": frame(0x81, 1, 27, 0x46, 0xd0, 0, 2)},
                       {"avi": frame(0x82, 2, 13, 0, 0xe0, 0x60, 97)},
                       {"avi": frame(0x82, 2, 13, 0x20, 0xe0, 0x50, 97)},
                       {"avi": frame(0x82, 2, 13, 0x20, 0xe0, 0x60, 97, 0x40)}):
            rows = list(samples(mode))
            rows[25].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                validate(rows, mode)
        with self.assertRaises(ValueError):
            validate(samples(mode), mode, probe={})

    def test_fractional_clock(self):
        fps, hz = Fraction(24000, 1001), Fraction(60000, 1001)
        report = validate(samples("standard-dv", fps, hz, 7200), fps=fps, refresh=hz)
        self.assertEqual(report["pictures"], 2880)

    def test_corrupt_or_incomplete(self):
        for changed in ({"vsif": None}, {"avi": "00"}, {"bits": 10}, {"width": 1920},
                        {"picture": 41}, {"ns": 1}, {"drm": frame(0x87, 1, 26, 2)},
                        {"vsif": frame(0x81, 1, 27, 0x46, 0xd0, 0, 3)}):
            rows = list(samples("standard-dv"))
            rows[30].update(changed)
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                validate(rows)
        with self.assertRaises(ValueError):
            validate(samples("standard-dv", count=59))
        rows = list(samples("hdr10plus"))
        for row in rows:
            row["vsif"] = rows[0]["vsif"]
        with self.assertRaises(ValueError):
            validate(rows, "hdr10plus")
        rows[3]["avi"] = "83" + rows[3]["avi"][2:]
        with self.assertRaises(ValueError):
            validate(rows, "hdr10plus")

    def test_signal_conflicts(self):
        for actual, wanted in (("sdr", "hdr10"), ("hdr10", "sdr"), ("hlg", "hdr10"),
                               ("hdr10", "hdr10plus"), ("standard-dv", "hdr10plus"),
                               ("hdr10plus", "standard-dv"), ("hdr10plus", "hdr10")):
            with self.subTest(actual=actual, wanted=wanted), self.assertRaises(ValueError):
                validate(samples(actual), wanted)

    def test_probe(self):
        rows = list(samples("standard-dv"))
        rows[23].update(reference=True, pts=1500, rgbCrc32=153)
        signal = dict(vic=97, avi=list(bytes.fromhex(rows[23]["avi"])),
                      vendor=list(bytes.fromhex(rows[23]["vsif"])))
        probe = dict(dvEdidLiveRead=2, dvEdidLive=6, dvCarrierState=7, dvTiledVerified=1,
                     dvReferenceVic=97, dvLiveInfoFrames=[signal], dvReferencePts="1500",
                     dvReferenceRgbCrc32=153, dvCarrierWidth=3840, dvCarrierHeight=2160)
        self.assertEqual(validate(rows, probe=probe)["matchedReferences"], 1)
        for key in ("dvEdidLiveRead", "dvCarrierWidth", "dvReferenceVic", "dvTiledVerified",
                    "dvReferencePts", "dvReferenceRgbCrc32", "dvLiveInfoFrames"):
            with self.subTest(field=key), self.assertRaises(ValueError):
                validate(rows, probe={**probe, key: 0})
        rows[23]["vsif"] = rows[23]["vsif"][:-2] + "01"
        with self.assertRaisesRegex(ValueError, "checksum"):
            validate(rows, probe=probe)

    def test_rgb_byte_order(self):
        with tempfile.TemporaryDirectory() as directory:
            image = Path(directory) / "raw.rgb"
            image.write_bytes(bytes.fromhex("123456abcdef"))
            self.assertEqual(rgb_crc(image, 2, 1), 0xded7a860)
            with self.assertRaises(ValueError):
                rgb_crc(image, 2, 2)


if __name__ == "__main__":
    unittest.main()
