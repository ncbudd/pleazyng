# SPDX-License-Identifier: GPL-3.0-or-later
"""Synthetic traces exercise the reader only. They are not device evidence."""
from fractions import Fraction
import io
import json
from pathlib import Path
import tempfile
import unittest

from check_ps5_pq_hdmi_capture import inspect_transition
from check_hdmi_capture import PREFIX_BYTES, TERC4, carrier_metadata, decode_island, inspect_trace, rgb_crc


# Independent fixtures produced by ps5/native/dv_hdmi.hpp at VIC 97.
AVI = [32, 3, 32, 34, 0, 0, 0, 1, 0, 1, 32, 0, 0, 32, 0, 0, 3, 0, 33, 3, 0, 0, 0, 0, 0, 0, 1, 0, 32, 3, 3, 3]
VENDOR = [35, 32, 0, 2, 32, 2, 0, 3, 1, 0, 2, 34, 0, 0, 0, 0, 33, 1, 0, 1, 1, 0, 0, 0, 1, 0, 1, 0, 34, 0, 33, 34]


def symbols(words):
    return [[TERC4[8 | ((x & 1) << 2) | (i & 3)], TERC4[(x >> 1) & 15], TERC4[x >> 5]]
            for i, x in enumerate(words)]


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


def capture(identifier, refresh):
    # Minimal single-packet L1 fixture. Write the three repetitions into
    # the parity bits of a synthetic RGB capture in scan order.
    body = bytearray(82)
    body[1] = refresh
    body[60] = 12
    body[70:76] = bytes.fromhex("010000000601")
    packet = bytearray([0, identifier * 17, 0, 0, len(body)]) + body
    packet.extend(bytes(124 - len(packet)))
    crc = 0xffffffff
    for x in packet:
        for shift in reversed(range(8)):
            carry = (crc >> 31) ^ ((x >> shift) & 1)
            crc = (crc << 1) & 0xffffffff
            if carry:
                crc ^= 0x04c11db7
    packet.extend(crc.to_bytes(4, "big"))
    prefix = bytearray(PREFIX_BYTES)
    for pixel, bit in enumerate(f"{int.from_bytes(packet, 'big'):01024b}" * 3):
        prefix[3*pixel] = int(bit)
    return bytes(prefix)


class HdmiCaptureTests(unittest.TestCase):
    def test_extended_hdmi14_dolby_signal(self):
        mode = "standard-dv-hdmi14b"
        for hz, vic, extra in ((24, 93, 3), (25, 94, 2), (30, 95, 1), (50, 96, 0), (60, 97, 0)):
            rows = list(samples("standard-dv", 24, hz, hz))
            for row in rows:
                row.update(avi=frame(0x82, 2, 13, 0, 32, 8, 0 if extra else vic),
                           vsif=frame(0x81, 1, 24, 3, 12, 0, 32 if extra else 0, extra))
            self.assertEqual(validate(rows, mode, refresh=hz)["vic"], vic)
            with self.assertRaises(ValueError):
                validate(rows, refresh=hz)
            trace = "".join(json.dumps(row) + "\n" for row in rows)
            rgb = io.BytesIO(capture(15, 1) + capture(0, 0) * (hz-1))
            if hz == 24:
                self.assertEqual(inspect_trace(io.StringIO(trace), mode, hz, 24, 1,
                                              prefixes=rgb)["carrierRefreshes"], hz)
            for bad in (dict(vsif=frame(0x81, 1, 5, 3, 12, 0, 32, extra)),
                        dict(vsif=frame(0x81, 1, 24, 3, 12, 0, 32, 4)),
                        dict(vsif=frame(0x81, 1, 24, 3, 12, 0, 32, extra, 1)),
                        dict(avi=frame(0x82, 2, 13, 0, 32, 8, vic if extra else 0)),
                        dict(vsifIsland=VENDOR), dict(bits=12), dict(width=1920)):
                damaged = rows.copy()
                damaged[hz//2] = dict(rows[hz//2], **bad)
                with self.subTest(hz=hz, bad=bad), self.assertRaises(ValueError):
                    validate(damaged, mode, refresh=hz)

    def test_continuous_carrier(self):
        rows = list(samples("standard-dv"))
        trace = "".join(json.dumps(r) + "\n" for r in rows)

        def check(data):
            return inspect_trace(io.StringIO(trace), "standard-dv", 60, 24, 1, prefixes=io.BytesIO(data))

        first, second = capture(15, 1), capture(0, 0)
        valid = first * 3 + second * 57
        report = check(valid)
        self.assertEqual((report["carrierRefreshes"], report["metadataChanges"]), (60, 1))
        for data, reason in ((valid[:-1], "short"), (valid + b"x", "extra"),
                             (first + second * 59, "held picture"),
                             (first * 3 + capture(15, 0) * 57, "ID discontinuity"),
                             (first * 3 + capture(0, 1) * 57, "ID discontinuity")):
            with self.subTest(reason=reason), self.assertRaisesRegex(ValueError, reason):
                check(data)
        damaged = bytearray(valid)
        damaged[5 * PREFIX_BYTES] ^= 1
        with self.assertRaisesRegex(ValueError, "refresh 5: Dolby metadata repetitions"):
            check(damaged)

    def test_dolby_picture_reference(self):
        trace = "".join(json.dumps(row) + "\n" for row in samples("standard-dv"))
        data = capture(15, 1) * 3 + capture(0, 0) * 57

        def record(identifier, refresh, fel):
            body = bytearray(82)
            body[1], body[60] = refresh, 12
            body[70:76] = bytes.fromhex("010000000601")
            return (bytes([identifier, fel]) + body).hex().encode() + b"\n"

        def check(ref, require_fel=True):
            return inspect_trace(io.StringIO(trace), "standard-dv", 60, 24, 1, prefixes=io.BytesIO(data),
                                 dv_reference=io.BytesIO(ref), require_fel=require_fel)

        start, rest = record(15, 1, 1), record(0, 0, 1)
        valid = start + rest * 23
        report = check(valid)
        self.assertEqual((report["matchedDolbyPictures"], report["producerFelPictures"]), (24, 24))
        self.assertFalse(report["hardwareVerified"])
        mixed = record(15, 1, 0) + rest * 23
        self.assertEqual(check(mixed, False)["producerFelPictures"], 23)
        for bad, error in ((mixed, "missing FEL"), (valid + rest, "extra Dolby"), (valid[:-10], "malformed"),
                           (rest * 24, "metadata differs"), (record(15, 0, 1) + rest * 23, "metadata differs"),
                           (record(15, 1, 2) + rest * 23, "invalid Dolby")):
            with self.subTest(error=error), self.assertRaisesRegex(ValueError, error):
                check(bad)
        with self.assertRaisesRegex(ValueError, "requires Standard DV"):
            inspect_trace(io.StringIO(trace), "standard-dv", 60, 24, 1, dv_reference=io.BytesIO(valid))
        with self.assertRaisesRegex(ValueError, "requires a Dolby reference"):
            inspect_trace(io.StringIO(trace), "standard-dv", 60, 24, 1, require_fel=True)

    def test_terc4_capture(self):
        rows = list(samples("standard-dv"))
        for row in rows:
            row.update(aviIsland=AVI, vsifTerc4=symbols(VENDOR))
        self.assertEqual(validate(rows)["islandRefreshes"], 60)
        del rows[13]["vsif"]
        self.assertEqual(validate(rows)["islandRefreshes"], 60)
        rows[13]["vsifIsland"] = None
        with self.assertRaisesRegex(ValueError, "inconsistent"):
            validate(rows)
        del rows[13]["vsifIsland"]
        for bit in range(9):
            words = AVI.copy()
            words[31] ^= 1 << bit
            rows[13]["aviIsland"] = words
            with self.subTest(bit=bit), self.assertRaisesRegex(ValueError, "BCH"):
                validate(rows)
        rows[13]["aviIsland"] = AVI
        rows[13]["vsifTerc4"][0][0] = 0
        with self.assertRaisesRegex(ValueError, "TERC4"):
            validate(rows)
        with self.assertRaisesRegex(ValueError, "missing raw"):
            stream = io.StringIO(json.dumps(next(samples("standard-dv"))))
            inspect_trace(stream, "standard-dv", 60, 24, 1, require_islands=True)

    def test_generated_hdr10plus_reference(self):
        rows = list(samples("hdr10plus"))
        reference = bytearray()
        for row in rows:
            payload = bytearray(bytes.fromhex(row["vsif"])[4:])
            payload[-1] = 64
            row["vsif"] = frame(0x81, 1, 27, *payload)
            row["avi"] = frame(0x82, 2, 13, 0, 0xe0, 0x68, 97)
            if len(reference) == row["picture"] * 55:
                reference.extend(payload.hex().encode() + b"\n")

        def check(expected, link="rgb10"):
            stream = io.StringIO("".join(json.dumps(row) + "\n" for row in rows))
            return inspect_trace(stream, "hdr10plus", 60, 24, 1, hdr10plus_reference=io.BytesIO(expected),
                                 hdr10plus_link=link)

        self.assertEqual(check(reference)["matchedReferences"], 24)
        for bad in (reference[55:], reference[:-55], reference + reference[:55], b"Z" + reference[1:]):
            with self.assertRaises(ValueError):
                check(bad)
        rows[0]["bits"] = 12
        with self.assertRaisesRegex(ValueError, "10-bit"):
            check(reference)

        for row in rows:
            row["bits"] = 12
        self.assertEqual(check(reference, "rgb12")["matchedReferences"], 24)
        for row in rows:
            row["avi"] = frame(0x82, 2, 13, 0x20, 0xe0, 0x60, 97)
        self.assertEqual(check(reference, "yuv422-12")["matchedReferences"], 24)
        rows[17]["avi"] = frame(0x82, 2, 13, 0x20, 0xe0, 0x60, 97, 0x40)
        with self.assertRaisesRegex(ValueError, "limited"):
            check(reference, "yuv422-12")

    def test_ps5_dynamic_to_static(self):
        payloads = [bytes([139, 132, 144, 64, i]) + bytes(21) + b"@" for i in range(24)]
        log = "".join(f"Frame {i+1}, 14000 us to flip, HDR10+ {p.hex()}\n" for i, p in enumerate(payloads))
        log += "Frame 25, 16000 us to flip, HDR10\nFrame 26, 15000 us to flip, HDR10\n"
        log += "Confirmed 24 dynamic and 2 static PQ flips.\n"
        rows = []
        for i in [0]*300 + list(range(1, 24)) + [23]*300:
            rows.append(dict(ns=len(rows)*10**9//60, rasterCrc32=100+i, width=3840, height=2160, bits=12,
                             avi=frame(0x82, 2, 13, 0x20, 0xe0, 0x60, 97),
                             drm=frame(0x87, 1, 26, 2, 0),
                             vsif=frame(0x81, 1, 27, *payloads[i]) if len(rows) < 323 else None))

        def check(data, reference=log, raw=False):
            stream = io.StringIO("".join(json.dumps(row) + "\n" for row in data))
            return inspect_transition(stream, io.StringIO(reference), 60, "yuv422-12", raw)

        result = check(rows)
        self.assertEqual((result["dynamicPictures"], result["staticRefreshes"]), (24, 300))
        self.assertFalse(result["hardwareVerified"])
        with self.assertRaisesRegex(ValueError, "missing raw"):
            check(rows, raw=True)
        for damaged in (rows[80:], rows[:-80], rows[:312] + rows[313:]):
            with self.assertRaises(ValueError):
                check(damaged)
        for wrong in (log.replace("Frame 7,", "Frame 6,"), log.replace("Frame 25,", "Frame 26,"),
                      log.replace("8b849040", "8b849000", 1), log.replace("Confirmed", "Incomplete")):
            with self.assertRaises(ValueError):
                check(rows, wrong)
        for pos, change in [(302, dict(vsif=rows[301]["vsif"])), (322, dict(vsif=None)),
                            (350, dict(vsif=rows[322]["vsif"])), (324, dict(rasterCrc32=200)),
                            (15, dict(drm=frame(0x87, 1, 26, 2, 0, 80))), (44, dict(bits=10))]:
            with self.assertRaises(ValueError):
                check(rows[:pos] + [{**rows[pos], **change}] + rows[pos+1:])

    def test_held_picture(self):
        rows = list(samples("hdr10plus"))
        rows[1]["vsif"] = rows[3]["vsif"]
        with self.assertRaisesRegex(ValueError, "held picture"):
            validate(rows, "hdr10plus")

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
                      vendor=list(bytes.fromhex(rows[23]["vsif"])), aviIsland=AVI, vendorIsland=VENDOR)
        probe = dict(dvEdidLiveRead=2, dvEdidLive=6, dvCarrierState=7, dvTiledVerified=1,
                     dvReferenceVic=97, dvLiveInfoFrames=[signal], dvReferencePts="1500",
                     dvReferenceRgbCrc32=153, dvCarrierWidth=3840, dvCarrierHeight=2160)
        self.assertEqual(validate(rows, probe=probe)["matchedReferences"], 1)
        for key in ("dvEdidLiveRead", "dvCarrierWidth", "dvReferenceVic", "dvTiledVerified",
                    "dvReferencePts", "dvReferenceRgbCrc32", "dvLiveInfoFrames"):
            with self.subTest(field=key), self.assertRaises(ValueError):
                validate(rows, probe={**probe, key: 0})
        signal.update(aviTerc4=symbols(AVI), vendorTerc4=symbols(VENDOR))
        self.assertEqual(validate(rows, probe=probe)["matchedReferences"], 1)
        signal["vendorTerc4"] = symbols(AVI)
        with self.assertRaisesRegex(ValueError, "PS5 TERC4 mismatch"):
            validate(rows, probe=probe)
        signal["vendorTerc4"] = symbols(VENDOR)
        signal["vendorIsland"] = AVI
        with self.assertRaisesRegex(ValueError, "PS5 island mismatch"):
            validate(rows, probe=probe)
        signal["vendorIsland"] = VENDOR
        rows[23]["vsif"] = rows[23]["vsif"][:-2] + "01"
        with self.assertRaisesRegex(ValueError, "checksum"):
            validate(rows, probe=probe)

    def test_islands(self):
        rows = list(samples("standard-dv"))
        for row in rows:
            row.update(aviIsland=AVI, vsifIsland=VENDOR, drmIsland=None)
        validate(rows)
        for row in rows:
            for key in ("avi", "vsif", "drm"):
                del row[key]
        validate(rows)
        for bit in range(9):
            for clock in range(32):
                broken = AVI.copy()
                broken[clock] ^= 1 << bit
                with self.assertRaisesRegex(ValueError, "BCH"):
                    decode_island(broken)
        for words in (AVI[:-1], [True]+AVI[1:], [512]+AVI[1:], 1):
            with self.assertRaises(ValueError):
                decode_island(words)
        rows[42]["vsif"] = None
        with self.assertRaisesRegex(ValueError, "inconsistent"):
            validate(rows)

    def test_vic(self):
        with self.assertRaisesRegex(ValueError, "VIC refresh"):
            validate(samples("standard-dv", refresh=24), refresh=24)
        rows = list(samples("standard-dv"))
        rows[0]["width"] = 1920
        with self.assertRaisesRegex(ValueError, "VIC raster"):
            validate(rows)

    def test_embedded_metadata(self):
        # Two real carrier packets produced by PrepareStandardDvPackets.
        # The second carries the final byte of the second L2 block.
        packets = (bytes.fromhex(
            "400000007800012566000035ea2566f9fceb1c256644ca00000100000008000000080000001c3622430186"
            "0a5e308e0514000001a63e5affff00000000000000000c00010100100c07002a03000000060100320bb70"
            "4b00000000e020b5408000800080008000800ffff0000000e0208fc08000800080008000800001193c1db"),
            b"\xc0" + bytes(123) + bytes.fromhex("327fc46e"))
        raster = bytearray()
        for part in packets:
            for _ in range(3):
                for byte in part:
                    for shift in reversed(range(8)):
                        raster.extend((128, 16, (byte >> shift) & 1))
        with tempfile.TemporaryDirectory() as directory:
            image = Path(directory) / "capture.rgb"
            image.write_bytes(raster)
            self.assertEqual(carrier_metadata(image),
                             dict(packets=2, metadataId=0, levels=[1, 2, 2], payloadBytes=120))
            image.write_bytes(raster[:-3])
            with self.assertRaisesRegex(ValueError, "truncated"):
                carrier_metadata(image)
            for i in range(3):
                raster[3072*(3+i)+2] ^= 1
                image.write_bytes(raster)
                with self.assertRaisesRegex(ValueError, "repetitions" if i < 2 else "CRC"):
                    carrier_metadata(image)

    def test_rgb_byte_order(self):
        with tempfile.TemporaryDirectory() as directory:
            image = Path(directory) / "raw.rgb"
            image.write_bytes(bytes.fromhex("123456abcdef"))
            self.assertEqual(rgb_crc(image, 2, 1), 0xded7a860)
            with self.assertRaises(ValueError):
                rgb_crc(image, 2, 2)


if __name__ == "__main__":
    unittest.main()
