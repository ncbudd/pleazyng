#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compare a per-vblank HDMI analyzer trace with the requested playback mode.

Input is a normalized JSONL export of effective InfoFrames. The capture
adapter supplies a source-picture index, including repeated refreshes. This
checks trace consistency. It cannot establish the origin of a file.
"""
import argparse
from contextlib import nullcontext
from fractions import Fraction
import json
from pathlib import Path
import sys
import zlib


# HDMI data-island TERC4 symbols, shown MSB first, serialized bit 0 first.
# Channel assignment and BCH convention can also be checked against
# https://github.com/hdl-util/hdmi/tree/master/src
TERC4 = (0x29c, 0x263, 0x2e4, 0x2e2, 0x171, 0x11e, 0x18e, 0x13c,
         0x2cc, 0x139, 0x19c, 0x2c6, 0x28e, 0x271, 0x163, 0x2c3)
NIBBLE = {code: index for index, code in enumerate(TERC4)}
PREFIX_BYTES = 5 * 3 * 1024 * 3  # Five packets, three copies, RGB24.


def require(condition, message):
    if not condition:
        raise ValueError(message)


def packet(hex_bytes, kind, length):
    require(isinstance(hex_bytes, str) and len(hex_bytes) <= 128, "bad packet encoding")
    data = bytes.fromhex(hex_bytes)
    require(len(data) == length + 4 and data[0] == kind and data[2] == length,
            "wrong InfoFrame type or size")
    require(sum(data) % 256 == 0, "bad InfoFrame checksum")
    return data


def number(row, field, low=0, high=(1 << 63)-1):
    value = row.get(field)
    require(type(value) is int and low <= value <= high, f"invalid {field}")
    return value


def decode_island(words):
    """Decode the 32 HDMI packet clocks after removal of sync and TERC4."""
    require(isinstance(words, list) and len(words) == 32 and
            all(type(w) is int and 0 <= w < 512 for w in words), "invalid HDMI island")
    header = bytearray(4)
    lanes = [bytearray(8) for _ in range(4)]
    for i, word in enumerate(words):
        header[i // 8] |= (word & 1) << (i % 8)
        for j in range(4):
            pair = ((word >> (1+j)) & 1) | (((word >> (5+j)) & 1) << 1)
            lanes[j][i // 4] |= pair << (2*(i % 4))
    for block in (header, *lanes):
        state = 0
        for byte in block:
            state ^= byte
            for _ in range(8):
                state = (state >> 1) ^ (0x83 if state & 1 else 0)
        require(state == 0, "bad HDMI island BCH")
    body = b"".join(lane[:7] for lane in lanes)
    size = header[2] + 1
    require(size <= 28 and not any(body[size:]), "invalid HDMI island length or padding")
    return bytes(header[:3]) + body[:size]


def payload_word(triplet):
    require(isinstance(triplet, list) and len(triplet) == 3 and
            all(type(x) is int and x in NIBBLE for x in triplet), "invalid TERC4 symbol")
    blue, green, red = (NIBBLE[x] for x in triplet)
    return ((blue >> 2) & 1) | (green << 1) | (red << 5)


def observation(row, key, kind, size):
    # All representations supplied by an analyzer must independently agree.
    island, symbols = key + "Island", key + "Terc4"
    values = []
    if key in row:
        values.append(None if row[key] is None else packet(row[key], kind, size))
    for field in (island, symbols):
        if field not in row:
            continue
        words = row[field]
        if words is None:
            values.append(None)
            continue
        if field == symbols:
            require(isinstance(words, list) and len(words) == 32, "expected 32 TERC4 clocks")
            words = [payload_word(triplet) for triplet in words]
        values.append(packet(decode_island(words).hex(), kind, size))
    require(values, f"missing {key} observation")
    require(all(item == values[0] for item in values), "inconsistent HDMI observations")
    return values[0]


def check_timing(vic, width, height, refresh):
    # Progressive CTA modes emitted by the PS5 and desktop presenters.
    codes = {16: 60, 31: 50, 32: 24, 33: 25, 34: 30, 93: 24, 94: 25, 95: 30, 96: 50, 97: 60}
    if vic not in codes:
        return
    hz = codes[vic]
    require((width, height) == ((3840, 2160) if vic >= 93 else (1920, 1080)), "VIC raster mismatch")
    require(abs(refresh-hz) < .002 or (hz in (24, 30, 60) and
            abs(refresh-Fraction(hz*1000, 1001)) < .002), "VIC refresh mismatch")


HDMI14_DV = "standard-dv-hdmi14b"
TV_LED = ("standard-dv", HDMI14_DV)


def hdmi14(vic):
    """The extended HDMI VSIF. Ordinary HDMI VIC signaling uses only five bytes."""
    require(vic in (93, 94, 95, 96, 97), "unsupported HDMI 1.4b raster")
    extra = {93: 3, 94: 2, 95: 1}.get(vic)
    data = bytearray.fromhex("81011800030c00") + bytes(21)
    if extra:
        data[7:9] = bytes((32, extra))
    data[3] = -sum(data) & 255
    return bytes(data)


def legacy_vic(avi, vendor):
    require(vendor is not None, "missing extended HDMI VSIF")
    vic = avi[7] or {1: 95, 2: 94, 3: 93}.get(vendor[8])
    require(vic and avi[7] == (0 if vic <= 95 else vic) and vendor == hdmi14(vic),
            "wrong HDMI 1.4b Dolby packet or AVI timing")
    return vic


def check_mode(row, mode):
    avi = observation(row, "avi", 0x82, 13)
    require(avi and avi[1] in (2, 3, 4), "unsupported AVI version")
    vendor = observation(row, "vsif", 0x81, 24 if mode == HDMI14_DV else 27)
    drm = observation(row, "drm", 0x87, 26)
    if vendor:
        require(vendor[1] == 1, "bad vendor packet version")
    if drm:
        require(drm[1] == 1 and drm[5] == 0, "bad static metadata descriptor")
    depth = number(row, "bits", 8, 16)
    if mode in TV_LED:
        require(depth == 8 and drm is None, "expected 8-bit tunnel without static HDR")
        require(avi[4] & 0xe0 == 0 and avi[6] & 12 == 8, "expected full-range RGB")
        if mode == HDMI14_DV:
            legacy_vic(avi, vendor)
        else:
            require(vendor and vendor[4:8] == bytes.fromhex("46d00002"), "missing TV-led Dolby VSIF")
    elif mode == "low-latency-dv":
        require(depth == 12 and drm is None, "expected 12-bit player-led output without static HDR")
        require(avi[4] & 0xe0 == 0x20 and avi[8] & 0xc0 == 0, "expected limited YCbCr 4:2:2")
        require(avi[5] & 0xc0 == 0xc0 and avi[6] & 0x70 == 0x60, "expected BT.2020 NCL")
        require(vendor and vendor[4:7] == bytes.fromhex("46d000") and vendor[7] & 3 == 3,
                "missing player-led Dolby VSIF")
    elif mode == "sdr":
        require(vendor is None and (drm is None or drm[4] == 0), "HDR metadata on SDR")
    else:
        require(depth in (10, 12, 16), "unexpected HDR link bit depth")
        require(avi[5] & 0xc0 == 0xc0 and (avi[6] >> 4) & 7 in (5, 6),
                "expected BT.2020 colorimetry")
        require(drm and drm[4] == (3 if mode == "hlg" else 2), "unexpected or missing EOTF")
        if mode == "hdr10plus":
            require(vendor and vendor[4:7] == bytes.fromhex("8b8490") and any(vendor[7:]),
                    "missing HDR10+ VSIF payload")
        else:
            require(vendor is None, "unexpected dynamic metadata")
    return avi, vendor


def check_reference(row, avi, vendor, probe):
    require(probe.get("dvEdidLiveRead") == 2 and probe.get("dvEdidLive") == 6 and
            probe.get("dvCarrierState") == 7 and probe.get("dvTiledVerified") == 1,
            "missing live PS5 probe or tile verification")
    require(row["width"] == probe.get("dvCarrierWidth") and row["height"] == probe.get("dvCarrierHeight"),
            "PS5 raster dimensions changed")
    require(str(number(row, "pts", -(1 << 63))) == probe.get("dvReferencePts"), "wrong reference PTS")
    require(number(row, "rgbCrc32", 0, 0xffffffff) ==
            number(probe, "dvReferenceRgbCrc32", 0, 0xffffffff), "RGB raster mismatch")
    vic = number(probe, "dvReferenceVic", 1, 127)
    candidates = probe.get("dvLiveInfoFrames")
    require(isinstance(candidates, list), "missing live signal candidates")
    matches = [entry for entry in candidates if isinstance(entry, dict) and entry.get("vic") == vic]
    require(len(matches) == 1 and avi[7] == vic and matches[0].get("avi") == list(avi) and
            matches[0].get("vendor") == list(vendor), "unexpected PS5 timing or InfoFrames")

    for key, expected in (("aviIsland", avi), ("vendorIsland", vendor)):
        if key in matches[0]:
            require(decode_island(matches[0][key]) == expected, "PS5 island mismatch")
    for key, expected in (("aviTerc4", avi), ("vendorTerc4", vendor)):
        if key in matches[0]:
            clocks = matches[0][key]
            require(isinstance(clocks, list) and len(clocks) == 32, "bad PS5 TERC4 length")
            require(decode_island([payload_word(t) for t in clocks]) == expected, "PS5 TERC4 mismatch")


def check_pq_link(avi, bits, link):
    if link == "yuv422-12":
        require(bits == 12 and avi[4] & 0xe0 == 0x20 and avi[8] & 0xc0 == 0 and avi[6] & 0x70 == 0x60,
                "expected limited 12-bit BT.2020 NCL YCbCr 4:2:2")
    else:
        depth = {"rgb10": 10, "rgb12": 12}.get(link)
        require(depth and bits == depth and avi[4] & 0xe0 == 0 and avi[6] & 12 == 8 and avi[6] & 0x70 == 0x60,
                f"expected full-range {depth}-bit BT.2020 RGB")


def check_generated_payload(payload):
    require(len(payload) == 27 and payload[:3] == bytes.fromhex("8b8490")
            and payload[3] in (0, 64) and (not payload[3] or payload[7] <= 100)
            and payload[14:26] == bytes(12) and payload[26] == 64, "invalid generated HDR10+ payload")


def inspect_trace(stream, mode, refresh, fps, seconds, probe=None, require_islands=False, prefixes=None,
                  reference_rgb=None, hdr10plus_reference=None, dv_reference=None, require_fel=False, hdr10plus_link="rgb10",
                  *, onboard_signal=None):
    require(0 < fps <= refresh <= 240 and seconds >= 1, "invalid timing")
    require(mode in ("sdr", "hdr10", "hlg", "hdr10plus", *TV_LED, "low-latency-dv"), "unknown mode")
    require(probe is None or (mode == "standard-dv" and isinstance(probe, dict)), "invalid probe")
    require(prefixes is None or mode in TV_LED, "carrier prefixes require Standard DV")
    require(hdr10plus_reference is None or mode == "hdr10plus", "HDR10+ reference needs HDR10+ mode")
    require(hdr10plus_link == "rgb10" or hdr10plus_reference is not None, "link option needs HDR10+ reference")
    require(dv_reference is None or (mode in TV_LED and prefixes is not None),
            "Dolby reference requires Standard DV and carrier prefixes")
    require(not require_fel or dv_reference is not None, "FEL check requires a Dolby reference")
    matched_dv = composed = 0
    expected_vendor = None
    carrier = CarrierSequence(prefixes) if prefixes is not None else None
    start = previous = initial = picture = None
    timing = last_vendor = None
    changes = ticks = references = raw = 0
    while True:
        line = stream.readline(8193)
        if not line:
            break
        require(len(line) <= 8192, "oversized trace record")
        row = json.loads(line)
        require(isinstance(row, dict), "invalid trace record")
        now = number(row, "ns")
        index = number(row, "picture")
        avi, vendor = check_mode(row, mode)
        if onboard_signal is not None:
            require(row.get("simulated", False) is False and "vsifs" not in row and
                    (avi, vendor) == onboard_signal, f"unexpected onboard signal at refresh {ticks}")
        covered = all(row.get(name) is None or name + "Island" in row or name + "Terc4" in row
                      for name in ("avi", "vsif", "drm"))
        require(covered or not require_islands, f"missing raw packet at refresh {ticks}")
        raw += int(covered)
        vic = legacy_vic(avi, vendor) if mode == HDMI14_DV else avi[7]
        current = (number(row, "width", 1, 8192), number(row, "height", 1, 4320), vic, row["bits"])
        if not ticks:
            start = now
            initial = index
            timing = current
            check_timing(vic, current[0], current[1], refresh)
        else:
            require(current == timing, "link timing changed")
            require(0 < now - previous and abs((now - previous) * refresh / 1_000_000_000 - 1) < .25,
                    f"missing or mistimed refresh at {ticks}")
            require(index in (picture, picture + 1), f"skipped or reversed picture at {ticks}")
            if mode == "hdr10plus" and index == picture:
                require(last_vendor == vendor, f"HDR10+ changed within held picture at refresh {ticks}")
            changes += int(last_vendor != vendor)
        require(abs(index - initial - (now - start) * fps / 1_000_000_000) < 1.1,
                f"source cadence drift at refresh {ticks}")
        if hdr10plus_reference is not None:
            check_pq_link(avi, row["bits"], hdr10plus_link)
            if index != picture:
                line = hdr10plus_reference.readline(57).rstrip(b"\r\n")
                require(len(line) == 54, f"missing or malformed HDR10+ reference for picture {index}")
                expected_vendor = bytes.fromhex(line.decode("ascii"))
                check_generated_payload(expected_vendor)
                references += 1
            require(vendor[4:] == expected_vendor, f"HDR10+ payload differs at refresh {ticks}")
        if carrier:
            carrier.read(ticks, index == picture)
            if dv_reference is not None and index != picture:
                line = dv_reference.readline(1031).rstrip(b"\r\n")
                require(len(line) == 4 + len(carrier.payload) * 2,
                        f"missing or malformed Dolby reference for picture {index}")
                reference = bytes.fromhex(line.decode("ascii"))
                require(len(reference) == len(carrier.payload) + 2 and reference[1] in (0, 1),
                        "invalid Dolby picture reference")
                require(reference[0] == carrier.identifier and reference[2:] == carrier.payload,
                        f"Dolby metadata differs at picture {index}")
                require(not require_fel or reference[1], f"missing FEL composition flag at picture {index}")
                matched_dv += 1
                composed += reference[1]
        if row.get("reference") is True:
            require(probe is not None, "reference marker requires a probe")
            check_reference(row, avi, vendor, probe)
            if carrier:
                require(carrier.packets == probe.get("dvCarrierPackets"), "packet count differs from probe")
                if reference_rgb is not None:
                    with reference_rgb.open("rb") as image:
                        require(image.read(PREFIX_BYTES) == carrier.prefix, "reference carrier differs from RGB raster")
            references += 1
        ticks += 1
        previous, picture, last_vendor = now, index, vendor
    require(ticks >= refresh * seconds, "capture too short")
    require(probe is None or references == 1, "mark exactly one PS5 reference refresh")
    if mode == "hdr10plus":
        require(changes > 0, "use material with changing HDR10+ metadata")
    if hdr10plus_reference is not None:
        require(not hdr10plus_reference.read(1), "extra HDR10+ reference data")
    if dv_reference is not None:
        require(not dv_reference.read(1), "extra Dolby picture references")
    if carrier:
        require(not prefixes.read(1), "extra Dolby carrier data")
    return {"mode": mode, "refreshes": ticks, "pictures": picture - initial + 1,
            "width": timing[0], "height": timing[1], "vic": timing[2],
            "vendorChanges": changes, "matchedReferences": references, "islandRefreshes": raw,
            "carrierRefreshes": ticks if carrier else 0, "metadataChanges": carrier.changes if carrier else None,
            "metadataCrc32": carrier.crc if carrier else None,
            "matchedDolbyPictures": matched_dv, "producerFelPictures": composed,
            "result": "trace consistent", "hardwareVerified": False}


class CarrierSequence:
    """Check the producer's metadata ID modulo 16 across an uninterrupted capture."""
    def __init__(self, stream):
        self.stream = stream
        self.prefix = self.payload = self.identifier = None
        self.packets = self.changes = self.crc = 0

    def read(self, tick, held):
        data = self.stream.read(PREFIX_BYTES)
        require(len(data) == PREFIX_BYTES, f"short Dolby carrier at refresh {tick}")
        if held:
            require(data == self.prefix, f"carrier changed within held picture at refresh {tick}")
            return
        try:
            info, payload = decode_carrier(data)
        except ValueError as e:
            raise ValueError(f"refresh {tick}: {e}") from e
        if self.payload is not None:
            changed = self.payload != payload
            require(info["metadataId"] == (self.identifier + changed) % 16,
                    f"Dolby metadata ID discontinuity at refresh {tick}")
            self.changes += int(changed)
        self.prefix, self.payload = data, payload
        self.identifier, self.packets = info["metadataId"], info["packets"]
        # Same record as metadataCrc32 in the PS5 bridge. Count each retired
        # picture once, even when its metadata is identical to the previous one.
        header = bytes([self.identifier]) + len(payload).to_bytes(2, "big")
        self.crc = zlib.crc32(header + payload, self.crc)


def carrier_metadata(path):
    """Recover Pleazyng's Standard DV packets from a captured active RGB24 raster."""
    with path.open("rb") as stream:
        return decode_carrier(stream.read(PREFIX_BYTES))[0]


def decode_carrier(prefix):
    payload = bytearray()
    size = sequence = None
    for index in range(5):
        offset = index*3072*3
        block = prefix[offset:offset+3072*3]
        require(len(block) == 3072*3, "truncated Dolby carrier")
        bits = bytearray(384)
        for i in range(3072):
            # RGB contains the packed 12-bit luma and chroma. Parity of all
            # 24 bits is invariant to the placement of their low nibbles.
            code = block[3*i] ^ block[3*i+1] ^ block[3*i+2]
            bits[i//8] |= (code.bit_count() & 1) << (7-i%8)
        part = bits[:128]
        require(part == bits[128:256] == bits[256:], "Dolby metadata repetitions differ")
        crc = 0xffffffff
        for byte in part[:124]:
            crc ^= byte << 24
            for _ in range(8):
                crc = ((crc << 1) ^ (0x04c11db7 if crc & 0x80000000 else 0)) & 0xffffffff
        require(crc == int.from_bytes(part[124:], "big"), "bad Dolby packet CRC")
        if index == 0:
            sequence = part[1]
            size = int.from_bytes(part[3:5], "big")
            require(82 <= size <= 512 and sequence >> 4 == sequence & 15, "invalid Dolby metadata header")
        start = 3 if index else 5
        count = min(124-start, size-len(payload))
        last = len(payload)+count == size
        kind = (3 if last else 2) if index else (0 if last else 1)
        require(part[0] == kind << 6 and part[1] == sequence and part[2] == 0, "bad Dolby packet sequence")
        require(not any(part[start+count:124]), "nonzero Dolby packet padding")
        payload.extend(part[start:start+count])
        if last:
            break
    require(len(payload) == size and payload[60] == 12 and payload[61] in (0, 2),
            "unrecognized Dolby payload")
    levels = []
    offset = 71
    for _ in range(payload[70]):
        require(offset+5 <= size, "truncated Dolby block")
        length = int.from_bytes(payload[offset:offset+4], "big")
        levels.append(payload[offset+4])
        require(0 < length <= size-offset-5, "invalid Dolby block size")
        offset += 5+length
    require(offset == size and levels[:1] == [1] and payload[71:75] == bytes.fromhex("00000006"),
            "invalid Dolby block table")
    return {"packets": index+1, "metadataId": sequence & 15, "levels": levels, "payloadBytes": size}, payload


def rgb_crc(path, width, height):
    expected = width * height * 3
    require(path.stat().st_size == expected, "expected tightly packed RGB24")
    crc = 0
    with path.open("rb") as stream:
        while block := stream.read(1024 * 1024):
            crc = zlib.crc32(block, crc)
    return crc


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("trace", type=Path)
    cli.add_argument("--mode", choices=(*TV_LED, "low-latency-dv", "hdr10plus", "hdr10", "hlg", "sdr"), required=True)
    cli.add_argument("--refresh", type=Fraction, required=True)
    cli.add_argument("--fps", type=Fraction, required=True)
    cli.add_argument("--seconds", type=int, default=120)
    cli.add_argument("--probe", type=Path)
    cli.add_argument("--rgb", type=Path)
    cli.add_argument("--hdr10plus-reference", type=Path,
                     help="Linux acknowledged vendor payloads, one hex line per unique source picture")
    cli.add_argument("--hdr10plus-link", choices=("rgb10", "rgb12", "yuv422-12"), default="rgb10",
                     help="expected physical link for generated HDR10+ references")
    cli.add_argument("--dv-reference", type=Path,
                     help="Windows or Linux acknowledged Standard DV metadata, one hex line per picture")
    cli.add_argument("--require-fel", action="store_true",
                     help="require the producer FEL composition flag for every matched Dolby picture")
    cli.add_argument("--carrier-prefixes", type=Path,
                     help="first 15360 active RGB24 pixels per refresh, concatenated in trace order")
    cli.add_argument("--require-islands", action="store_true",
                     help="require BCH-protected observations for every present InfoFrame")
    args = cli.parse_args()
    try:
        probe = None
        if args.probe:
            require(args.probe.stat().st_size <= 8*1024*1024, "oversized probe")
            probe = json.loads(args.probe.read_bytes())
            require(isinstance(probe, dict), "invalid PS5 measurements")
        source = args.carrier_prefixes.open("rb") if args.carrier_prefixes else nullcontext()
        hdr = args.hdr10plus_reference.open("rb") if args.hdr10plus_reference else nullcontext()
        dv = args.dv_reference.open("rb") if args.dv_reference else nullcontext()
        with source as prefixes, hdr as vendor, dv as metadata, args.trace.open("rb") as trace:
            report = inspect_trace(trace, args.mode, args.refresh, args.fps, args.seconds,
                                   probe, args.require_islands, prefixes, args.rgb, vendor, metadata, args.require_fel,
                                   args.hdr10plus_link)
        if args.rgb:
            require(args.mode in TV_LED, "RGB carrier requires Standard DV")
            crc = rgb_crc(args.rgb, report["width"], report["height"])
            decoded = carrier_metadata(args.rgb)
            if probe is not None:
                require(crc == probe.get("dvReferenceRgbCrc32"), "captured raster differs from probe")
                require(decoded["packets"] == probe.get("dvCarrierPackets"), "packet count differs from probe")
            report.update(rgbCrc32=crc, carrier=decoded)
        print(json.dumps(report, sort_keys=True))
    except (OSError, ValueError, RecursionError) as error:
        sys.exit(f"HDMI trace rejected: {error}")


if __name__ == "__main__":
    main()
