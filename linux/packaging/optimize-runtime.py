#!/usr/bin/env python3
"""Remove build inputs and share identical ELF bytes without changing loaders."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import stat
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "scripts"), str(ROOT / "scripts/packaging")]
from fetch_dv_tools import verify as verify_dv  # noqa: E402
from native_payload import digest, prune_development_files  # noqa: E402


def size(root: Path) -> dict[str, int]:
    logical, unique, inodes = 0, 0, set()
    for path in root.rglob("*"):
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode):
            continue
        logical += info.st_size
        key = (info.st_dev, info.st_ino)
        if key not in inodes:
            unique += info.st_size
            inodes.add(key)
    return {"logicalBytes": logical, "uniqueFileBytes": unique}


def share_identical_libraries(bundle: Path) -> list[dict]:
    """Hardlink exact matches: both runtime paths and every RPATH stay intact.

    A symlink from the private tool directory into app/lib would change
    $ORIGIN for dependent libraries. Hardlinks avoid that semantic change and
    survive tar/cp -a/SquashFS staging. A format that dereferences hardlinks may
    lose this storage saving, but still receives the identical runtime bytes.
    """
    seen = {}
    records = []
    roots = (bundle / "lib", bundle / "tools/dv/lib")
    for root in roots:
        for path in sorted(root.rglob("*")):
            if path.is_symlink() or not path.is_file() or ".so" not in path.name:
                continue
            with path.open("rb") as stream:
                if stream.read(4) != b"\x7fELF":
                    continue
            info = path.stat()
            checksum = digest(path)
            key = (info.st_size, stat.S_IMODE(info.st_mode), checksum)
            first = seen.setdefault(key, path)
            original = first.stat()
            if path == first or (original.st_dev, original.st_ino) == (info.st_dev, info.st_ino):
                continue
            # A temporary sibling permits an atomic swap and never destroys a
            # valid runtime if a filesystem cannot create the link.
            with tempfile.TemporaryDirectory(prefix=".shared-library-", dir=path.parent) as temporary:
                candidate = Path(temporary) / path.name
                os.link(first, candidate, follow_symlinks=False)
                if digest(candidate) != checksum or digest(path) != checksum:
                    raise ValueError("Library changed while preparing deduplication")
                os.replace(candidate, path)
            records.append({"path": path.relative_to(bundle).as_posix(),
                            "sharedWith": first.relative_to(bundle).as_posix(),
                            "sha256": checksum, "sharedBytes": info.st_size})
    return records


def optimize(bundle: Path) -> dict:
    if bundle.is_symlink() or not bundle.is_dir() or not (bundle / "lib").is_dir():
        raise ValueError("Expected a staged Linux bundle with a lib directory")
    bundle = bundle.resolve()
    dv = bundle / "tools/dv"
    provenance = dv / "provenance.json"
    upstream = None
    report = None
    if dv.exists():
        if dv.is_symlink() or not provenance.is_file() or provenance.is_symlink():
            raise ValueError("Offline DV runtime is missing a regular provenance manifest")
        report = json.loads(provenance.read_text())
        verify_dv(dv, report["architecture"])
        upstream = provenance.read_bytes()
    before = size(bundle)
    removed = prune_development_files(bundle)
    removed_dv = prune_development_files(dv) if dv.exists() else []
    for row in removed_dv:
        removed.append({**row, "path": "tools/dv/" + row["path"]})
    shared = share_identical_libraries(bundle)
    shared_notices = []
    if report is not None:
        notices_by_digest = {}
        for relative, checksum in sorted(report["files"].items()):
            notice = Path(relative)
            if notice.parent != Path("notices/system") or not notice.name.endswith("-copyright"):
                continue
            retained = notices_by_digest.setdefault(checksum, relative)
            if retained == relative:
                continue
            (dv / notice).unlink()
            shared_notices.append({"path": relative, "sharedWith": retained, "sha256": checksum})
    if report is not None and (removed_dv or shared_notices):
        original = dv / "provenance.original.json"
        if original.is_symlink():
            raise ValueError("Original DV provenance output cannot be a symbolic link")
        if not original.exists():
            original.write_bytes(upstream)
        report["packageOptimization"] = {
            "recipeSha256": digest(Path(__file__)), "originalProvenanceSha256": digest(original),
            "removedBuildInputs": removed_dv,
            "sharedSystemNotices": shared_notices,
            "runtimeCodeChanged": False,
        }
        report["files"] = {
            path.relative_to(dv).as_posix(): digest(path)
            for path in sorted(dv.rglob("*"))
            if path.is_file() and path not in (provenance, dv / ".plezyng-download.json")
        }
        provenance.write_text(json.dumps(report, indent=2) + "\n")
    if report is not None:
        verify_dv(dv, report["architecture"])
    return {"schemaVersion": 1, "target": "linux", "before": before, "after": size(bundle),
            "removedBuildInputs": removed, "sharedLibraries": shared,
            "sharedSystemNotices": shared_notices,
            "loaderPathsChanged": False, "runtimeCodeChanged": False,
            "physicalDeviceQualified": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    report = optimize(args.bundle)
    text = json.dumps(report, indent=2) + "\n"
    if args.report:
        if args.report.is_symlink():
            raise ValueError("Optimization report cannot be a symbolic link")
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(text)
    print(text, end="")


if __name__ == "__main__":
    main()
