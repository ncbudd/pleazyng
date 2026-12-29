#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build local panel controls from a portable P7 fixture and a generated P8.4 clip."""
import argparse
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

from generate_synthetic_p7 import _sha256, validate_mp4_packets
from synthetic_dv_mp4 import attach_samples, first_slice, require


def ffmpeg(*args):
    return ["ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1", "-filter_threads", "1", *args]


def probe(path):
    return json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_streams",
        "-show_entries", "packet=pts,dts,duration,size,pos", "-of", "json", str(path)
    ]))


def pipe(commands, output=None):
    # Start the consumer chain without a shell and check every stage.
    processes = []
    try:
        previous = None
        for index, command in enumerate(commands):
            target = output if index == len(commands) - 1 else subprocess.PIPE
            process = subprocess.Popen(command, stdin=previous, stdout=target)
            processes.append(process)
            if previous is not None:
                previous.close()
            previous = process.stdout
        for process in reversed(processes):
            status = process.wait()
            if status:
                raise subprocess.CalledProcessError(status, process.args)
    finally:
        for process in processes:
            if process.stdout:
                process.stdout.close()
            if process.poll() is None:
                process.kill()
            process.wait()


def measurements(base, temp, count, sdr):
    helper, obj, metadata = temp / "meter", temp / "sdr.o", temp / "metadata"
    subprocess.run([os.environ.get("CC", "cc"), "-O3", "-std=gnu11", "-pthread", "-c",
                    str(Path(__file__).with_name("sdr_control.c")), "-o", str(obj)], check=True)
    subprocess.run([os.environ.get("CXX", "c++"), "-O3", "-std=c++17", "-pthread", str(obj),
                    str(Path(__file__).with_name("hdr10plus_control.cc")), "-o", str(helper)], check=True)
    # Only the actual image crosses these pipes. Direct FFmpeg transcoding
    # can otherwise retain HDR mastering data on a BT.709 output track.
    encoding = ffmpeg("-probesize", "32", "-analyzeduration", "1", "-thread_queue_size", "1",
                      "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "3840x2160", "-r", "24000/1001",
                      "-i", "-", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,"
                      "setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=limited",
                      "-c:v", "libx264", "-preset", "ultrafast", "-threads:v", "1", "-crf", "15",
                      "-x264-params", "colorprim=bt709:transfer=bt709:colormatrix=bt709",
                      "-movflags", "+write_colr", "-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709",
                      "-color_trc", "bt709", "-video_track_timescale", "24000", str(sdr))
    # Bound peak memory on small hosts. The flat test bars compress
    # losslessly. Never hold the decoder and encoder frame pools together.
    pq, rgb = temp / "pq.gz", temp / "rgb.gz"
    decode = ffmpeg("-i", str(base), "-pix_fmt", "yuv420p10le", "-threads:v", "1",
                    "-thread_queue_size", "1", "-f", "rawvideo", "-")
    with pq.open("xb") as out:
        pipe([decode, ["gzip", "-1"]], out)
    with rgb.open("xb") as out:
        pipe([["gzip", "-dc", str(pq)], [str(helper), str(metadata)], ["gzip", "-1"]], out)
    pipe([["gzip", "-dc", str(rgb)], encoding])
    data = metadata.read_bytes()
    units = []
    while data:
        size = data[0]
        require(2 < size < len(data), "invalid prefix size")
        units.append(data[1:1 + size])
        data = data[1 + size:]
    require(len(units) == count, "incomplete measurement")
    return units


def sample(stream, packet):
    stream.seek(int(packet["pos"]))
    return stream.read(int(packet["size"]))


def verify_plus(base, control, packets, updates):
    result = probe(control)
    validate_mp4_packets(result, len(packets))
    with base.open("rb") as src, control.open("rb") as dst:
        for before, after, unit in zip(packets, result["packets"], updates, strict=True):
            require(before["pts"] == after["pts"] and before["dts"] == after["dts"], "changed timing")
            original = sample(src, before)
            pos = first_slice(original)
            sei = bytes([78, original[pos + 5] & 7]) + unit[2:]
            expected = original[:pos] + struct.pack(">I", len(sei)) + sei + original[pos:]
            require(sample(dst, after) == expected, "unexpected sample change")


def build(folder, hlg, destination, repeats):
    manifest = json.loads((folder / "manifest.json").read_text())
    base = folder / "base.mp4"
    require(_sha256(base) == manifest["sha256"]["base.mp4"], "use an intact portable P7 fixture")
    meta = probe(base)
    stream, = meta["streams"]
    require((stream["width"], stream["height"], stream["color_transfer"], stream["color_space"],
             stream["color_range"], stream["time_base"]) ==
            (3840, 2160, "smpte2084", "bt2020nc", "tv", "1/24000"), "unexpected PQ base")
    hlg_meta = probe(hlg)
    source, = hlg_meta["streams"]
    require(source["color_transfer"] == "arib-std-b67" and any(
        s.get("dv_profile") == 8 and s.get("dv_bl_signal_compatibility_id") == 4
        for s in source.get("side_data_list", [])), "expected P8.4 HLG")
    count = manifest["frame_count"]
    validate_mp4_packets(meta, count)
    destination.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        plus = root / "plus.mp4"
        # Decode emits presentation order. Attach each measurement to its
        # original compressed access unit before repeating any complete GOP.
        sdr = root / "sdr.mp4"
        by_time = measurements(base, root, count, sdr)
        units = [by_time[p["pts"] // 1001] for p in meta["packets"]]
        attach_samples(base, plus, units, b"", before_slice=True)
        verify_plus(base, plus, meta["packets"], units)
        for name, path, transfer in [("HDR10", base, "smpte2084"), ("HDR10Plus", plus, "smpte2084"),
                                     ("SDR", sdr, "bt709"), ("HLG", hlg, "arib-std-b67")]:
            out = destination / (name + ".mp4")
            source_hlg = path == hlg
            options = ["-bsf:v", "dovi_rpu=strip=1"] if source_hlg else []
            subprocess.run(ffmpeg("-stream_loop", "0" if source_hlg else str(repeats - 1), "-i", str(path),
                                  "-map", "0:v:0", "-c:v", "copy", *options,
                                  "-video_track_timescale", "24000", str(out)), check=True)
            output = probe(out)
            track, = output["streams"]
            require(track.get("color_transfer") == transfer and not any(
                "dv_profile" in s for s in track.get("side_data_list", [])), "incorrect fallback tags")
            if name == "SDR":
                require(track["color_primaries"] == track["color_space"] == "bt709" and
                        not track.get("side_data_list"), "SDR inherited HDR metadata")
            if source_hlg:
                require(len(output["packets"]) == len(hlg_meta["packets"]), "incomplete HLG")
            else:
                validate_mp4_packets(output, count * repeats)
            print(name, len(output["packets"]), transfer)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("p7", type=Path, help="directory from generate_synthetic_p7.py --portable")
    parser.add_argument("hlg", type=Path, help="file from generate_synthetic_p8.py --profile 8.4")
    parser.add_argument("output", type=Path, help="new output directory")
    parser.add_argument("--repeat", type=int, default=1, help="repeat the P7 base controls only")
    args = parser.parse_args()
    if not 1 <= args.repeat <= 120:
        parser.error("use 1 to 120 repeats")
    build(args.p7, args.hlg, args.output, args.repeat)
