#!/usr/bin/env python3
"""Bind runtime receipts after architecture selection or nested-code signing."""

import hashlib
import importlib.util
import plistlib
import json
from pathlib import Path
import stat
import sys


def write_receipt(path: Path, receipt: dict) -> None:
    # Source framework resources can be read-only. Only the staged copy is
    # changed, and its original permissions survive both unsigned and signed
    # packaging paths.
    mode = stat.S_IMODE(path.stat().st_mode)
    path.chmod(mode | stat.S_IWUSR)
    try:
        path.write_text(json.dumps(receipt, indent=2) + '\n')
    finally:
        path.chmod(mode)


def rebind_dv(app: Path, *, abi=None) -> dict | None:
    """Keep the selected slice's runtime identity bound to its universal lineage."""
    resources = app / 'Contents/Resources'
    frameworks = app / 'Contents/Frameworks'
    path = resources / 'PlezyNGDVRuntime.provenance.json'
    if abi is None:
        module_path = Path(__file__).resolve().parents[2] / 'tools/dv-engine/apple_runtime_abi.py'
        spec = importlib.util.spec_from_file_location('macos_delivery_dv_abi', module_path)
        abi = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(abi)
    runtime = frameworks / (abi.RUNTIME + '.framework') / abi.RUNTIME
    if not path.exists() and not runtime.exists():
        return None  # A legacy compilation checkpoint can predate this runtime.
    provenance = json.loads(path.read_text())
    if provenance.get('schema_version') != 2 or provenance.get('configuration') not in ('Debug', 'Release'):
        raise ValueError('Apple DV runtime has no linked-code provenance')
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    executable = info.get('CFBundleExecutable')
    if not isinstance(executable, str) or Path(executable).name != executable:
        raise ValueError('Invalid Apple host executable')
    consumers = [app / 'Contents/MacOS' / executable,
                 *[framework / framework.stem for framework in frameworks.glob('*.framework')]]
    current = abi.verify_runtime(runtime, consumers, release=provenance['configuration'] == 'Release')
    before = abi.signing_stable_identity(provenance.get('linkage', {'slices': []}))
    after = abi.signing_stable_identity(current)
    expected = {row['architecture']: row for row in before}
    if (not after or len(expected) != len(before)
            or len({row['architecture'] for row in after}) != len(after)
            or any(expected.get(row['architecture']) != row for row in after)):
        raise ValueError('Thinned Apple DV runtime differs from its original linked-code identity')
    if before != after:
        provenance.setdefault('universal_linkage_before_thinning', provenance['linkage'])
        provenance['linkage'] = current
        provenance['packaging_stage'] = 'verified architecture subset; original linked-code identity preserved'
        write_receipt(path, provenance)
    return current


def finalize(app: Path, *, stage: str = 'final nested-code signing') -> dict:
    rebind_dv(app)
    path = app / "Contents/Resources/playback-notices/luajit-runtime.json"
    library = app / "Contents/Frameworks/libplezy_luajit.dylib"
    receipt = json.loads(path.read_text())
    receipt.setdefault("buildEmbeddedLibrarySha256", receipt["embeddedLibrarySha256"])
    receipt["embeddedLibrarySha256"] = hashlib.sha256(library.read_bytes()).hexdigest()
    receipt["signatureStage"] = stage
    write_receipt(path, receipt)
    return receipt


if __name__ == "__main__":
    finalize(Path(sys.argv[1]))
