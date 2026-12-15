#!/usr/bin/env python3
"""Keep macOS native plugins aligned with reachable app consumers and Dart flags.

The shared Flutter dependency graph and pub cache remain intact. CocoaPods
filters only its macOS list, and an early build phase guards the regenerated
Swift registrant. A feature/consumer change fails before an unavailable native
API can ship. StoreKit, InAppWebView and enabled Sentry remain installed.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import plistlib
import re

if __package__:
    from . import select_ios_plugins as shared
else:
    import select_ios_plugins as shared

ROOT = Path(__file__).resolve().parents[2]
RECEIPT = Path('macos/Pods/pleazyng-native-plugins.json')


def policy_identity():
    return shared.manifest_digest({'macos': shared.sha256(Path(__file__)),
                                   'consumers': shared.sha256(Path(shared.__file__))})


def read_defines(root, environment):
    if 'DART_DEFINES' in environment:
        return environment['DART_DEFINES']
    config = root / 'macos/Flutter/ephemeral/Flutter-Generated.xcconfig'
    if not config.is_file():
        raise shared.PluginProfileError("Flutter's macOS generated configuration is missing")
    values = re.findall(r'(?m)^DART_DEFINES=(.*)$', config.read_text())
    if len(values) > 1:
        raise shared.PluginProfileError('Duplicate macOS DART_DEFINES')
    return values[0].strip() if values else ''


def prepare(root, enabled):
    if shared.source_only_checkout(root):
        return None
    shared.validate_consumers(root, shared.package_roots(root))
    return {'schema': 1, 'platform': 'macos', 'policy_identity': policy_identity(),
            'sentry_enabled': enabled, 'excluded_plugins': shared.excluded_plugins(enabled)}


def guarded_registrant(text, enabled):
    managed = re.compile(
        r'// PLEAZYNG_MACOS_PLUGIN_BEGIN (\w+)\n#if (?:true|false)\n(.*?)\n#endif\n// PLEAZYNG_MACOS_PLUGIN_END \1\n',
        re.DOTALL,
    )
    text = managed.sub(lambda match: match[2] + '\n', text)
    if 'PLEAZYNG_MACOS_PLUGIN_' in text:
        raise shared.PluginProfileError('Unrecognized macOS generated plugin guard')
    excluded = shared.excluded_plugins(enabled)
    for name, classname in shared.PLUGIN_CLASSES.items():
        for pattern in (rf'(?m)^import {name}\n',
                        rf'(?m)^  {classname}\.register\(with: registry\.registrar\(forPlugin: "{classname}"\)\)\n'):
            def guard(match):
                return (f'// PLEAZYNG_MACOS_PLUGIN_BEGIN {name}\n#if {"false" if name in excluded else "true"}\n'
                        + match[0] + f'#endif\n// PLEAZYNG_MACOS_PLUGIN_END {name}\n')
            text, count = re.subn(pattern, guard, text)
            if count != 1:
                raise shared.PluginProfileError(f'Generated macOS {name} registrar shape changed')
    return text


def check_build(root, enabled):
    receipt = root / RECEIPT
    if not receipt.is_file():
        raise shared.PluginProfileError('macOS native plugin selection is missing; run cd macos && pod install')
    profile = json.loads(receipt.read_text())
    if profile != prepare(root, enabled):
        raise shared.PluginProfileError("macOS Pods do not match this source/ENABLE_SENTRY setting; regenerate Flutter's macOS configuration with the intended defines, then cd macos && pod install")
    pods = (root / 'macos/Pods/Manifest.lock').read_text()
    for name in shared.PLUGIN_CLASSES:
        present = re.search(rf'(?m)^  - {name} \(', pods) is not None
        if present == (name in shared.excluded_plugins(enabled)):
            raise shared.PluginProfileError(f'Installed {name} does not match the macOS consumer profile')
    for name in ('in_app_purchase_storekit', 'flutter_inappwebview_macos', 'OrderedSet', 'sherpa_onnx_macos', 'flutter_whisper_ggml'):
        if not re.search(rf'(?m)^  - {re.escape(name)} \(', pods):
            raise shared.PluginProfileError(f'Required macOS native consumer {name} is missing')
    if re.search(r'(?m)^  - openiap \(', pods) or bool(re.search(r'(?m)^  - Sentry/HybridSDK \(', pods)) != enabled:
        raise shared.PluginProfileError('macOS billing/telemetry SDKs do not match the build profile')
    registrant = root / 'macos/Flutter/GeneratedPluginRegistrant.swift'
    original = registrant.read_text()
    changed = guarded_registrant(original, enabled)
    if changed != original:
        registrant.write_text(changed)


def verify_bundle(app, enabled):
    if app.is_symlink() or not app.is_dir() or app.suffix != '.app':
        raise shared.PluginProfileError('Expected the staged macOS app bundle')
    root = app.resolve()
    frameworks = app / 'Contents/Frameworks'
    forbidden = {'OpenIAP', 'flutter_inapp_purchase', 'webview_flutter_wkwebview'}
    required = {'flutter_inappwebview_macos', 'in_app_purchase_storekit'}
    sentry = {'Sentry', 'sentry_flutter'}
    if enabled:
        required |= sentry
    else:
        forbidden |= sentry
    present = {path.stem for path in frameworks.glob('*.framework')}
    if forbidden & present or required - present:
        raise shared.PluginProfileError('Embedded macOS frameworks do not match the selected native consumers')
    binaries = set()
    for bundle in (app, *sorted(frameworks.glob('*.framework'))):
        plist = bundle / ('Contents/Info.plist' if bundle == app else 'Resources/Info.plist')
        if not plist.is_file() and bundle != app:
            plist = bundle / 'Info.plist'
        if not plist.resolve(strict=True).is_relative_to(root):
            raise shared.PluginProfileError('Framework metadata escapes the app bundle')
        info = plistlib.loads(plist.read_bytes())
        name = info.get('CFBundleExecutable')
        if not isinstance(name, str) or not name or Path(name).name != name or name in ('.', '..'):
            raise shared.PluginProfileError('Invalid macOS bundle executable')
        binary = (bundle / 'Contents/MacOS' / name if bundle == app else bundle / name).resolve(strict=True)
        if not binary.is_relative_to(root) or not binary.is_file():
            raise shared.PluginProfileError('Framework executable escapes the app bundle')
        binaries.add(binary)
        for dependency in shared.linked_frameworks(binary):
            if any(f'/{name}.framework/' in dependency for name in forbidden):
                raise shared.PluginProfileError(f'{bundle.name} still links an excluded macOS framework')
    return {'verified': True, 'platform': 'macos', 'sentry_enabled': enabled,
            'excluded_frameworks': sorted(forbidden), 'verified_binaries': len(binaries)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-root', type=Path, default=ROOT)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--prepare', type=Path)
    mode.add_argument('--check-build', action='store_true')
    mode.add_argument('--verify-bundle', type=Path)
    args = parser.parse_args()
    root = args.source_root.resolve()
    try:
        enabled = False if args.prepare and shared.source_only_checkout(root) else shared.sentry_enabled(read_defines(root, os.environ))
        if args.prepare:
            value = prepare(root, enabled)
            args.prepare.parent.mkdir(parents=True, exist_ok=True)
            args.prepare.write_text(json.dumps(value, indent=2) + '\n')
        elif args.check_build:
            check_build(root, enabled)
        else:
            print(json.dumps(verify_bundle(args.verify_bundle, enabled), sort_keys=True))
    except (OSError, ValueError, KeyError) as error:
        parser.exit(1, f'macOS native plugin selection: {error}\n')


if __name__ == '__main__':
    main()
