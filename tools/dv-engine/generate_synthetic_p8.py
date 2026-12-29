#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make a local, silent B-frame routing test with one generated RPU per picture.

Only handles the single-track, non-fragmented MP4 written below.
Never re-mux a raw HEVC stream with invented DTS/PTS. Keep the encoder's
composition offsets, edit list, sample order and sync sample index intact.
"""
import argparse
import json
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def u32(data, offset):
    return struct.unpack_from(">I", data, offset)[0]


def boxes(data, start, end):
    while start < end:
        require(end - start >= 8, "partial MP4 atom")
        size = u32(data, start)
        require(8 <= size <= end - start, "unexpected MP4 atom size")
        yield bytes(data[start + 4:start + 8]), start
        start += size


def find(data, start, end, kind):
    hits = [offset for name, offset in boxes(data, start, end) if name == kind]
    require(len(hits) == 1, f"expected one {kind!r}")
    return hits[0]


def attach(base, destination, rpu, count, level, compatibility):
    require(rpu.startswith(bytes.fromhex("0000000119")) and b"\x00\x00\x01" not in rpu[4:],
            "expected a single escaped RPU from dovi_tool")
    unit = struct.pack(">IH", len(rpu) - 2, 0x7c01) + rpu[4:]
    with base.open("rb") as source:
        prefix = source.read(4096)
        mdat = next(pos for name, pos in boxes(prefix, 0, base.stat().st_size) if name == b"mdat")
        end = mdat + u32(prefix, mdat)
        source.seek(end)
        movie = bytearray(source.read())
        require(movie[4:8] == b"moov" and u32(movie, 0) == len(movie), "expected trailing movie")
        path = [0]
        for kind in (b"trak", b"mdia", b"minf", b"stbl"):
            parent = path[-1]
            path.append(find(movie, parent + 8, parent + u32(movie, parent), kind))
        table = path[-1]

        def child(kind):
            return find(movie, table + 8, table + u32(movie, table), kind)

        stsz, stco, stsd = child(b"stsz"), child(b"stco"), child(b"stsd")
        chunk_count = u32(movie, stco + 12)
        require(1 <= chunk_count <= count and u32(movie, stco) == 16 + chunk_count * 4 and
                u32(movie, stco + 16) == mdat + 8, "invalid video chunk table")
        require(u32(movie, stsz + 12) == 0 and u32(movie, stsz + 16) == count and
                u32(movie, stsz) == 20 + count * 4, "unexpected sample sizes")
        entry = stsd + 16
        require(u32(movie, stsd + 12) == 1 and movie[entry + 4:entry + 8] == b"hvc1", "expected hvc1")
        at = entry + u32(movie, entry)
        require(at == stsd + u32(movie, stsd), "unexpected trailing description")
        chunks = list(boxes(movie, entry + 86, at))
        require(not any(k in (b"dvcC", b"dvvC") for k, _ in chunks), "unexpected Dolby record")
        hvcc = find(movie, entry + 86, at, b"hvcC")
        require(movie[hvcc + 29] & 3 == 3, "expected four-byte NAL lengths")
        record = struct.pack(">I4s5B19x", 32, b"dvvC", 1, 0, 8 << 1, (level << 3) | 5, compatibility << 4)
        for parent in [*path, stsd, entry]:
            struct.pack_into(">I", movie, parent, u32(movie, parent) + len(record))
        source.seek(mdat + 8)
        with destination.open("xb") as out:
            out.write(prefix[:mdat])
            out.write(struct.pack(">I4s", end - mdat + count * len(unit), b"mdat"))
            # Large tracks are split into several consecutive chunks.
            chunk = 0
            for i in range(count):
                entry_offset = stco + 16 + 4 * chunk
                if chunk < chunk_count and u32(movie, entry_offset) == source.tell():
                    struct.pack_into(">I", movie, entry_offset, out.tell())
                    chunk += 1
                offset = stsz + 20 + 4 * i
                size = u32(movie, offset)
                require(0 < size <= end - source.tell(), "sample outside media data")
                out.write(source.read(size))
                out.write(unit)
                struct.pack_into(">I", movie, offset, size + len(unit))
            require(source.tell() == end and chunk == chunk_count, "unexpected chunk boundaries")
            out.write(movie[:at] + record + movie[at:])


def verify(path, count, compatibility, transfer):
    result = subprocess.check_output([
        "ffprobe", "-v", "error", "-threads", "2", "-select_streams", "v:0", "-show_entries",
        "stream=color_transfer,time_base:stream_side_data:frame=pts,pict_type:frame_side_data=side_data_type",
        "-of", "json", str(path)])
    probe = json.loads(result)
    stream, = probe["streams"]
    record, = [r for r in stream["side_data_list"] if "dv_profile" in r]
    require(record["dv_profile"] == 8 and record["dv_bl_signal_compatibility_id"] == compatibility
            and stream["color_transfer"] == transfer, "wrong compatible base")
    frames = probe["frames"]
    num, den = map(int, stream["time_base"].split("/"))
    require(len(frames) == count and any(f["pict_type"] == "B" for f in frames), "lost video or reordering")
    for i, frame in enumerate(frames):
        require(frame["pts"] * num * 24 == i * den, f"incorrect PTS at frame {i}")
        side = [r["side_data_type"] for r in frame.get("side_data_list", [])]
        require(side.count("Dolby Vision RPU Data") == 1 and side.count("Dolby Vision Metadata") == 1,
                f"missing or invalid RPU on frame {i}")


def generate(destination, tool, profile, seconds, resolution):
    size, level = {"uhd": ("3840x2160", 6), "hd": ("1920x1080", 3), "test": ("128x72", 1)}[resolution]
    compatibility = int(profile[-1])
    transfer, trc = ("smpte2084", 16) if compatibility == 1 else ("arib-std-b67", 18)
    count = seconds * 24
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        base, clip = root / "base.mp4", root / "test.mp4"
        params = "pools=none:frame-threads=2:log-level=error:keyint=48:bframes=2:b-adapt=0:colorprim=9:colormatrix=9"
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-filter_threads", "1", "-f", "lavfi",
                        "-i", f"testsrc2=size={size}:rate=24", "-frames:v", str(count), "-c:v", "libx265",
                        "-preset", "ultrafast", "-pix_fmt", "yuv420p10le", "-color_range", "tv", "-color_trc",
                        transfer, "-color_primaries", "bt2020", "-colorspace", "bt2020nc", "-x265-params",
                        f"{params}:transfer={trc}", "-tag:v", "hvc1", str(base)], check=True)
        config = root / "meta.json"
        config.write_text(json.dumps({"length": 1}))
        binary = root / "rpu.bin"
        subprocess.run([tool, "generate", "-j", str(config), "-o", str(binary), "--profile", profile,
                        "--long-play-mode", "true"], check=True)
        attach(base, clip, binary.read_bytes(), count, level, compatibility)
        verify(clip, count, compatibility, transfer)
        with clip.open("rb") as source, destination.open("xb") as out:
            shutil.copyfileobj(source, out)
    print(f"Verified {count} frames at {size}p24, profile {profile}, transfer {transfer}, one RPU per frame")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--dovi-tool", default="dovi_tool")
    parser.add_argument("--profile", default="8.1", choices=["8.1", "8.4"])
    parser.add_argument("--seconds", default=10, type=int)
    parser.add_argument("--resolution", choices=("uhd", "hd", "test"), default="uhd")
    args = parser.parse_args()
    if not 1 <= args.seconds <= 120 or args.destination.exists():
        parser.error("choose 1 to 120 seconds and a new output file")
    generate(args.destination, args.dovi_tool, args.profile, args.seconds, args.resolution)
