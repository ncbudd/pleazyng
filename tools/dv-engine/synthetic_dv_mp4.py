# SPDX-License-Identifier: GPL-3.0-or-later
"""Flat single-track MP4 helpers for synthetic Dolby Vision inputs only."""
import struct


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


def sample_description(movie):
    require(movie[4:8] == b"moov" and u32(movie, 0) == len(movie), "expected trailing movie")
    path = [0]
    for kind in (b"trak", b"mdia", b"minf", b"stbl", b"stsd"):
        parent = path[-1]
        path.append(find(movie, parent + 8, parent + u32(movie, parent), kind))
    stsd = path[-1]
    entry = stsd + 16
    require(u32(movie, stsd + 12) == 1 and movie[entry + 4:entry + 8] == b"hvc1", "expected hvc1")
    at = entry + u32(movie, entry)
    require(at == stsd + u32(movie, stsd), "unexpected trailing description")
    return path + [entry], at


def decoder_configuration(file, kind):
    """Read the named HEVC configuration from the actual video sample entry."""
    with file.open("rb") as source:
        prefix = source.read(4096)
        mdat = next(pos for name, pos in boxes(prefix, 0, file.stat().st_size) if name == b"mdat")
        source.seek(mdat + u32(prefix, mdat))
        movie = source.read()
    path, at = sample_description(movie)
    config = find(movie, path[-1] + 86, at, kind)
    record = movie[config + 8:config + u32(movie, config)]
    require(len(record) >= 23 and record[0] == 1 and record[21] & 3 == 3, "expected HEVC configuration")
    return record


def attach_samples(base, destination, units, record, *, before_slice=False):
    count = len(units)
    with base.open("rb") as source:
        prefix = source.read(4096)
        mdat = next(pos for name, pos in boxes(prefix, 0, base.stat().st_size) if name == b"mdat")
        end = mdat + u32(prefix, mdat)
        source.seek(end)
        movie = bytearray(source.read())
        path, at = sample_description(movie)
        table, entry = path[-3], path[-1]

        def child(kind):
            return find(movie, table + 8, table + u32(movie, table), kind)

        stsz, stco = child(b"stsz"), child(b"stco")
        chunk_count = u32(movie, stco + 12)
        require(1 <= chunk_count <= count and u32(movie, stco) == 16 + chunk_count * 4 and
                u32(movie, stco + 16) == mdat + 8, "invalid video chunk table")
        require(u32(movie, stsz + 12) == 0 and u32(movie, stsz + 16) == count and
                u32(movie, stsz) == 20 + count * 4, "unexpected sample sizes")
        chunks = list(boxes(movie, entry + 86, at))
        require(not any(k in (b"dvcC", b"dvvC") for k, _ in chunks), "unexpected Dolby record")
        hvcc = find(movie, entry + 86, at, b"hvcC")
        require(movie[hvcc + 29] & 3 == 3, "expected four-byte NAL lengths")
        for parent in path:
            struct.pack_into(">I", movie, parent, u32(movie, parent) + len(record))
        source.seek(mdat + 8)
        with destination.open("xb") as out:
            out.write(prefix[:mdat])
            out.write(struct.pack(">I4s", end - mdat + sum(map(len, units)) + (4 * count if before_slice else 0), b"mdat"))
            # Large tracks are split into several consecutive chunks.
            chunk = 0
            for i, unit in enumerate(units):
                entry_offset = stco + 16 + 4 * chunk
                if chunk < chunk_count and u32(movie, entry_offset) == source.tell():
                    struct.pack_into(">I", movie, entry_offset, out.tell())
                    chunk += 1
                offset = stsz + 20 + 4 * i
                size = u32(movie, offset)
                require(0 < size <= end - source.tell(), "sample outside media data")
                sample = source.read(size)
                if before_slice:
                    # Keep AUD and parameter sets in place. The SEI belongs
                    # to this slice's temporal sublayer, including B frames.
                    pos = first_slice(sample)
                    require(unit[:2] == bytes([78, 1]), "expected a layer-zero HEVC prefix SEI")
                    out.write(sample[:pos])
                    out.write(struct.pack(">I", len(unit)))
                    out.write(bytes([78, sample[pos + 5] & 7]) + unit[2:])
                    out.write(sample[pos:])
                    size += 4
                else:
                    out.write(sample)
                    out.write(unit)
                struct.pack_into(">I", movie, offset, size + len(unit))
            require(source.tell() == end and chunk == chunk_count, "unexpected chunk boundaries")
            out.write(movie[:at] + record + movie[at:])


def first_slice(sample):
    pos = 0
    while pos + 6 <= len(sample):
        size = u32(sample, pos)
        require(2 <= size <= len(sample) - pos - 4, "invalid HEVC length")
        if sample[pos + 4] >> 1 < 32:
            require(size >= 3 and sample[pos + 6] & 128 and sample[pos + 5] & 7, "expected a first slice")
            return pos
        pos += 4 + size
    raise ValueError("missing video slice")
