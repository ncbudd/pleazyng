#!/usr/bin/env python3
"""Archive exact Tizen native sources without VCS stores or FetchContent builds."""
from __future__ import annotations

import gzip
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import stat
import subprocess
import tarfile
import tempfile
import zipfile


def digest(path: Path) -> str:
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            checksum.update(block)
    return checksum.hexdigest()


def _fetchcontent_build(path: Path, root: Path) -> bool:
    relative = path.relative_to(root)
    if len(relative.parts) != 2 or relative.parts[0] not in {"torrent-dependencies", "romm-dependencies"}:
        return False
    for suffix in ("-build", "-subbuild"):
        if path.name.endswith(suffix):
            source = path.with_name(path.name[:-len(suffix)] + "-src")
            # Exclude only the generated FetchContent work trees whose full
            # extracted source is present alongside them.
            return source.is_dir() and not source.is_symlink()
    return False


def source_entries(root: Path) -> tuple[list[Path], list[dict]]:
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Corresponding native sources must be a regular directory")
    included, excluded = [], []
    for current, directories, files in os.walk(root, topdown=True, followlinks=False):
        directory = Path(current)
        for name in sorted(directories + files):
            path = directory / name
            relative = path.relative_to(root).as_posix()
            is_vcs = name in {".git", ".hg", ".svn"}
            is_cache = _fetchcontent_build(path, root)
            if is_vcs or is_cache:
                excluded.append({"path": relative, "reason": "version-control-store" if is_vcs else "generated-fetchcontent-build"})
                if name in directories:
                    directories.remove(name)
                continue
            info = path.lstat()
            if stat.S_ISLNK(info.st_mode):
                target = os.readlink(path)
                if os.path.isabs(target) or not path.resolve().is_relative_to(root.resolve()):
                    raise ValueError(f"Unsafe corresponding-source link: {relative}")
                included.append(path)
            elif stat.S_ISREG(info.st_mode):
                included.append(path)
            elif not stat.S_ISDIR(info.st_mode):
                raise ValueError(f"Special file in corresponding source: {relative}")
        directories.sort()
    return sorted(included), excluded


def _sqlite_archive_is_redundant(sources: Path, pins: dict) -> bool:
    archive = sources / "sqlite.zip"
    if not archive.is_file() or archive.is_symlink() or digest(archive) != pins.get("sqlite_sha256"):
        return False
    # Confirm all compilation inputs byte-for-byte, not just a similarly named
    # extracted directory. The original published archive remains identified
    # by its URL/SHA in the source manifest and checked-in build recipe.
    with zipfile.ZipFile(archive) as compressed:
        for name in ("sqlite3.c", "sqlite3.h", "sqlite3ext.h"):
            entries = [item for item in compressed.infolist() if PurePosixPath(item.filename).name == name]
            source = sources / "sqlite" / name
            if len(entries) != 1 or not source.is_file() or source.is_symlink():
                return False
            checksum = hashlib.sha256()
            with compressed.open(entries[0]) as contents:
                for block in iter(lambda: contents.read(1024 * 1024), b""):
                    checksum.update(block)
            if checksum.hexdigest() != digest(source):
                return False
    return True


def _package_archive_is_redundant(archive: Path, extracted: Path, expected: str) -> bool:
    if archive.is_symlink() or not archive.is_file() or digest(archive) != expected:
        return False
    with tarfile.open(archive, "r:gz") as source:
        members = source.getmembers()
        names = [PurePosixPath(row.name) for row in members]
        strip_package = bool(names) and all(path.parts and path.parts[0] == "package" for path in names)
        found = False
        for row, name in zip(members, names):
            parts = name.parts[1:] if strip_package else name.parts
            if row.isdir():
                continue
            if (not row.isfile() or not parts or name.is_absolute() or ".." in parts
                    or "\\" in row.name):
                return False
            path = extracted.joinpath(*parts)
            if path.is_symlink() or not path.is_file() or path.stat().st_size != row.size:
                return False
            checksum = hashlib.sha256()
            contents = source.extractfile(row)
            if contents is None:
                return False
            with contents:
                for block in iter(lambda: contents.read(1024 * 1024), b""):
                    checksum.update(block)
            if checksum.hexdigest() != digest(path):
                return False
            found = True
        return found


def package_native_sources(native: Path, output: Path, arch: str, *, repository: Path, pins: dict,
                           package_archives: tuple[tuple[str, str, str], ...] = (),
                           extra_sources: tuple[tuple[str, Path], ...] = ()) -> dict:
    sources = native / "sources"
    files, excluded = source_entries(sources)
    if _sqlite_archive_is_redundant(sources, pins):
        files.remove(sources / "sqlite.zip")
        excluded.append({"path": "sqlite.zip", "reason": "verified-extracted-compilation-inputs", "sha256": pins["sqlite_sha256"]})
    for archive_name, extracted_name, expected in package_archives:
        archive = sources / archive_name
        if _package_archive_is_redundant(archive, sources / extracted_name, expected):
            files.remove(archive)
            excluded.append({"path": archive_name, "reason": "verified-complete-extracted-source", "sha256": expected})
    # Archive the actual downstream build recipes and C/C++ bridges too. Git
    # supplies the bounded file list; working-tree bytes include applied edits.
    prefixes = ("scripts/tizen", "packages/plezy_torrent/src", "native/games/romm",
                "native/games/moonlight", "native/games/steam", "native/video",
                "shared/process", "shared/tv_mpv", "scripts/tv_mpv", "scripts/games",
                "scripts/packaging/native_payload.py", "scripts/packaging/native_flutter_assets.py",
                "scripts/apple/optimize_ios_bundle.py", "cmake", "LICENSE", "games-native.lock.json")
    tracked = subprocess.check_output(["git", "-C", str(repository), "ls-files", "-z", "--", *prefixes])
    recipes = [repository / name.decode() for name in tracked.split(b"\0") if name]
    all_files = [(path, "sources/" + path.relative_to(sources).as_posix()) for path in files]
    for label, source in extra_sources:
        if not label or PurePosixPath(label).name != label or label in (".", ".."):
            raise ValueError("Invalid additional source identity")
        additional, omitted = source_entries(source)
        all_files.extend((path, "sources/" + label + "/" + path.relative_to(source).as_posix()) for path in additional)
        excluded.extend({**row, "path": label + "/" + row["path"]} for row in omitted)
    for path in recipes:
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Missing or linked build recipe: {path}")
        all_files.append((path, "build-recipe/" + path.relative_to(repository).as_posix()))
    for name in ("native-build.json", "native-toolchain.cmake"):
        path = native / name
        if path.is_file() and not path.is_symlink():
            all_files.append((path, "build-recipe/" + name))
    report = {"schemaVersion": 1, "architecture": arch, "pins": pins,
              "sourceCommit": subprocess.check_output(["git", "-C", str(repository), "rev-parse", "HEAD"], text=True).strip(),
              "files": {}, "excluded": sorted(excluded, key=lambda item: item["path"])}
    destination = output / f"pleazyng-tizen-{arch}-native-sources.tar.gz"
    if destination.is_symlink():
        raise ValueError("Corresponding-source archive output cannot be a symbolic link")
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(prefix=".tizen-sources-", dir=output, delete=False) as temporary:
        staged = Path(temporary.name)
    try:
        with staged.open("wb") as sink, gzip.GzipFile(filename="", fileobj=sink, mode="wb", mtime=0, compresslevel=9) as compressed:
            with tarfile.open(fileobj=compressed, mode="w|", format=tarfile.PAX_FORMAT, dereference=False) as archive:
                for path, relative in sorted(all_files, key=lambda pair: pair[1]):
                    info = archive.gettarinfo(str(path), arcname=relative)
                    info.uid = info.gid = info.mtime = 0
                    info.uname = info.gname = ""
                    info.pax_headers = {}
                    if path.is_symlink():
                        report["files"][relative] = {"link": info.linkname}
                        archive.addfile(info)
                    else:
                        report["files"][relative] = {"sha256": digest(path), "bytes": path.stat().st_size}
                        with path.open("rb") as contents:
                            archive.addfile(info, contents)
                metadata = (json.dumps(report, sort_keys=True, indent=2) + "\n").encode()
                info = tarfile.TarInfo("native-source-manifest.json")
                info.size, info.mode, info.mtime = len(metadata), 0o644, 0
                archive.addfile(info, io.BytesIO(metadata))
        os.replace(staged, destination)
    finally:
        staged.unlink(missing_ok=True)
    result = {"file": destination.name, "sha256": digest(destination), "bytes": destination.stat().st_size,
              "includedFiles": len(all_files), "excluded": report["excluded"]}
    (output / (destination.name + ".sha256")).write_text(result["sha256"] + "  " + destination.name + "\n")
    (output / (destination.name + ".json")).write_text(json.dumps(result, indent=2) + "\n")
    return result


def copy_native_sources(native: Path, output: Path, arch: str, native_report: dict) -> dict:
    """Transfer a source snapshot only when it matches the native build receipt."""
    result = native_report.get("correspondingSource")
    name = f"pleazyng-tizen-{arch}-native-sources.tar.gz"
    if not isinstance(result, dict) or result.get("file") != name:
        raise ValueError("Rebuild the Tizen native bundle to retain its exact corresponding-source archive")
    source = native / name
    if (source.is_symlink() or not source.is_file() or source.stat().st_size != result.get("bytes")
            or digest(source) != result.get("sha256")):
        raise ValueError("Tizen corresponding-source archive differs from its native build receipt")
    output.mkdir(parents=True, exist_ok=True)
    destination = output / name
    if destination.is_symlink():
        raise ValueError("Tizen corresponding-source output cannot be a symbolic link")
    if source.resolve() != destination.resolve():
        shutil.copyfile(source, destination)
    (output / (name + ".sha256")).write_text(result["sha256"] + "  " + name + "\n")
    (output / (name + ".json")).write_text(json.dumps(result, indent=2) + "\n")
    return result
