#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run the PS5 Linux HDMI writer against a simulated ICC and two packet RAMs."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "scripts"))
from check_hdmi_capture import check_mode, inspect_trace, PREFIX_BYTES


def extract(kernel):
    # Compile the actual upstream serializer, including ICC reply checks.
    api = (kernel / "include/linux/ps5.h").read_text()
    driver = (kernel / "drivers/ps5/hdmi.c").read_text()
    spcie = (kernel / "drivers/ps5/spcie.c").read_text()

    def part(source, start, end):
        i = source.index(start)
        return source[i:source.index(end, i)]

    service = next(line for line in api.splitlines() if "ICC_SERVICE_ID_HDMI" in line).strip().rstrip(",")
    return "\n".join([
        part(spcie, "#define ICC_QUERY_OFFSET", "#define ICC_TIMEOUT_MSECS"),
        part(api, "#define ICC_MSG_MIN_SIZE", "\n};") + "\n};",
        f"enum {{ {service} }};",
        part(spcie, "static u16 icc_checksum(", "static irqreturn_t icc_interrupt("),
        part(driver, "#define HDMI_IC_TYPE_FLAVA3", "\n\n"),
        part(driver, "struct icc_i2c_msg {", "static u8 hdmi_ic_type;"),
        part(driver, "static void i2c_init(", "static void i2c_delay("),
        part(driver, "static void i2c_mask(", "static void i2c_waitset("),
        part(driver, "static void i2c_waitclear(", "static void i2c_cmd_3_5("),
    ])


def emulate(kernel, tmp, ffmpeg):
    if kernel.is_file():
        # A full kernel checkout is unnecessary for the host test.
        digest = hashlib.sha256(kernel.read_bytes()).hexdigest()
        if digest != "e52155f19f18df33cacb6e8e379b46da4a70c3133eb00d8830b2fbde29ae6848":
            raise ValueError("unexpected ps5-linux patch, expected 309a293991c1")
        subprocess.run(["git", "apply", "--include=include/linux/ps5.h", "--include=drivers/ps5/hdmi.c",
                        "--include=drivers/ps5/spcie.c",
                        kernel.resolve()], cwd=tmp, check=True)
        kernel = tmp
    (tmp / "ps5-icc.h").write_text(extract(kernel))
    flags = ["-Wall", "-Wextra", "-Werror", "-O2"]
    subprocess.run(["cc", "-std=gnu11", *flags, "-Wno-sign-compare", "-I", tmp, HERE / "emulate.c", "-o", tmp / "chip"], check=True)
    subprocess.run(["c++", "-std=c++17", *flags, HERE / "reference.cpp", "-o", tmp / "ref"], check=True)
    reference = {}
    for line in subprocess.check_output([tmp / "ref"], text=True).splitlines():
        fields = line.split()
        reference[int(fields[0])] = (fields[1], list(map(int, fields[2:34])),
                                     fields[34], list(map(int, fields[35:])))
    results = {}
    transactions = []
    mailbox = []
    measured = subprocess.check_output([tmp / "ref", "--hdr10plus"])
    if len(measured) != 48 * 27:
        raise ValueError("incomplete generated HDR10+ sequence")
    received = []
    for line in subprocess.check_output([tmp / "chip"], input=measured).decode().splitlines():
        if line.startswith("wire "):
            mailbox.append(line[5:])
            continue
        if line.startswith("icc "):
            transactions.append(line[4:])
            continue
        if line.startswith("plus "):
            _, seq, packet = line.split()
            wire = bytes.fromhex(packet)
            offset = len(received) * 27
            if (int(seq) != len(received) + 1 or wire[:3] != bytes([0x81, 1, 27])
                    or sum(wire) % 256 or wire[4:] != measured[offset:offset+27]):
                raise ValueError(f"incorrect HDR10+ packet {seq}")
            received.append(wire)
            continue
        chip, code, avi, vendor = line.split()
        vic = int(code)
        a, ai, v, vi = reference[vic]
        if avi != a or vendor != v or (chip, vic) in results:
            raise ValueError(f"unexpected packet from IC {chip} at VIC {vic}")
        row = dict(avi=avi, aviIsland=ai, vsif=vendor, vsifIsland=vi, bits=8, drm=None)
        check_mode(row, "standard-dv")
        results[chip, vic] = row
    native = subprocess.check_output([tmp / "ref", "--onboard"], text=True).splitlines()
    if len(transactions) != 40 or len(native) != 40:
        raise ValueError("incomplete HDMI controller transactions")
    for index, (app, driver) in enumerate(zip(native, transactions)):
        if app != driver:
            raise ValueError(f"controller request {index} differs: {app} != {driver}")
    print("EMULATION onboard: all 40 native enable/disable messages match the driver byte for byte")
    frames = subprocess.check_output([tmp / "ref", "--mailbox"], text=True).splitlines()
    if len(frames) != 42 or len(mailbox) != 42:
        raise ValueError("incomplete controller envelopes")
    for index, (app, driver) in enumerate(zip(frames, mailbox)):
        if app != driver:
            raise ValueError(f"ICC envelope {index} differs: {app} != {driver}")
    print("EMULATION ICC: 42 complete messages match the pinned mailbox writer, including mute, padding and ID wrap")
    if len(reference) != 10 or set(results) != {(chip, vic) for chip in ("2", "3") for vic in reference}:
        raise ValueError("missing chip or timing")
    print("EMULATION FLAVA3 + VERDE: 20 AVI/VSIF pairs and BCH islands, EDID and fault checks passed")
    if len(received) != 48 or len(set(received)) < 30:
        raise ValueError("incomplete or static HDR10+ transfer")
    print("EMULATION FLAVA3: 48 measured HDR10+ frames, v0/v1, checksum, rollback and hotplug passed")
    if not ffmpeg:
        return
    subprocess.run(["c++", "-std=c++17", *flags, "-I", ffmpeg, "-pthread", "-ffunction-sections",
                    "-fdata-sections", HERE.parent / "tests/dv_load.cpp", ffmpeg / "libavutil/libavutil.a",
                    "-Wl,--gc-sections", "-o", tmp / "picture"], check=True)
    frames = subprocess.check_output([tmp / "picture", "1", "24", "0", "--prefixes"])
    if len(frames) != 24 * PREFIX_BYTES:
        raise ValueError("short emulated scanout")
    for chip in ("2", "3"):
        trace, prefixes = io.StringIO(), io.BytesIO()
        for tick in range(60):
            picture = tick * 24 // 60
            row = dict(results[chip, 97], picture=picture, width=3840, height=2160, ns=tick * 10**9 // 60)
            trace.write(json.dumps(row) + "\n")
            prefixes.write(frames[picture*PREFIX_BYTES:(picture+1)*PREFIX_BYTES])
        trace.seek(0)
        prefixes.seek(0)
        report = inspect_trace(trace, "standard-dv", 60, 24, 1, require_islands=True, prefixes=prefixes)
        if report["metadataChanges"] != 23 or report["hardwareVerified"]:
            raise ValueError("unexpected metadata progression")
        print(f"EMULATION chip {chip}", json.dumps(report))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path, help="pinned linux.patch or patched Linux 7.3.8 directory")
    parser.add_argument("--ffmpeg", type=Path, help="built, pinned PS5 FFmpeg source for 4K raster checks")
    args = parser.parse_args()
    with TemporaryDirectory() as directory:
        emulate(args.kernel, Path(directory), args.ffmpeg)
