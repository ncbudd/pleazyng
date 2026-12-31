"""Validate console payloads both before upload and after release assembly."""
import argparse
from hashlib import sha256
import io
import json
from pathlib import Path
import re
import struct
import tarfile
from xml.etree import ElementTree as ET
from zipfile import ZipFile

FILES = {
    "switch2": ("pleazyng-switch2.nro", "pleazyng-switch2-source.tar.gz"),
    "xbox": ("pleazyng-xbox-x64.msixbundle", "pleazyng-xbox-dependencies.zip"),
}


def require(ok, what):
    if not ok:
        raise ValueError(what)


def switch(nro, archive, version):
    data = nro.read_bytes()
    require(len(data) > 1024*1024 and data[16:20] == b"NRO0", "invalid NRO")
    end, = struct.unpack_from("<I", data, 24)
    require(end >= 128 and data[end:end+4] == b"ASET", "missing asset header")
    offset, size = struct.unpack_from("<QQ", data, end+24)
    base = end + offset
    require(size >= 0x4000 and base + size <= len(data), "missing NACP")
    require(data[base:base+9] == b"Pleazyng\0", "wrong Switch title")
    require(data[base+0x3060:base+0x3070].split(bytes(1))[0].decode() == version, "wrong Switch version")
    with tarfile.open(archive) as sources:
        for name in ("player/LICENSE", "player/NOTICE.pleazyng", "player/source/portable_fel.h",
                     "player/source/fel.h", "player/source/video.c", "devkit/Dockerfile",
                     "pleazyng/LICENSE", "player/Makefile",
                     "player/source/midpoint.h", "player/source/motion_weights.hpp",
                     "player/source/picture_timing.h", "player/source/soak.h",
                     "player/source/measure.h", "player/source/grid_stats.h",
                     "player/source/motion_pacing.h", "player/source/fel_policy.h",
                     "player/source/pane_audio.h", "player/source/video_budget.h",
                     "player/source/game_avc.h", "player/source/game.c",
                     "player/LICENSE.cJSON", "player/source/cJSON.c", "player/source/watch.c",
                     "player/source/party_port.cpp", "player/source/party.hpp",
                     "player/source/party_socket.hpp", "player/source/party_wire.inc",
                     "player/source/record_ts.h", "player/source/record.c",
                     "player/source/record_window.h", "player/source/record_hls.h",
                     "player/source/extras.c", "player/source/novel.h"):
            require(sources.getmember(name).size > 0, name)
        require("player/source/updatefetch.c" not in sources.getnames(), "foreign updater")


def xbox(bundle, deps, version):
    with ZipFile(bundle) as z:
        require(z.testzip() is None and "AppxSignature.p7x" in z.namelist(), "unsigned or damaged bundle")
        manifest = ET.fromstring(z.read("AppxMetadata/AppxBundleManifest.xml"))
        packages = [p for p in manifest.findall(".//{*}Package") if p.get("Type") == "application"]
        require(len(packages) == 1 and packages[0].get("Architecture") == "x64", "Xbox architecture")
        with ZipFile(io.BytesIO(z.read(packages[0].attrib["FileName"]))) as pkg:
            app = ET.fromstring(pkg.read("AppxManifest.xml"))
            ident = app.find("{*}Identity")
            require(ident.get("Name") == "SnapeTechnologies.Pleazyng.Xbox" and
                    ident.get("Version") == version + ".0", "Xbox package identity")
            require(app.find(".//{*}TargetDeviceFamily").get("Name") == "Windows.Xbox", "Xbox family")
            exe = pkg.read(app.find(".//{*}Application").attrib["Executable"])
            require(exe[:2] == b"MZ" and exe[struct.unpack_from("<I", exe, 60)[0]:][:6] == b"PE\0\0d\x86",
                    "missing AMD64 executable")
            names = {name.lower() for name in pkg.namelist()}
            for dll in ("avcodec-62.dll", "avformat-62.dll", "avutil-60.dll", "swresample-6.dll"):
                require(dll in names and pkg.getinfo(dll).file_size > 0, f"missing UWP decoder library {dll}")
            require("ffmpeg-version.txt" in names and any(name.startswith("ffmpeg-licenses/") for name in names),
                    "missing FFmpeg attribution")
            require("stb-license.txt" in names, "missing reader attribution")
            require(pkg.testzip() is None, "corrupt inner MSIX")
    with ZipFile(deps) as z:
        require(z.testzip() is None and "Pleazyng.cer" in z.namelist(), "missing Dev Mode certificate")
        with ZipFile(io.BytesIO(z.read("Microsoft.VCLibs.x64.14.00.appx"))) as runtime:
            ident = ET.fromstring(runtime.read("AppxManifest.xml")).find("{*}Identity")
            require(ident.get("Name") == "Microsoft.VCLibs.140.00" and
                    ident.get("ProcessorArchitecture") == "x64", "wrong VCLibs")


def verify(platform, folder, version, source, write=False):
    require(re.fullmatch(r"[0-9a-f]{40}", source) and re.fullmatch(r"\d+\.\d+\.\d+", version), "invalid source or version")
    names = FILES[platform]
    receipt = folder / f"pleazyng-{platform}-provenance.json"
    require(all(p.is_file() and not p.is_symlink() and p.name in (*names, receipt.name)
                for p in folder.iterdir()), "unexpected console payload")
    files = [folder / name for name in names]
    (switch if platform == "switch2" else xbox)(*files, version)
    record = dict(platform=platform, version=version, source=source, hardware_verified=False,
                  models=["Switch 2"] if platform == "switch2" else ["Xbox Series S", "Xbox Series X"],
                  sha256={p.name: sha256(p.read_bytes()).hexdigest() for p in files})
    if write:
        receipt.write_text(json.dumps(record, indent=2) + "\n")
    require(json.loads(receipt.read_text()) == record, "payload or revision mismatch")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("platform", choices=FILES)
    parser.add_argument("folder", type=Path)
    parser.add_argument("version")
    parser.add_argument("source")
    parser.add_argument("--write", action="store_true")
    verify(**vars(parser.parse_args()))
