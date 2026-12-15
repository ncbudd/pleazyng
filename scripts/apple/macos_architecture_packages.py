#!/usr/bin/env python3
"""Carry universal and architecture-specific Mac apps through identical delivery stages."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from thin_macos_app import thin_app
from finalize_macos_runtime_receipts import finalize as finalize_runtime_receipts

HERE = Path(__file__).resolve().parent
ARCHITECTURES = ('arm64', 'x86_64')


def applications(root: Path, *, require_architectures=False):
    universal = root / 'Pleazyng.app'
    if universal.is_symlink() or not universal.is_dir():
        raise ValueError('Missing real universal macOS application')
    result = [('universal', universal)]
    variants = root / 'architectures'
    if require_architectures and not variants.is_dir():
        raise ValueError('Modern Mac delivery requires universal, ARM64 and Intel apps together')
    if variants.exists() or variants.is_symlink():
        if variants.is_symlink() or not variants.is_dir():
            raise ValueError('Invalid macOS architecture staging directory')
        if set(path.name for path in variants.iterdir()) != set(ARCHITECTURES):
            raise ValueError('Architecture staging must contain both ARM64 and Intel apps')
        for arch in ARCHITECTURES:
            app = variants / arch / 'Pleazyng.app'
            if app.is_symlink() or not app.is_dir() or (variants / arch).is_symlink():
                raise ValueError(f'Missing real {arch} app')
            result.append((arch, app))
    return result


def prepare(root: Path, reports: Path):
    source = root / 'Pleazyng.app'
    destination = root / 'architectures'
    if destination.exists() or destination.is_symlink():
        raise ValueError('Architecture outputs already exist; use a fresh compilation staging directory')
    reports.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root, prefix='.architectures-') as temporary:
        staged = Path(temporary) / 'architectures'
        staged.mkdir()
        for arch in ARCHITECTURES:
            app = staged / arch / 'Pleazyng.app'
            report = thin_app(source, app, arch)
            # Unsigned GitHub apps need accurate selected-architecture runtime
            # receipts too. Signed distribution rebinds the final signed bytes
            # again immediately before sealing the app.
            finalize_runtime_receipts(app, stage='architecture selection before signing')
            report['destination_app'] = str(destination / arch / 'Pleazyng.app')
            (reports / f'thin-{arch}.json').write_text(json.dumps(report, indent=2) + '\n')
        staged.rename(destination)


def archive(root: Path, destination: Path, *, run=subprocess.run, require_architectures=False):
    apps = applications(root, require_architectures=require_architectures)
    destination = destination.absolute()
    if destination.is_symlink():
        raise ValueError('Notarization archive output must not be a symlink')
    with tempfile.TemporaryDirectory(dir=root.parent, prefix='.notarization-input-') as temporary:
        staged = Path(temporary) / 'payload'
        staged.mkdir()
        for arch, app in apps:
            target = staged / app.relative_to(root)
            target.parent.mkdir(parents=True, exist_ok=True)
            run(['ditto', str(app), str(target)], check=True)
        # No --keepParent: the checkpoint restores Pleazyng.app and architectures/.
        run(['ditto', '-c', '-k', str(staged), str(destination)], check=True)


def verify_native_profiles(source: Path, app: Path, arch: str, reports: Path):
    """Recheck sealed native code on both normal and cold-recovery packaging."""
    architectures = ARCHITECTURES if arch == 'universal' else (arch,)
    results = {}
    if (source / 'scripts/apple/sherpa-macos.lock.json').is_file():
        from build_sherpa_macos import verify_bundle
        results['sherpa'] = verify_bundle(source, app, architectures)
    if (source / 'scripts/apple/whisper-macos-exports.lock.json').is_file():
        from whisper_macos_exports import read_policy, verify_bundle
        results['whisper'] = verify_bundle(source, app, read_policy(source), architectures=architectures)
    # Frozen legacy compilations predate these profiles. Their signed source
    # identity is checked by the recovery workflow; they are never relabeled as
    # having a new native source build.
    results['source_profiles_present'] = bool(results)
    reports.mkdir(parents=True, exist_ok=True)
    (reports / f'native-delivery-{arch}.json').write_text(json.dumps(results, indent=2) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('operation', choices=('prepare', 'sign', 'verify', 'archive', 'staple', 'package'))
    parser.add_argument('--root', type=Path, default=Path('build/macos/Build/Products/Release'))
    parser.add_argument('--reports', type=Path, default=Path('build/symbols/macos'))
    parser.add_argument('--output', type=Path, default=Path('notarization.zip'))
    args = parser.parse_args()
    if args.operation == 'prepare':
        prepare(args.root, args.reports)
        return
    if args.operation == 'archive':
        archive(args.root, args.output, require_architectures=True)
        return
    apps = applications(args.root, require_architectures=True)
    for arch, app in apps:
        if args.operation == 'sign':
            subprocess.run(['bash', str(HERE / 'sign_release_app.sh'), str(app)], check=True)
        elif args.operation == 'verify':
            subprocess.run(['codesign', '--verify', '--deep', '--strict', '--all-architectures', str(app)], check=True)
            verify_native_profiles(Path.cwd(), app, arch, args.reports)
        elif args.operation == 'staple':
            subprocess.run(['xcrun', 'stapler', 'staple', str(app)], check=True)
            subprocess.run(['xcrun', 'stapler', 'validate', str(app)], check=True)
            subprocess.run(['spctl', '--assess', '--type', 'execute', '--verbose=4', str(app.resolve())], check=True)
        elif args.operation == 'package':
            verify_native_profiles(Path.cwd(), app, arch, args.reports)
            sys.path.insert(0, str(HERE.parent / 'packaging'))
            from report_package_size import measure
            report = measure(app, profile='macos-' + arch)
            args.reports.mkdir(parents=True, exist_ok=True)
            (args.reports / f'package-size-macos-{arch}.json').write_text(json.dumps(report, indent=2) + '\n')
            if report['violations']:
                raise ValueError('Mac runtime payload violates packaging policy: ' + '; '.join(report['violations']))
            name = 'pleazyng-macos.dmg' if arch == 'universal' else f'pleazyng-macos-{arch}.dmg'
            subprocess.run(['bash', str(HERE / 'create_release_dmg.sh'), str(app), name], check=True)
            prefix = 'macos' if arch == 'universal' else f'macos-{arch}'
            Path(prefix + '-ed-signature.txt').write_text('\n')
            Path(prefix + '-dmg-size.txt').write_text(str(Path(name).stat().st_size) + '\n')
    if args.operation == 'package':
        from release_sizes import measure_release
        disk_images = [Path('pleazyng-macos.dmg' if arch == 'universal' else f'pleazyng-macos-{arch}.dmg')
                       for arch, _ in apps]
        measured, errors = measure_release(disk_images)
        (args.reports / 'macos-disk-image-sizes.json').write_text(json.dumps(
            {'schema_version': 2, 'package_sizes': measured, 'violations': errors}, indent=2) + '\n')
        if errors:
            raise ValueError('Mac disk image size policy failed: ' + '; '.join(errors))
        # Receipts are external and preserve each architecture's identity. They
        # also prevent a recovery from accidentally selecting a stale thin DMG.
        receipt = {'schema_version': 1, 'architectures': [arch for arch, _ in apps]}
        Path('macos-distribution.json').write_text(json.dumps(receipt, indent=2) + '\n')


if __name__ == '__main__':
    main()
