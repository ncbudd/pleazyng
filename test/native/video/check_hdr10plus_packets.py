# SPDX-License-Identifier: GPL-3.0-or-later
"""Inspect each generated Annex B picture. FFmpeg may reuse earlier side data."""

import sys
from pathlib import Path


def sei_messages(nal):
    content = nal[2:].rstrip(b"\0").replace(b"\0\0\3", b"\0\0")
    if not content.endswith(b"\x80"):
        raise ValueError("missing SEI trailing bits")
    pos = 0

    def field():
        nonlocal pos
        start = pos
        while pos < len(content) - 1 and content[pos] == 255:
            pos += 1
        if pos >= len(content) - 1:
            raise ValueError("truncated SEI header")
        pos += 1
        return (pos - start - 1) * 255 + content[pos - 1]

    while pos < len(content) - 1:
        kind, size = field(), field()
        if pos + size > len(content) - 1:
            raise ValueError("truncated SEI message")
        yield kind, content[pos:pos + size]
        pos += size


def inspect(data):
    messages = []
    pictures = []
    for nal in data.split(b"\0\0\1")[1:]:
        if len(nal) < 3:
            raise ValueError("short NAL")
        unit = (nal[0] >> 1) & 63
        tid = nal[1] & 7
        if unit in (39, 40):
            for kind, payload in sei_messages(nal):
                if kind == 4 and payload.startswith(bytes.fromhex("b5003c000104")):
                    if unit != 39 or len(payload) < 8 or payload[6] != 1:
                        raise ValueError("unexpected HDR10+ suffix or version")
                    messages.append(tid)
        elif unit < 32 and nal[2] & 128:
            if messages and messages != [tid]:
                raise ValueError("duplicate metadata or mismatched temporal ID")
            pictures.append(bool(messages))
            messages.clear()
    if messages:
        raise ValueError("metadata without a picture")
    return pictures


def slices(data):
    return [nal.rstrip(b"\0") for nal in data.split(b"\0\0\1")[1:]
            if nal and (nal[0] >> 1) & 63 < 32]


if __name__ == "__main__":
    stream = Path(sys.argv[1]).read_bytes()
    result = inspect(stream)
    if slices(stream) != slices(Path(sys.argv[3]).read_bytes()):
        sys.exit("compressed picture data changed")
    print(f"Measured prefix SEI on {sum(result)}/{len(result)} pictures")
    if len(result) != 24 or (sys.argv[2] == "full" and not all(result)):
        sys.exit("incomplete HDR10+ picture coverage")
