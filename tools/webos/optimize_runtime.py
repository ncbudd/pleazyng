#!/usr/bin/env python3
"""Prepare the app-owned webOS runtime before IPK hashes/signing are recorded."""
from __future__ import annotations

import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/packaging"))
from native_payload import digest, prune_development_files, strip_elf, tool_command  # noqa: E402
from native_flutter_assets import prune_assets  # noqa: E402


# The Flutter engine, TV mpv and MilkRust inputs carry independently pinned
# producer hashes. Never modify them here. These files are app build outputs.
APP_NATIVE = (
    "pleazyng", "lib/libapp.so", "lib/libplezy_torrent.so", "lib/libplezy_retro.so",
    "lib/plezy_retro_worker", "lib/gambatte_libretro.so", "lib/mgba_libretro.so",
    "lib/fceumm_libretro.so", "lib/pleazyng_lg_checkout",
)


# Flutter builds webOS as Linux. VideoHost.webos resolves MPV to tvmpv,
# while _configureDesktopPme requires the desktop mpv backend and runtime.
DESKTOP_GRAPH = "assets/motion_models/anvil-s-540p.onnx"


def _unused_desktop_assets(app: Path) -> tuple[str, ...]:
    if not (app / "lib/libpleazyng_tv_mpv.so").is_file():
        return ()
    # Preserve the graph if any desktop provider is staged in a future TV build.
    markers = ("providers.linux.tsv", "libplezy_motion_engine.so", "libonnxruntime.so")
    for directory in (app, app / "lib"):
        if any(file.name.startswith(markers) for file in directory.iterdir()):
            return ()
    return (DESKTOP_GRAPH,)


def _tree_bytes(root: Path) -> int:
    return sum(path.stat().st_size for path in root.rglob("*") if path.is_file() and not path.is_symlink())


def _refresh_core_receipts(app: Path, records: list[dict]) -> None:
    changed = {Path(row["path"]).name: row for row in records if row["changed"]}
    for path in sorted((app / "lib/romm-notices").rglob("romm-cores.json")):
        if path.is_symlink() or path.stat().st_size > 1024 * 1024:
            raise ValueError("Invalid staged RomM receipt")
        receipt = json.loads(path.read_text())
        updated = False
        for core in receipt.get("cores", []):
            library = core.get("library")
            if library not in changed:
                continue
            record = changed[library]
            # CMake installation may already have changed RPATH since the
            # producer receipt. Keep both the build and pre-strip identities;
            # only the final packaged digest becomes the runtime identity.
            core["buildSha256"] = core.get("buildSha256", core["sha256"])
            core["prePackagingSha256"] = record["inputSha256"]
            core["sha256"] = record["sha256"]
            updated = True
        if updated:
            receipt["hashStage"] = "after-install-and-strip-before-app-signing"
            path.write_text(json.dumps(receipt, indent=2) + "\n")


def optimize(app: Path, symbols: Path | None = None, *, strip: str | None = None, objcopy: str | None = None) -> dict:
    app = app.absolute()
    if app.is_symlink() or not app.is_dir():
        raise ValueError("webOS runtime must be a regular staging directory")
    before = _tree_bytes(app)
    removed = prune_development_files(app)
    flutter_assets = app / "data/flutter_assets"
    asset_report = (prune_assets(flutter_assets, remove_paths=_unused_desktop_assets(app))
                    if flutter_assets.exists() else None)
    records = []
    if symbols is not None:
        symbols = symbols.absolute()
        if symbols.is_symlink() or symbols.resolve().is_relative_to(app.resolve()):
            raise ValueError("Native debug symbols must stay outside the application")
        strip_value = strip or os.environ.get("PLEAZYNG_WEBOS_STRIP")
        objcopy_value = objcopy or os.environ.get("PLEAZYNG_WEBOS_OBJCOPY")
        if not strip_value or not objcopy_value:
            raise ValueError("webOS stripping requires explicitly selected target strip/objcopy tools")
        strip_command = tool_command(strip_value, "strip")
        objcopy_command = tool_command(objcopy_value, "objcopy")
        symbols.mkdir(parents=True, exist_ok=True)
        for relative in APP_NATIVE:
            path = app / relative
            if not path.exists():
                continue  # e.g. the checkout helper requires a WPE-capable SDK.
            # A subsequent local build must not overwrite a prior release's
            # diagnostics or fail just because its executable name is reused.
            debug_relative = digest(path) + "/" + relative + ".debug"
            record = strip_elf(path, symbols / debug_relative,
                               strip=strip_command, objcopy=objcopy_command, machine=40)
            records.append({"path": relative, "debugPath": debug_relative if record["changed"] else None, **record})
        _refresh_core_receipts(app, records)
    report = {"schemaVersion": 1, "target": "webos-arm", "beforeBytes": before,
              "afterBytes": _tree_bytes(app), "removedBuildInputs": removed,
              "nativeFiles": records, "flutterAssets": asset_report,
              "physicalDeviceQualified": False}
    if symbols is not None:
        # Kept with the symbols, never inside the normal IPK. The final app
        # provenance records the complete archive hash after this stage.
        (symbols / "native-symbols.json").write_text(json.dumps(report, indent=2) + "\n")
    return report
