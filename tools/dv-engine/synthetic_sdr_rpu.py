# SPDX-License-Identifier: GPL-3.0-or-later
"""An SDR-base diagnostic for legacy 8.2 readers. Only for these neutral bars.

Map each bar to the same display luminance in limited PQ. Chroma stays
neutral. The segments between bars are interpolants, not a colour grade.
"""
import struct

BARS = (64, 100, 160, 256, 400, 620, 940, 940)
PIVOTS = (0, *BARS[:-1], 1023)
DENOM = 1 << 23


def write_frame(path, width, height):
    """Write a single planar, limited-range 10-bit 4:2:0 test card."""
    assert width % len(BARS) == height % 2 == 0
    row = b"".join(struct.pack("<H", value) * (width // len(BARS)) for value in BARS)
    with path.open("xb") as data:
        for _ in range(height):
            data.write(row)
        neutral = struct.pack("<H", 512) * (width // 2)
        for _ in range(height):
            data.write(neutral)


def pq(code):
    # BT.1886 ideal black, 100 cd/m² reference white, ST 2084 inverse EOTF.
    linear = min(1, max(0, (code - 64) / 876)) ** 2.4
    v = (linear / 100) ** (2610 / 16384)
    return ((3424 + 2413 * 32 * v) / (4096 + 2392 * 32 * v)) ** (2523 / 32)


def _bits(value, width):
    if value < 0:
        value += 1 << width
    assert 0 <= value < 1 << width
    return f"{value:0{width}b}"


def _ue(value):
    return _bits(value + 1, 2 * (value + 1).bit_length() - 1)


def _coef(value):
    integer, fraction = divmod(round(value * DENOM), DENOM)
    return _ue(2 * abs(integer) - int(integer > 0)) + _bits(fraction, 23)


def _mapping():
    curves = (PIVOTS, (0, 1023), (0, 1023))
    result = _ue(0) * 3  # mapping id, colour space and chroma format
    for pivots in curves:
        result += _ue(len(pivots) - 2) + _bits(0, 10)
        result += "".join(_bits(b - a, 10) for a, b in zip(pivots, pivots[1:]))
    result += _ue(0) * 2  # no partitions
    for channel, pivots in enumerate(curves):
        for a, b in zip(pivots, pivots[1:]):
            slope, offset = 1, 0
            if channel == 0:
                slope = 876 * (pq(b) - pq(a)) / (b - a)
                offset = (64 + 876 * pq(a) - a * slope) / 1024
            result += _ue(0) * 2 + "0" + _coef(offset) + _coef(slope)
    return result


def _display():
    # Limited Y'CbCr BT.2020 to RGB, then RGB to LMS.
    result = _ue(0) * 2 + _ue(1)
    result += "".join(_bits(v, 16) for v in (9574, 0, 13802, 9574, -1540, -5348, 9574, 17610, 0))
    result += "".join(_bits(v, 32) for v in (1 << 24, 1 << 27, 1 << 27))
    result += "".join(_bits(v, 16) for v in (7222, 8771, 390, 2654, 12430, 1300, 0, 422, 15962))
    peak = round(4095 * pq(940))
    average = round(4095 * sum(map(pq, BARS)) / len(BARS))
    result += _bits(65535, 16) + _bits(0, 64) + _bits(12, 5) + _bits(1, 6)
    result += _bits(0, 12) + _bits(peak, 12) + _bits(42, 10)
    level1 = _ue(5) + _bits(1, 8) + _bits(0, 12) + _bits(peak, 12) + _bits(average, 12) + "0000"
    level5 = _ue(7) + _bits(5, 8) + _bits(0, 56)
    return result + _ue(2), level1 + level5


def _align(bits):
    return bits + "0" * (-len(bits) % 8)


def _crc(data):
    crc = 0xffffffff
    for value in data:
        crc ^= value << 24
        for _ in range(8):
            crc = ((crc << 1) & 0xffffffff) ^ (0x04c11db7 if crc >> 31 else 0)
    return crc


def rpu():
    # Type 2, format 18, profile 1, fixed point, limited BL, 10/10/12 bit,
    # no EL residual or inherited mapping. Each access unit stands alone.
    header = _bits(2, 6) + _bits(18, 11) + _bits(1, 4) + _bits(0, 4) + "1000"
    header += _ue(23) + "010" + _ue(2) * 2 + _ue(4) + "00000110"
    display, extensions = _display()
    bits = _align(_align(header + _mapping() + display) + extensions)
    data = int(bits, 2).to_bytes(len(bits) // 8, "big")
    escaped = bytearray.fromhex("0000000119")
    for value in data + struct.pack(">IB", _crc(data), 0x80):
        if value <= 3 and escaped.endswith(b"\x00\x00"):
            escaped.append(3)
        escaped.append(value)
    return bytes(escaped)
