#!/usr/bin/env python3
"""Transport completed macOS ORT outputs without rebuilding or copying sources.

The persistent cache contains one combined-key directory, with exactly the two
architecture-key directories used by build_onnxruntime_macos.py. Restores run
before CocoaPods in the fresh per-job build directory. An existing complete
local cache is verified and reused; a partial destination is never overwritten.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import stat
import tempfile

if __package__:
    from . import build_onnxruntime_macos as build
else:
    import build_onnxruntime_macos as build


MAX_RECEIPT_BYTES = 4 * 1024**2
OUTPUT_NAMES = {"artifact", "build-receipt.json"}


def selected_identities(root: Path) -> dict:
    """Use the builder's exact identity recipe, including its consumer guard."""
    speech = json.loads((root / "scripts/apple/sherpa-ios.lock.json").read_text())
    profile = build.load_profile(root, speech)
    toolchain = build.toolchain_identity()
    return {arch: build.runtime_identity(root, profile, toolchain, arch)
            for arch in build.ARCHITECTURES}


def require_path(path: Path, *, directory: bool, missing: bool = False) -> bool:
    try:
        info = path.lstat()
    except FileNotFoundError:
        if missing:
            return False
        raise ValueError(f"Missing macOS runtime cache path: {path}") from None
    if stat.S_ISLNK(info.st_mode):
        raise ValueError(f"Symlinks are not allowed in the macOS runtime cache: {path}")
    expected = stat.S_ISDIR if directory else stat.S_ISREG
    if not expected(info.st_mode) or (not directory and info.st_nlink != 1):
        raise ValueError(f"Expected an unlinked {'directory' if directory else 'regular file'}: {path}")
    return True


def inspect_artifact(path: Path) -> set[str]:
    """Check types before hashing/copying, so FIFOs/devices cannot be opened."""
    require_path(path, directory=True)
    directories = set()

    def visit(folder: Path) -> None:
        for child in folder.iterdir():
            info = child.lstat()
            if stat.S_ISDIR(info.st_mode):
                directories.add(child.relative_to(path).as_posix())
                visit(child)
            else:
                require_path(child, directory=False)

    visit(path)
    return directories


def pair_complete(cache: Path, identities: dict) -> bool:
    if not require_path(cache, directory=True, missing=True):
        return False
    complete = True
    for identity in identities.values():
        output = cache / build.cache_key(identity)
        if not require_path(output, directory=True, missing=True):
            complete = False
            continue
        entries = {entry.name for entry in output.iterdir()}
        if entries - OUTPUT_NAMES:
            raise ValueError(f"Unexpected entries in a completed runtime output: {output}")
        artifact = require_path(output / "artifact", directory=True, missing=True)
        receipt = require_path(output / "build-receipt.json", directory=False, missing=True)
        complete = complete and artifact and receipt
    return complete


def verify_pair(cache: Path, identities: dict, *, strict: bool) -> None:
    if not pair_complete(cache, identities):
        raise ValueError("The macOS runtime cache must contain both completed architecture outputs")
    if strict and {p.name for p in cache.iterdir()} != {build.cache_key(i) for i in identities.values()}:
        raise ValueError("The persistent macOS runtime cache contains unexpected entries")
    for identity in identities.values():
        output = cache / build.cache_key(identity)
        artifact = output / "artifact"
        receipt_file = output / "build-receipt.json"
        if receipt_file.stat().st_size > MAX_RECEIPT_BYTES:
            raise ValueError("The macOS runtime cache receipt exceeds its size bound")
        if {p.name for p in artifact.iterdir()} != {"onnxruntime.framework", "Notices"}:
            raise ValueError("Only the runtime framework and license notices belong in a cached artifact")
        directories = inspect_artifact(artifact)
        _, receipt = build.verify_cache(cache, identity)
        expected_directories = {parent.as_posix() for name in receipt["files"]
                                for parent in Path(name).parents if parent != Path(".")}
        if directories != expected_directories:
            raise ValueError("The macOS runtime artifact contains unrecorded directories")
        required = {"Notices/onnxruntime-LICENSE", "Notices/onnxruntime-ThirdPartyNotices.txt"}
        if not required.issubset(receipt["files"]):
            raise ValueError("The macOS runtime cache is missing its license notices")


@contextmanager
def cache_lock(path: Path):
    descriptor = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        info = os.fstat(descriptor)
        if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
            raise ValueError(f"Expected a regular cache lock: {path}")
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError("The macOS runtime cache is in use; transfer must run outside native builds") from None
        yield
    finally:
        os.close(descriptor)


def local_cache(root: Path) -> Path:
    # The Apple workflow deliberately points root/build at its APFS scratch.
    # Resolve that one boundary, then reject linked paths within the cache.
    build_root = (root / "build").resolve(strict=False)
    require_path(build_root, directory=True, missing=True)
    cache = build_root / "macos-onnxruntime-native"
    require_path(cache, directory=True, missing=True)
    return cache


def persistent_cache(path: Path) -> Path:
    path = Path(os.path.abspath(path))
    # Explicit workspace ancestors may themselves be host mount aliases. The
    # .cache directory and the cache namespace must be real directories.
    require_path(path.parent, directory=True, missing=True)
    require_path(path, directory=True, missing=True)
    return path.parent.resolve(strict=False) / path.name


def publish_pair(source: Path, destination: Path, identities: dict) -> None:
    """Publish one complete directory, never a partially installed pair."""
    with tempfile.TemporaryDirectory(prefix=".macos-ort-transfer-", dir=destination.parent) as temporary:
        staged = Path(temporary) / "complete"
        staged.mkdir()
        for identity in identities.values():
            key = build.cache_key(identity)
            # Preserve a racing symlink as a symlink so final verification
            # rejects it, instead of dereferencing it during the copy.
            shutil.copytree(source / key, staged / key, symlinks=True)
        verify_pair(staged, identities, strict=True)
        # A concurrent nonempty destination fails here without changing it.
        os.rename(staged, destination)


def transfer(root: Path, cache_root: Path, key: str, *, restore: bool) -> bool:
    root = root.resolve(strict=True)
    identities = selected_identities(root)
    if not re.fullmatch(r"[0-9a-f]{24}", key) or key != build.cache_key(identities):
        raise ValueError("The requested macOS runtime cache key does not match the current combined identity key")
    native = local_cache(root)
    persistent = persistent_cache(cache_root)
    grouped = persistent / key

    if restore:
        if (not require_path(persistent, directory=True, missing=True)
                or not require_path(grouped, directory=True, missing=True)):
            return False
        with cache_lock(persistent / ".transfer.lock"):
            verify_pair(grouped, identities, strict=True)
            if native.exists():
                # Replacing an existing directory one architecture at a time
                # would expose an incomplete pair. Keep it unchanged instead.
                if not pair_complete(native, identities):
                    raise ValueError("Refusing to replace a partial local runtime cache; restore before the native build")
                with cache_lock(native / ".lock"):
                    verify_pair(native, identities, strict=False)
                return True
            native.parent.mkdir(parents=True, exist_ok=True)
            publish_pair(grouped, native, identities)
        return True

    if not native.exists():
        return False
    with cache_lock(native / ".lock"):
        # An interrupted/failed native build is an explicit cache-save miss.
        if not pair_complete(native, identities):
            return False
        verify_pair(native, identities, strict=False)
        persistent.mkdir(parents=True, exist_ok=True)
        with cache_lock(persistent / ".transfer.lock"):
            if require_path(grouped, directory=True, missing=True):
                verify_pair(grouped, identities, strict=True)
            else:
                publish_pair(native, grouped, identities)
    return True


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--cache-root", type=Path, help="Persistent cache namespace; defaults to ROOT/.cache/pleazyng-macos-onnxruntime")
    parser.add_argument("--key", required=True, help="Exact combined key from build_onnxruntime_macos.py --cache-key")
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--restore", action="store_true")
    action.add_argument("--export", action="store_true", dest="export_cache")
    args = parser.parse_args(argv)
    cache_root = args.cache_root or args.root / ".cache/pleazyng-macos-onnxruntime"
    try:
        verified = transfer(args.root, cache_root, args.key, restore=args.restore)
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.exit(1, f"macOS runtime cache transfer failed: {error}\n")
    print(f"{'restored' if args.restore else 'verified'}={str(verified).lower()}")


if __name__ == "__main__":
    main()
