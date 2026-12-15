#!/usr/bin/env python3
"""Generate signed universal and architecture-specific update feeds from staged assets."""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

SPARKLE = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
ET.register_namespace('sparkle', SPARKLE)


def spark(name):
    return '{' + SPARKLE + '}' + name


def signed_asset(directory: Path, package: str, prefix: str):
    signature_path = directory / (prefix + '-ed-signature.txt')
    signature = signature_path.read_text().strip() if signature_path.is_file() else ''
    if not signature:
        return None
    if re.fullmatch(r'[A-Za-z0-9+/]{86}==', signature) is None:
        raise ValueError(f'Invalid EdDSA signature metadata: {prefix}')
    asset = directory / package
    if asset.is_symlink() or not asset.is_file() or asset.stat().st_size <= 0:
        raise ValueError(f'Missing signed update asset: {package}')
    size_name = prefix + ('-installer-size.txt' if prefix == 'win' else '-dmg-size.txt')
    if int((directory / size_name).read_text().strip()) != asset.stat().st_size:
        raise ValueError(f'Update size metadata differs from signed archive: {package}')
    return {'name': package, 'bytes': asset.stat().st_size, 'signature': signature}


def generate(artifacts: Path, *, version: str, build_number: str, release_url: str):
    if not re.fullmatch(r'\d+\.\d+\.\d+(?:[-.][\w.-]+)?', version) or not re.fullmatch(r'[1-9][0-9]*', build_number):
        raise ValueError('Invalid release version/build number')
    if not re.fullmatch(r'https://github\.com/[^/]+/[^/]+/releases/tag/[^/]+', release_url):
        raise ValueError('Update release URL must identify the exact GitHub tag')
    download = release_url.replace('/releases/tag/', '/releases/download/')
    mac = artifacts / 'macos-dmg'
    universal = signed_asset(mac, 'pleazyng-macos.dmg', 'macos')
    thin = {arch: signed_asset(mac, f'pleazyng-macos-{arch}.dmg', f'macos-{arch}') for arch in ('arm64', 'x86_64')}
    present = [(mac / f'pleazyng-macos-{arch}.dmg').is_file() for arch in thin]
    if any(present) != all(present) or any(thin.values()) != all(thin.values()):
        raise ValueError('Both architecture-specific Mac updates must be present and signed together')
    windows = signed_asset(artifacts / 'windows-installer', 'pleazyng-windows-installer.exe', 'win')
    paths = []
    feeds = [('appcast.xml', [('macos', universal), ('windows', windows)])]
    # A verified legacy recovery can still generate safe per-architecture feeds
    # that point to the universal package, preserving installed clients' updates.
    feeds += [(f'appcast-macos-{arch}.xml', [('macos', thin[arch] or universal)]) for arch in thin]
    for name, enclosures in feeds:
        rss = ET.Element('rss', {'version':'2.0'})
        channel = ET.SubElement(rss, 'channel')
        ET.SubElement(channel, 'title').text = 'Pleazyng Updates'
        item = ET.SubElement(channel, 'item')
        ET.SubElement(item, 'title').text = f'Version {version}'
        ET.SubElement(item, spark('version')).text = build_number
        ET.SubElement(item, spark('shortVersionString')).text = version
        ET.SubElement(item, spark('releaseNotesLink')).text = release_url
        for platform, row in enclosures:
            if row is None:
                continue
            attributes = {'url': download + '/' + row['name'], 'length': str(row['bytes']),
                          'type': 'application/octet-stream', spark('edSignature'): row['signature'], spark('os'): platform}
            if platform == 'windows':
                attributes[spark('installerArguments')] = '/SILENT /SP-'
            ET.SubElement(item, 'enclosure', attributes)
        ET.indent(rss)
        destination = artifacts / name
        ET.ElementTree(rss).write(destination, encoding='utf-8', xml_declaration=True)
        paths.append(destination)
    return paths


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('artifacts', type=Path)
    parser.add_argument('--version', required=True)
    parser.add_argument('--build-number', required=True)
    parser.add_argument('--release-url', required=True)
    args = parser.parse_args()
    for path in generate(args.artifacts, version=args.version, build_number=args.build_number, release_url=args.release_url):
        print(path)


if __name__ == '__main__':
    main()
