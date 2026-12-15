#!/usr/bin/env python3
"""Small, fail-closed helpers for reducing native release payloads.

Only nonloaded ELF data is stripped. Allocated sections are hashed before and
after, and debug data is retained outside the application with both identities.
This module never rewrites pinned third-party receipts or chooses runtime
dependencies; the platform packager supplies that explicit policy.
"""
from __future__ import annotations

import hashlib
import os
from pathlib import Path, PurePosixPath
import shlex
import shutil
import stat
import struct
import subprocess
import tempfile


def digest(path: Path) -> str:
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            checksum.update(block)
    return checksum.hexdigest()


def development_artifact(relative: PurePosixPath | str) -> bool:
    """Recognize build inputs in runtime directories, preserving source notices."""
    path = PurePosixPath(relative)
    parts = path.parts
    if not parts or path.is_absolute() or ".." in parts:
        raise ValueError(f"Invalid runtime path: {relative}")
    if any(part in {"notices", "romm-notices", "licenses", "build-recipe"} for part in parts):
        return False
    if parts[0] == "include":
        return True
    if parts[:2] in (("lib", "cmake"), ("lib", "pkgconfig"), ("share", "pkgconfig")):
        return True
    return parts[0] == "lib" and path.suffix.lower() in {".a", ".o", ".obj", ".lib", ".pdb"}


def prune_development_files(root: Path) -> list[dict]:
    if root.is_symlink() or not root.is_dir():
        raise ValueError(f"Runtime root must be a regular directory: {root}")
    files = []
    parents = set()
    for path in sorted(root.rglob("*")):
        if not development_artifact(path.relative_to(root).as_posix()):
            continue
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            raise ValueError(f"Build input in runtime is a symbolic link: {path}")
        if stat.S_ISREG(mode):
            files.append({"path": path.relative_to(root).as_posix(),
                          "bytes": path.stat().st_size, "sha256": digest(path)})
            parents.add(path.parent)
        elif not stat.S_ISDIR(mode):
            raise ValueError(f"Build input in runtime is a special file: {path}")
    # Finish validation before changing this staging tree.
    for item in files:
        (root / item["path"]).unlink()
    for directory in sorted(parents, key=lambda path: len(path.parts), reverse=True):
        while directory not in (root, root / "lib", root / "share"):
            try:
                directory.rmdir()
            except OSError:
                break
            directory = directory.parent
    return files


def elf_sections(path: Path) -> tuple[dict, list[dict]]:
    """Read section metadata with bounded tables; never load a complete ELF."""
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"ELF input must be a regular file: {path}")
    size = path.stat().st_size
    with path.open("rb") as stream:
        header = stream.read(64)
        if len(header) < 52 or header[:4] != b"\x7fELF" or header[4] not in (1, 2) or header[5] not in (1, 2):
            raise ValueError(f"Invalid ELF header: {path}")
        order = "<" if header[5] == 1 else ">"
        wide = header[4] == 2
        fmt = order + ("IIQQQQIIQQ" if wide else "IIIIIIIIII")
        if wide:
            if len(header) != 64:
                raise ValueError(f"Truncated ELF64 header: {path}")
            offset = struct.unpack_from(order + "Q", header, 40)[0]
            stride, count, strings_index = struct.unpack_from(order + "HHH", header, 58)
        else:
            offset = struct.unpack_from(order + "I", header, 32)[0]
            stride, count, strings_index = struct.unpack_from(order + "HHH", header, 46)
        if not 0 < count < 65535 or stride < struct.calcsize(fmt) or strings_index >= count or offset + stride * count > size:
            raise ValueError(f"Invalid or unsupported ELF section table: {path}")
        rows = []
        for index in range(count):
            stream.seek(offset + stride * index)
            values = struct.unpack(fmt, stream.read(struct.calcsize(fmt)))
            name, kind, flags, address, start, length, link, info, align, entry = values
            if kind != 8 and start + length > size:  # SHT_NOBITS has no file bytes.
                raise ValueError(f"ELF section extends beyond file: {path}")
            rows.append({"nameOffset": name, "type": kind, "flags": flags,
                         "address": address, "offset": start, "bytes": length,
                         "alignment": align, "entryBytes": entry})
        names = rows[strings_index]
        if names["type"] != 3 or names["bytes"] > 8 * 1024 * 1024:
            raise ValueError(f"Invalid or excessive ELF section strings: {path}")
        stream.seek(names["offset"])
        table = stream.read(names["bytes"])
        for row in rows:
            start = row.pop("nameOffset")
            end = table.find(b"\0", start)
            if start >= len(table) or end < start:
                raise ValueError(f"Invalid ELF section name: {path}")
            row["name"] = table[start:end].decode("utf-8", "strict")
            if row["flags"] & 2:  # SHF_ALLOC, including all dynamic symbols/relocations.
                checksum = hashlib.sha256()
                if row["type"] != 8:
                    stream.seek(row["offset"])
                    remaining = row["bytes"]
                    while remaining:
                        block = stream.read(min(1024 * 1024, remaining))
                        if not block:
                            raise ValueError(f"Truncated ELF section: {path}")
                        checksum.update(block)
                        remaining -= len(block)
                row["sha256"] = checksum.hexdigest()
        identity = {"class": header[4], "byteOrder": header[5],
                    "type": struct.unpack_from(order + "H", header, 16)[0],
                    "machine": struct.unpack_from(order + "H", header, 18)[0],
                    "entry": struct.unpack_from(order + ("Q" if wide else "I"), header, 24)[0]}
    return identity, rows


def allocated_sections(path: Path) -> dict:
    identity, rows = elf_sections(path)
    return {"identity": identity, "sections": sorted(
        [{key: value for key, value in row.items() if key != "offset"}
         for row in rows if row["flags"] & 2], key=lambda row: (row["name"], row["address"]))}


def tool_command(value: str | None, fallback: str) -> list[str]:
    value = value or fallback
    command = [value] if Path(value).is_file() else shlex.split(value)
    if not command or not shutil.which(command[0]):
        raise ValueError(f"Required native packaging tool is unavailable: {value}")
    return command


def strip_elf(path: Path, debug_path: Path, *, strip: list[str], objcopy: list[str], machine: int | None = None) -> dict:
    identity, sections = elf_sections(path)
    if identity["type"] not in (2, 3) or machine is not None and identity["machine"] != machine:
        raise ValueError(f"Unexpected runtime ELF target: {path}")
    before = digest(path)
    before_bytes = path.stat().st_size
    record = {"inputSha256": before, "inputBytes": before_bytes}
    if not any(row["type"] == 2 or row["name"].startswith((".debug", ".zdebug")) for row in sections):
        return {**record, "sha256": before, "bytes": before_bytes, "changed": False}
    if debug_path.is_symlink():
        raise ValueError(f"Debug output is a symbolic link: {debug_path}")
    debug_path.parent.mkdir(parents=True, exist_ok=True)
    baseline = allocated_sections(path)
    with tempfile.TemporaryDirectory(prefix=".strip-", dir=path.parent) as temporary:
        candidate = Path(temporary) / path.name
        shutil.copy2(path, candidate)
        with tempfile.TemporaryDirectory(prefix=".symbols-", dir=debug_path.parent) as symbols:
            debug = Path(symbols) / debug_path.name
            subprocess.run([*objcopy, "--only-keep-debug", str(path), str(debug)], check=True)
            subprocess.run([*strip, "--strip-unneeded", str(candidate)], check=True)
            subprocess.run([*objcopy, "--add-gnu-debuglink=" + str(debug), str(candidate)], check=True)
            if allocated_sections(candidate) != baseline:
                raise ValueError(f"Native stripping changed allocated ELF sections: {path}")
            if candidate.stat().st_size >= before_bytes:
                return {**record, "sha256": before, "bytes": before_bytes, "changed": False}
            if debug_path.exists() and (not debug_path.is_file() or digest(debug_path) != digest(debug)):
                raise ValueError(f"Refusing to replace unrelated debug symbols: {debug_path}")
            debug.replace(debug_path)
            record.update({"sha256": digest(candidate), "bytes": candidate.stat().st_size,
                           "debugSha256": digest(debug_path), "debugBytes": debug_path.stat().st_size,
                           "changed": True, "allocatedSectionsUnchanged": True})
            candidate.chmod(stat.S_IMODE(path.stat().st_mode))
            os.replace(candidate, path)
    return record
