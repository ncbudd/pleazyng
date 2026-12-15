#!/usr/bin/env python3
"""Subset tvOS icon fonts using the actual TVOS_BUILD AOT kernel.

The ordinary iOS asset build intentionally retains full fonts. The pinned tvOS
engine uses Flutter 3.47's const_finder protocol; we run the matching Flutter
SDK's tool after the tvOS frontend finishes, never using the iOS app.dill.
Unknown/dynamic icon uses fail before any font is changed. Text/language fonts
are not candidates. The receipt is kept beside external debug symbols.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import tempfile


ICON_LIBRARY = 'package:flutter/src/widgets/icon_data.dart'
# These icon-only families can retain a minimal empty font when the kernel has
# no references. Other families are changed only when const_finder identifies
# IconData uses, matching Flutter's normal release subsetting behavior.
ICON_ONLY_FAMILIES = frozenset((
    'MaterialIcons', 'packages/cupertino_icons/CupertinoIcons',
    'packages/simple_icons/SimpleIcons',
    *('packages/material_symbols_icons/MaterialSymbols' + suffix
      for suffix in ('Rounded', 'Outlined', 'Sharp')),
))


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(block)
    return value.hexdigest()


def icon_uses(result):
    if (not isinstance(result, dict) or not isinstance(result.get('constantInstances'), list)
            or not isinstance(result.get('nonConstantLocations'), list)):
        raise ValueError('Unsupported const_finder output; review the pinned tvOS Flutter tools')
    if result['nonConstantLocations']:
        raise ValueError('Nonconstant IconData in the tvOS kernel prevents safe font subsetting')
    families = {}
    for row in result['constantInstances']:
        if not isinstance(row, dict):
            raise ValueError('Invalid constant icon entry')
        code = row.get('codePoint')
        family, package = row.get('fontFamily'), row.get('fontPackage')
        if (type(code) is not int or not 0 <= code <= 0x10ffff
                or family is not None and (not isinstance(family, str) or not family)
                or package is not None and (not isinstance(package, str) or not package)):
            raise ValueError('Invalid constant icon fields')
        if family is not None:
            key = family if package is None else f'packages/{package}/{family}'
            families.setdefault(key, set()).add(code)
    return families


def safe_asset(root, value):
    if not isinstance(value, str):
        raise ValueError('Invalid font asset path')
    relative = PurePosixPath(value)
    if (not value or relative.is_absolute() or '..' in relative.parts
            or '\\' in value or relative.as_posix() != value):
        raise ValueError('Unsafe font asset path')
    target = root
    for part in relative.parts:
        target = target / part
        if target.is_symlink():
            raise ValueError('Linked fonts cannot be changed in place')
    if not target.is_file() or target.stat().st_size < 12:
        raise ValueError(f'Missing font asset: {value}')
    return target


def planned_fonts(assets, uses):
    entries = json.loads((assets / 'FontManifest.json').read_text())
    if not isinstance(entries, list):
        raise ValueError('Invalid Flutter FontManifest')
    found, paths, plan = set(), set(), []
    for row in entries:
        if not isinstance(row, dict) or not isinstance(row.get('family'), str):
            raise ValueError('Invalid Flutter font family')
        family = row['family']
        if family in found:
            raise ValueError('Duplicate Flutter font family')
        found.add(family)
        if family not in uses and family not in ICON_ONLY_FAMILIES:
            continue
        fonts = row.get('fonts')
        if not isinstance(fonts, list) or len(fonts) != 1 or not isinstance(fonts[0], dict):
            raise ValueError(f'Icon family {family} must contain exactly one font')
        path = safe_asset(assets, fonts[0].get('asset'))
        if path in paths:
            raise ValueError('Multiple icon families share a font file')
        paths.add(path)
        plan.append((family, path, sorted(uses.get(family, ()))))
    if uses.keys() - found:
        raise ValueError('tvOS kernel references fonts absent from its asset bundle: '
                         + ', '.join(sorted(uses.keys() - found)))
    return plan


def resolve_tools(flutter_root, host_tools):
    sdk = flutter_root / 'bin/cache/dart-sdk'
    cache = flutter_root / 'bin/cache/artifacts/engine'
    font_tool = next((directory / 'font-subset' for directory in
                      (host_tools, cache / 'darwin-x64', cache / 'darwin-arm64')
                      if (directory / 'font-subset').is_file()), None)
    if font_tool is None:
        raise ValueError('Flutter font-subset is missing; run flutter precache')
    engine_finder = host_tools / 'gen/const_finder.dart.snapshot'
    engine_dart = host_tools / 'dart-sdk/bin/dart'
    if engine_finder.is_file() and engine_dart.is_file():
        # A packaged host executable can be the wrong architecture for a new
        # worker. Probe it just as the build probes frontend_server's runtime.
        try:
            runnable = subprocess.run([str(engine_dart), '--version'], capture_output=True).returncode == 0
        except OSError:
            runnable = False
        if runnable:
            return engine_dart, engine_finder, font_tool
    if (sdk / 'version').read_text().strip() != (host_tools / 'dart-sdk/version').read_text().strip():
        raise ValueError('No const_finder matching the tvOS kernel Dart version is available')
    for platform in ('darwin-x64', 'darwin-arm64'):
        finder = cache / platform / 'const_finder.dart.snapshot'
        if finder.is_file():
            return sdk / 'bin/dart', finder, font_tool
    raise ValueError('Pinned Flutter const_finder is missing; run flutter precache')


def subset(kernel, assets, dart, finder, subset_tool):
    if kernel.is_symlink() or not kernel.is_file() or not kernel.stat().st_size:
        raise ValueError('The actual tvOS AOT kernel is missing')
    if assets.is_symlink() or not assets.is_dir():
        raise ValueError('Expected the staged tvOS Flutter asset directory')
    result = subprocess.run([
        str(dart), str(finder), '--kernel-file', str(kernel),
        '--class-library-uri', ICON_LIBRARY, '--class-name', 'IconData',
        '--annotation-class-name', '_StaticIconProvider',
        '--annotation-class-library-uri', ICON_LIBRARY,
    ], check=True, capture_output=True, text=True)
    plan = planned_fonts(assets, icon_uses(json.loads(result.stdout)))
    changes = []
    # Prepare every font first. A bad glyph or tool failure leaves all source
    # fonts intact, so a failed build cannot poison a later incremental build.
    with tempfile.TemporaryDirectory(prefix='.tvos-icons-', dir=assets.parent) as temporary:
        work = Path(temporary)
        outputs = []
        for index, (family, source, codes) in enumerate(plan):
            destination = work / str(index)
            subprocess.run([str(subset_tool), str(destination), str(source)],
                           input=' '.join(map(str, codes)) + ('\n' if codes else 'optional:32\n'),
                           check=True, capture_output=True, text=True)
            if not destination.is_file() or destination.stat().st_size < 12:
                raise ValueError('Font subsetting produced no usable font')
            # Keep a valid larger original rather than growing an already tiny
            # font. This also makes repeated subsetting harmless.
            if destination.stat().st_size > source.stat().st_size:
                shutil.copy2(source, destination)
            destination.chmod(source.stat().st_mode & 0o777)
            outputs.append((destination, source))
            changes.append({'family': family, 'asset': source.relative_to(assets).as_posix(),
                            'required_codepoints': codes, 'bytes_before': source.stat().st_size,
                            'bytes_after': destination.stat().st_size,
                            'sha256_before': digest(source), 'sha256_after': digest(destination)})
        for destination, source in outputs:
            destination.replace(source)
    return {'schema_version': 1, 'platform': 'tvos', 'kernel_sha256': digest(kernel),
            'const_finder_sha256': digest(finder), 'font_subset_sha256': digest(subset_tool),
            'fonts': changes, 'raw_bytes_removed': sum(row['bytes_before'] - row['bytes_after'] for row in changes)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--kernel', type=Path, required=True)
    parser.add_argument('--assets', type=Path, required=True)
    parser.add_argument('--flutter-root', type=Path, required=True)
    parser.add_argument('--host-tools', type=Path, required=True)
    parser.add_argument('--report', type=Path, required=True)
    args = parser.parse_args()
    if args.report.resolve().is_relative_to(args.assets.resolve()):
        raise ValueError('Font size evidence must stay outside the application assets')
    report = subset(args.kernel, args.assets, *resolve_tools(args.flutter_root, args.host_tools))
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + '\n')
    print(f"tvOS icon fonts: removed {report['raw_bytes_removed']:,} raw bytes using the tvOS kernel")


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        raise SystemExit(f'tvOS icon subsetting failed: {error}') from error
