#!/usr/bin/env python3
"""Apply native-only asset pruning and safe symbol separation to Apple packages.

Runs on unsigned iOS and on tvOS/macOS Release products before host sealing.
The existing signed-iOS pass keeps its signing policy. Any changed nested code
is signed again when signing is enabled. Original native symbol-bearing images
and JSON evidence stay outside the application in build/symbols.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import plistlib
import shlex
import subprocess

if __package__:
    from . import optimize_ios_bundle as common
else:
    import optimize_ios_bundle as common


PLATFORMS = {'iphoneos': 'ios', 'appletvos': 'tvos', 'macosx': 'macos'}


def optimize_bundle(app, *, platform, identity, symbol_dir, keychain=None):
    if platform not in PLATFORMS.values():
        raise common.BundleSizeError('Unsupported Apple package platform')
    if app.is_symlink() or not app.is_dir() or app.suffix != '.app':
        raise common.BundleSizeError('Expected the staged Apple app bundle')
    if identity == '-' and platform != 'macos':
        raise common.BundleSizeError('Only macOS development products may use ad-hoc signing')
    if symbol_dir.resolve().is_relative_to(app.resolve()):
        raise common.BundleSizeError('Debug symbols and receipts must stay outside the app bundle')
    macos = platform == 'macos'
    contents = app / 'Contents' if macos else app
    frameworks = contents / 'Frameworks'
    if not frameworks.is_dir() or frameworks.is_symlink():
        raise common.BundleSizeError('Expected the staged Frameworks directory')
    # Validate all link boundaries before editing the first framework.
    candidates = sorted(frameworks.glob('*.framework'))
    for framework in candidates:
        common._check_paths(framework, versioned=macos)
    info = plistlib.loads((contents / 'Info.plist').read_bytes())
    before = common._bundle_bytes(app)
    changes = []
    for framework in candidates:
        change = common.optimize_framework(framework, identity=identity, keychain=keychain,
                                           versioned=macos, symbol_dir=symbol_dir)
        if change is not None:
            changes.append(change)
    after = common._bundle_bytes(app)
    return {'schema_version': 1, 'platform': platform, 'scope': 'staged_frameworks_before_host_signing',
            'app_bundle_id': info.get('CFBundleIdentifier'), 'app_version': info.get('CFBundleShortVersionString'),
            'app_build': info.get('CFBundleVersion'), 'bytes_before': before, 'bytes_after': after,
            'raw_bytes_removed': before - after, 'app_store_download_verified': False,
            'signing_enabled': identity is not None, 'frameworks': changes}


def xcode_phase(environment):
    platform = PLATFORMS.get(environment.get('PLATFORM_NAME'))
    if environment.get('CONFIGURATION') != 'Release' or platform is None:
        return {'schema_version': 1, 'skipped': 'Only native Apple Release products are optimized'}
    signing = environment.get('CODE_SIGNING_ALLOWED') != 'NO'
    if platform == 'ios' and signing:
        return {'schema_version': 1, 'skipped': 'Signed iOS uses its existing verified optimization phase'}
    for key in ('TARGET_BUILD_DIR', 'WRAPPER_NAME', 'SRCROOT'):
        if not environment.get(key):
            raise common.BundleSizeError('Xcode did not supply the current app product/source root')
    name = environment['WRAPPER_NAME']
    if Path(name).name != name:
        raise common.BundleSizeError('Invalid Xcode app bundle name')
    identity = environment.get('EXPANDED_CODE_SIGN_IDENTITY') if signing else None
    if signing and not identity:
        if platform != 'macos':
            raise common.BundleSizeError('Xcode enabled signing without a nested-code identity')
        identity = '-'
    flags = shlex.split(environment.get('OTHER_CODE_SIGN_FLAGS', ''))
    keychain = None
    for index, flag in enumerate(flags):
        if flag == '--keychain':
            if index + 1 >= len(flags):
                raise common.BundleSizeError('Missing Xcode signing keychain')
            keychain = flags[index + 1]
        elif flag.startswith('--keychain='):
            keychain = flag.partition('=')[2]
    app = Path(environment['TARGET_BUILD_DIR']) / name
    symbol_dir = Path(environment.get('PLEAZYNG_SIZE_SYMBOLS_DIR') or
                      str(Path(environment['SRCROOT']).parent / 'build/symbols' / ('native-' + platform)))
    report = optimize_bundle(app, platform=platform, identity=identity, symbol_dir=symbol_dir, keychain=keychain)
    symbol_dir.mkdir(parents=True, exist_ok=True)
    (symbol_dir / 'bundle-size-cleanup.json').write_text(json.dumps(report, indent=2) + '\n')
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--xcode-phase', action='store_true', required=True)
    parser.parse_args()
    try:
        print(json.dumps(xcode_phase(dict(os.environ)), indent=2))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f'Apple native package cleanup failed: {error}\n')


if __name__ == '__main__':
    main()
