#!/usr/bin/env python3
"""Write a small tester handoff with digest-bound links to separate release assets."""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

PACKAGE = 'pleazyng-tizen-arm-tester.tpk'
SOURCES = 'pleazyng-tizen-arm-native-sources.tar.gz'
DOCUMENTS = (PACKAGE + '.sha256', PACKAGE + '.json', 'pubspec-tizen.lock',
             'native-build.json', 'package.py', 'toolchain.json', 'tizen-tester.md')


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024**2), b''):
            value.update(chunk)
    return value.hexdigest()


def create(directory: Path, source_commit: str):
    for name in (PACKAGE, SOURCES, *DOCUMENTS):
        path = directory / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f'Tizen handoff is missing a regular file: {name}')
    report = json.loads((directory / (PACKAGE + '.json')).read_text())
    if (report.get('source_commit') != source_commit or report.get('source_dirty') is not False
            or report.get('signing') != 'development-only-requires-tv-resigning'
            or report.get('tv_install_verified') is not False):
        raise ValueError('Tizen package source/signing/device qualification differs from this tester handoff')
    rows = [{'file': name, 'sha256': digest(directory / name), 'bytes': (directory / name).stat().st_size,
             'role': 'installer-requires-tv-resigning' if name == PACKAGE else 'exact-corresponding-native-source',
             'download': 'same-GitHub-release/' + name} for name in (PACKAGE, SOURCES)]
    checksum = (directory / (PACKAGE + '.sha256')).read_text().strip().split()
    if checksum != [rows[0]['sha256'], PACKAGE]:
        raise ValueError('Tizen package checksum does not match the staged installer')
    source_receipt = report.get('corresponding_source')
    if source_receipt is not None and any(source_receipt.get(key) != rows[1][key] for key in ('file', 'sha256', 'bytes')):
        raise ValueError('Tizen source archive differs from the exact package receipt')
    manifest = {'schema_version': 1, 'source_commit': source_commit, 'artifacts': rows,
                'instructions': 'Download the TPK beside this handoff and keep its SHA-256 receipt. The source archive is a separate release asset. Re-sign the TPK for your TV as described in tizen-tester.md.'}
    destination = directory / 'pleazyng-tizen-arm-tester-handoff.zip'
    if destination.is_symlink():
        raise ValueError('Handoff output cannot be a symlink')
    with zipfile.ZipFile(destination, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        archive.writestr('external-artifacts.json', json.dumps(manifest, indent=2) + '\n')
        for name in DOCUMENTS:
            if (directory / name).stat().st_size > 1024**2:
                raise ValueError(f'Handoff metadata is unexpectedly large: {name}')
            archive.write(directory / name, arcname=name)
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--source-commit', required=True)
    args = parser.parse_args()
    create(args.directory, args.source_commit)
    print('Created pleazyng-tizen-arm-tester-handoff.zip; installer and corresponding source remain separate release assets')


if __name__ == '__main__':
    main()
