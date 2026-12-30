"""Prepare the iOS codec lock in memory as part of the native pin update."""
from __future__ import annotations

import json
import os
import re
from pathlib import Path
from zipfile import ZipFile

from ..prepare_native_downloads import pinned_asset
from . import build_ffmpeg_codec_registry as build
from . import measure_ffmpeg_codec_registry as measure

REPO = "snapetech-org/mpv-build"
TAG = "binaries-apple"
BASE = f"https://github.com/{REPO}/releases/download/{TAG}"
FRAMEWORKS = ("Libavcodec", "Libavutil", "Libavfilter", "Libmpv")


def inspect_device(path: Path, name: str, profile: dict, checksum: str) -> dict:
    """Recompute device digests only for archives with the reviewed codec contract."""
    spec = profile["artifacts"][name]
    device = spec["device_path"]
    build.require(device == f"{name}.xcframework/ios-arm64/{name}.framework/{name}",
                  f"Unexpected {name} iOS device path")
    build.require(measure.file_digest(path) == checksum, f"Wrong {name} archive digest")
    with ZipFile(path) as bundle:
        build.require(bundle.namelist().count(device) == 1, f"Missing or repeated {name} device binary")
        entry = bundle.getinfo(device)
        build.require(0 < entry.file_size <= 128 * 1024**2, f"Invalid {name} device binary size")
        binary = bundle.read(entry)
        headers = profile["headers"].get(name.lower())
        if headers is not None:
            prefix = str(Path(device).parent) + "/Headers/"
            actual = {}
            for item in bundle.infolist():
                if item.is_dir() or not item.filename.startswith(prefix):
                    continue
                leaf = item.filename[len(prefix):]
                build.require(leaf in headers and leaf not in actual and 0 < item.file_size <= 2 * 1024**2,
                              f"Unexpected {name} header {leaf}")
                actual[leaf] = build.digest(bundle.read(item))
            build.require(actual == headers, f"Review changed {name} headers before moving the codec pin")

    result = {"device_sha256": build.digest(binary)}
    thin = measure.thin_archive(binary)
    build.require(len(thin) > 8, f"Empty {name} static archive")
    if name == "Libavcodec":
        objects = [raw for member, raw, _ in measure.archive_members(thin) if member == "allcodecs.o"]
        build.require(len(objects) == 1, "Expected one iOS allcodecs.o")
        # Verify the vendor's complete list, including every omitted encoder.
        # Never derive the reviewed list or its ordering from the new package.
        build.verify_object(objects[0], profile, full=True)
        result.update(thin_sha256=build.digest(thin), registry_object_sha256=build.digest(objects[0]))
    return result


def prepare(root: Path, manifests: Path, revision: str) -> str:
    """Return the proposed lock text. The caller stages it with every other pin."""
    profile = build.load_lock(root)
    build.require(set(profile["artifacts"]) == set(FRAMEWORKS) and
                  set(profile["headers"]) == {"libavcodec", "libavutil"}, "Incomplete iOS codec lock")
    ffmpeg = json.loads((manifests / "versions.json").read_bytes())["components"]["ffmpeg"]
    apple = ffmpeg.get("overrides", {}).get("apple", ffmpeg)
    build.require(apple["commit"] == profile["source_commit"], "Review the iOS FFmpeg source change")
    group = json.loads((manifests / "artifacts.json").read_bytes())["platforms"]["apple"]
    build.require(group["assetBase"] == BASE, "Unexpected Apple artifact source")
    swift = build.read_file(manifests / "Package.swift")
    targets = re.findall(
        r'\.binaryTarget\(\s*name:\s*"([^"]+)",\s*url:\s*"([^"]+)",\s*checksum:\s*"([0-9a-f]{64})"\s*\)',
        swift.decode("utf-8"),
    )
    cache = Path(os.environ.get("PLEAZYNG_NATIVE_DOWNLOAD_CACHE", manifests / "downloads"))
    for name in FRAMEWORKS:
        spec = profile["artifacts"][name]
        library = "libmpv" if name == "Libmpv" else "FFmpeg"
        package = group["libraries"][library]["frameworks"][name]
        asset, checksum = package["asset"], package["checksum"]
        build.require(re.fullmatch(rf"{name}-[0-9a-f]{{12}}\.xcframework\.zip", asset),
                      f"Unexpected {name} archive name")
        url = f"{BASE}/{asset}"
        build.require([(u, digest) for target, u, digest in targets if target == name] == [(url, checksum)],
                      f"Package.swift and artifacts.json disagree for {name}")
        if checksum != spec["sha256"]:
            path = pinned_asset(REPO, TAG, asset, checksum, cache)
            spec.update(inspect_device(path, name, profile, checksum))
        if name == "Libmpv":
            receipt = package["capabilities"]["binarySha256"]
            build.require(receipt[spec["device_path"]] == spec["device_sha256"],
                          "Libmpv receipt differs from the iOS device binary")
        spec.update(url=url, sha256=checksum)

    profile.update(mpv_build_revision=revision, package_manifest_sha256=build.digest(swift))
    return json.dumps(profile, indent=2) + "\n"
