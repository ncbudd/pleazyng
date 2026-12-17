#!/usr/bin/env python3
"""Measure package contents without installing or executing the application.

ZIP, TAR and IPK/DEB payloads are inspected in bounded streams. Other formats
report their measured archive size and explicitly leave payload size unknown;
their native staging directories can be inspected before signing/packaging.
Android bundle upload metadata is kept separate from device runtime payloads.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import stat
import tarfile
import zipfile

MAX_ENTRIES = 200_000
MAX_PAYLOAD = 16 * 1024**3
MAX_ENTRY = 4 * 1024**3
MAX_DUPLICATE_HASH = 256 * 1024**2
BLOCK = 1024 * 1024
ANDROID_ABIS = frozenset({'arm64-v8a', 'armeabi-v7a', 'x86_64'})
KNOWN_REQUIRED_DUPLICATE_NOTICES = (
    frozenset({
        'assets/licenses/qairt/NOTICE.txt',
        'assets/licenses/qairt/QNN_NOTICE.txt',
    }),
)


def canonical_name(name):
    while name.startswith('./'):
        name = name[2:]
    path = PurePosixPath(name)
    if not name or path.is_absolute() or '..' in path.parts or '\\' in name or '\0' in name:
        raise ValueError(f'Unsafe package entry: {name!r}')
    return path.as_posix()


def source_file(name):
    parts = PurePosixPath(name).parts
    return (any(part in {'notices', 'romm-notices', 'PleazyngRommNotices.bundle', 'build-recipe', 'licenses'}
                or part.endswith('-notices') for part in parts)
            or '/tools/dv/sources/' in '/' + name
            or '/data/experimental-dv/sources/' in '/' + name)


def category(name):
    lower = name.lower()
    if name.startswith('BUNDLE-METADATA/'):
        return 'upload_metadata'
    if source_file(name):
        return 'source_and_notices'
    if 'motion_models/' in name or '/litert/models/' in '/' + name or lower.endswith(('.tflite', '.onnx', '.mlmodel', '.mlmodelc')):
        return 'models'
    if lower.endswith(('.ttf', '.otf', '.ttc', '.ttf.xz', '.otf.xz')):
        return 'fonts'
    if lower.endswith(('.so', '.dll', '.dylib', '.exe')) or '.so.' in lower or '.framework/' in lower:
        return 'native_code'
    if lower.endswith('.dex'):
        return 'dex'
    return 'resources'


def hash_source(stream, expected):
    checksum = hashlib.sha256()
    total = 0
    while block := stream.read(min(BLOCK, expected + 1 - total)):
        total += len(block)
        if total > expected:
            raise ValueError('Package entry exceeds its declared size')
        checksum.update(block)
    if total != expected:
        raise ValueError('Truncated package entry')
    return checksum.hexdigest()


def needs_hash(name, size):
    return 64 * 1024 <= size <= MAX_DUPLICATE_HASH and (source_file(name) or category(name) == 'models')


def required_duplicate_notice_set(copies, *, android_package, apple_package, macos_app=False):
    """Allow only documented, byte-identical license notices shipped by vendors.

    Qualcomm's QAIRT package currently supplies the same notice under its
    general and QNN-specific filenames. Keep both named compliance files in
    Android packages while avoiding a false packaging failure for that exact
    pair. Any additional path with the same bytes still fails the duplicate
    check.
    """
    paths = {row['path'] for row in copies}
    # Flutter's in-app license viewer and MPVKit's own resource bundle
    # both ship SpatialAudioBridge's third-party notices.
    if macos_app and len(copies) == 2 and paths == {
        'Contents/Frameworks/App.framework/Versions/A/Resources/flutter_assets/assets/licenses/SpatialAudioBridge.txt',
        'Contents/Resources/MPVKit__MPVKit.bundle/Contents/Resources/licenses/spatialaudiobridge/'
        'Sources/SpatialAudioBridge/Resources/ThirdPartyNotices.txt',
    }:
        return True
    if apple_package and len(copies) == 2:
        # The product directory comes from Xcode and differs between platforms.
        root = PurePosixPath(copies[0]['path']).parts[:2]
        if len(root) == 2 and root[0] == 'Payload' and PurePosixPath(root[1]).suffix == '.app':
            app = '/'.join(root)
            return paths == {
                f'{app}/Frameworks/App.framework/flutter_assets/assets/licenses/SpatialAudioBridge.txt',
                f'{app}/MPVKit__MPVKit.bundle/licenses/spatialaudiobridge/'
                'Sources/SpatialAudioBridge/Resources/ThirdPartyNotices.txt',
            }
    return android_package and any(len(copies) == len(pair) and paths == {prefix + name for name in pair}
               for prefix in ('', 'base/') for pair in KNOWN_REQUIRED_DUPLICATE_NOTICES)



def entry(name, size, compressed=None, kind='file', checksum=None):
    if type(size) is not int or not 0 <= size <= MAX_ENTRY:
        raise ValueError('Package entry is outside the supported size bounds')
    name = canonical_name(name)
    result = {'path': name, 'bytes': size, 'kind': kind, 'category': category(name)}
    if compressed is not None:
        result['compressed_bytes'] = compressed
    if checksum:
        result['sha256'] = checksum
    return result


def verify_litecore_assets(archive, prefix):
    """Validate the final APK/AAB after Android has merged and filtered assets."""
    root = prefix + 'assets/litert/samsung/'
    folder = root + 'litecore/lib/arm64-v8a/'
    entries = {item.filename: item for item in archive.infolist() if item.filename.startswith(root)}
    packs = {name[len(folder):-3]: item for name, item in entries.items()
             if name.startswith(folder) and name.endswith('.so.xz')}
    index = folder + 'packed.json'
    if not packs and index not in entries:
        return  # Older releases shipped the original, uncompressed libraries.
    sums = root + 'SHA256SUMS'
    for name in (index, sums):
        if name not in entries or entries[name].file_size > 128 * 1024:
            raise ValueError(f'Missing or oversized LiteCore manifest: {name}')
    metadata = json.loads(archive.read(index))
    if not isinstance(metadata, dict) or set(metadata) != set(packs):
        raise ValueError('LiteCore pack inventory differs from packed.json')
    originals = {name[len(folder):] for name in entries if name.startswith(folder) and name.endswith('.so')}
    expected = set()
    for line in archive.read(sums).decode().splitlines():
        if not line.strip():
            continue
        _, name = line.split(maxsplit=1)
        name = root + name.removeprefix('*').removeprefix('./')
        if name.startswith(folder) and name.endswith('.so'):
            expected.add(name[len(folder):])
    if originals & set(packs) or originals | set(packs) != expected:
        raise ValueError('Missing or duplicated LiteCore runtime assets')
    for name, item in packs.items():
        record = metadata[name]
        if (not isinstance(record, dict) or record.get('packedBytes') != item.file_size
                or type(record.get('bytes')) is not int or not 0 < record['bytes'] <= 64 * 1024**2
                or not 0 < item.file_size < record['bytes']):
            raise ValueError(f'Invalid LiteCore pack length: {name}')
        with archive.open(item) as source:
            if hash_source(source, item.file_size) != record.get('sha256'):
                raise ValueError(f'Invalid LiteCore pack checksum: {name}')


def zip_entries(path):
    result = []
    with zipfile.ZipFile(path) as archive:
        if len(archive.infolist()) > MAX_ENTRIES:
            raise ValueError('Package contains too many entries')
        if sum(item.file_size for item in archive.infolist()) > MAX_PAYLOAD:
            raise ValueError('Package payload exceeds inventory bounds')
        if path.suffix.lower() in {'.apk', '.aab'}:
            verify_litecore_assets(archive, 'base/' if path.suffix.lower() == '.aab' else '')
        for item in archive.infolist():
            if item.is_dir():
                continue
            if item.flag_bits & 1:
                raise ValueError('Encrypted release package entries are not supported')
            mode = item.external_attr >> 16
            kind = 'symlink' if stat.S_ISLNK(mode) else 'file'
            row = entry(item.filename, item.file_size, item.compress_size, kind)
            parts = PurePosixPath(row['path']).parts
            if path.suffix.lower() == '.ipa':
                # Xcode also exports symbol packages and SwiftSupport alongside Payload.
                if parts[0] in {'Symbols', 'SwiftSupport', 'BCSymbolMaps', 'Signatures'}:
                    row['category'] = 'upload_metadata'
                elif (len(parts) == 3 and parts[0] == 'Payload' and parts[1].endswith('.app')
                      and parts[2] == parts[1][:-4]):
                    row['category'] = 'native_code'
                elif 'flutter_assets' in parts and row['category'] == 'native_code':
                    row['category'] = 'resources'
            if (path.suffix.lower() == '.apk' and len(parts) == 3 and parts[0] == 'lib'
                    and parts[2].endswith('.so')):
                row['jni_stored'] = item.compress_type == zipfile.ZIP_STORED
            if kind == 'file' and needs_hash(row['path'], row['bytes']):
                with archive.open(item) as stream:
                    row['sha256'] = hash_source(stream, row['bytes'])
            result.append(row)
    return result


def tar_entries(stream):
    result = []
    total = 0
    with tarfile.open(fileobj=stream, mode='r|*') as archive:
        for item in archive:
            if item.isdir():
                continue
            if len(result) >= MAX_ENTRIES:
                raise ValueError('Package contains too many entries')
            if not (item.isfile() or item.issym() or item.islnk()):
                raise ValueError('Package contains special filesystem entries')
            kind = 'file' if item.isfile() else 'symlink' if item.issym() else 'hardlink'
            row = entry(item.name, item.size, kind=kind)
            total += row['bytes']
            if total > MAX_PAYLOAD:
                raise ValueError('Package payload exceeds inventory bounds')
            if item.islnk():
                row['link_target'] = canonical_name(item.linkname)
            if item.isfile() and needs_hash(row['path'], row['bytes']):
                with archive.extractfile(item) as content:
                    row['sha256'] = hash_source(content, row['bytes'])
            result.append(row)
    return result


class MemberStream:
    """Expose only a bounded ar member to tar's streaming reader."""
    def __init__(self, source, remaining):
        self.source, self.remaining = source, remaining

    def read(self, size=-1):
        size = self.remaining if size < 0 else min(size, self.remaining)
        value = self.source.read(size)
        self.remaining -= len(value)
        return value


def ar_payload(path):
    with path.open('rb') as stream:
        if stream.read(8) != b'!<arch>\n':
            raise ValueError('Invalid ar package header')
        payload = None
        while header := stream.read(60):
            if len(header) != 60 or header[58:] != b'`\n':
                raise ValueError('Invalid ar package member')
            name = header[:16].decode('ascii').strip().rstrip('/')
            size = int(header[48:58].decode('ascii').strip())
            start = stream.tell()
            if size < 0 or start + size > path.stat().st_size:
                raise ValueError('Invalid ar package member size')
            if name.startswith('data.tar'):
                if payload is not None:
                    raise ValueError('Duplicate ar runtime payload')
                payload = tar_entries(MemberStream(stream, size))
            stream.seek(start + size + size % 2)
        if payload is None:
            raise ValueError('Package has no runtime data archive')
        return payload


def directory_entries(path):
    result, inodes = [], {}
    for root, directories, files in os.walk(path, followlinks=False):
        base = Path(root)
        # Directory links occupy their own entry, never follow them outside
        # the staged application (versioned Apple frameworks use these).
        linked = [name for name in directories if (base / name).is_symlink()]
        directories[:] = [name for name in directories if name not in linked]
        for name in sorted([*files, *linked]):
            file = base / name
            info = file.lstat()
            relative = file.relative_to(path).as_posix()
            if stat.S_ISLNK(info.st_mode):
                result.append(entry(relative, info.st_size, kind='symlink'))
                continue
            if not stat.S_ISREG(info.st_mode):
                raise ValueError('Runtime tree contains special files')
            inode = (info.st_dev, info.st_ino)
            if inode in inodes:
                row = entry(relative, 0, kind='hardlink')
                row['link_target'] = inodes[inode]
            else:
                row = entry(relative, info.st_size)
                inodes[inode] = relative
                if needs_hash(relative, info.st_size):
                    with file.open('rb') as content:
                        row['sha256'] = hash_source(content, info.st_size)
            result.append(row)
            if len(result) > MAX_ENTRIES:
                raise ValueError('Runtime tree contains too many files')
    return result


def violations(rows, expected_abis=None, *, android_package=False, apple_package=False, macos_app=False):
    errors, sources = [], defaultdict(list)
    names = {row['path'] for row in rows}
    native_abis = set()
    for row in rows:
        name = row['path']
        if row['category'] == 'upload_metadata':
            continue
        parts = PurePosixPath(name).parts
        suffix = PurePosixPath(name).suffix.lower()
        if not source_file(name) and row['kind'] == 'file':
            if suffix in {'.a', '.o', '.obj', '.pdb', '.lib'} or any(part.endswith('.dSYM') for part in parts):
                errors.append(f'build-only file in runtime: {name}')
        if (android_package or expected_abis is not None) and not source_file(name):
            # APK lib/<abi>/ and AAB <module>/lib/<abi>/ are the only native
            # roots. Do not ignore an unexpected ABI or count source fixtures
            # and vendor assets as installed native libraries.
            if len(parts) >= 3 and parts[0] == 'lib':
                native_abis.add(parts[1])
            elif len(parts) >= 4 and parts[1] == 'lib':
                native_abis.add(parts[2])
        if row.get('sha256'):
            sources[(row['category'], row['sha256'])].append(row)
    duplicates = []
    for (group, checksum), copies in sources.items():
        if len(copies) < 2:
            continue
        duplicates.append({'category': group, 'sha256': checksum,
                           'redundant_bytes': sum(row['bytes'] for row in copies[1:]),
                           'paths': [row['path'] for row in copies]})
        if (group in {'source_and_notices', 'models'}
                and not (group == 'source_and_notices' and required_duplicate_notice_set(
                    copies, android_package=android_package, apple_package=apple_package, macos_app=macos_app))):
            errors.append('duplicate bundled ' + group + ': ' + ', '.join(row['path'] for row in copies))
    if expected_abis is not None:
        expected = set(expected_abis)
        if not expected or not expected <= ANDROID_ABIS or native_abis != expected:
            errors.append(f'ABI set differs: expected {sorted(expected)}, found {sorted(native_abis)}')
        if 'arm64-v8a' not in expected and any('/litert/samsung/' in name for name in names):
            errors.append('ARM64 Samsung runtime in incompatible ABI package')
        if 'arm64-v8a' not in expected and any('google-tensor.xz' in name for name in names):
            errors.append('Tensor AOT models in incompatible ABI package')
    if native_abis - ANDROID_ABIS:
        errors.append(f'Unsupported Android native ABI directories: {sorted(native_abis - ANDROID_ABIS)}')
    return errors, duplicates, sorted(native_abis)


def measure(path, *, profile=None, expected_abis=None):
    path = Path(path)
    if path.is_symlink():
        raise ValueError('Package input must not be a symlink')
    if path.is_dir():
        rows, representation = directory_entries(path), 'staged_directory'
    elif zipfile.is_zipfile(path):
        rows, representation = zip_entries(path), 'zip'
    elif path.name.lower().endswith(('.apk', '.aab', '.ipa', '.tpk', '.zip', '.hap', '.vpk', '.nupkg', '.msixbundle')):
        raise ValueError('Recognized ZIP package is malformed or not inspectable')
    elif path.name.lower().endswith(('.tar.gz', '.tgz', '.tar.xz', '.tar')):
        with path.open('rb') as stream:
            rows = tar_entries(stream)
        representation = 'tar'
    elif path.suffix.lower() in {'.ipk', '.deb'}:
        rows, representation = ar_payload(path), 'ar_data_tar'
    else:
        rows, representation = None, 'archive_only'
    report = {'schema_version': 1, 'artifact': path.name, 'profile': profile,
              'representation': representation,
              'archive_bytes': path.stat().st_size if path.is_file() else None,
              'runtime_payload_bytes': None, 'upload_metadata_bytes': None,
              'installed_filesystem_bytes': 'requires_device_observation',
              'first_use_cache_bytes': 'requires_device_observation',
              'apple_processed_download_bytes': 'requires_app_store_connect',
              'violations': []}
    if rows is None:
        return report
    if len(rows) > MAX_ENTRIES or sum(row['bytes'] for row in rows) > MAX_PAYLOAD:
        raise ValueError('Package payload exceeds inventory bounds')
    if len(rows) != len({row['path'] for row in rows}):
        raise ValueError('Duplicate package paths')
    totals = defaultdict(int)
    for row in rows:
        totals[row['category']] += row['bytes']
    errors, duplicates, abis = violations(rows, expected_abis,
                                          android_package=path.suffix.lower() in {'.apk', '.aab'},
                                          apple_package=path.suffix.lower() == '.ipa',
                                          macos_app=path.is_dir() and path.suffix == '.app')
    if profile in {'automotive-audio', 'automotive-play-upload'}:
        if __package__:
            from .android_package_profile import automotive_payload_violations
        else:
            from android_package_profile import automotive_payload_violations
        errors.extend(automotive_payload_violations(row['path'] for row in rows))
    if path.suffix.lower() == '.apk':
        report['stored_jni_bytes'] = sum(row['bytes'] for row in rows if row.get('jni_stored'))
    runtime = [row for row in rows if row['category'] != 'upload_metadata']
    if representation == 'zip':
        report['runtime_zip_member_bytes'] = sum(row['compressed_bytes'] for row in runtime)
    report.update({'runtime_payload_bytes': sum(totals.values()) - totals['upload_metadata'],
                   'upload_metadata_bytes': totals['upload_metadata'],
                   'category_bytes': dict(sorted(totals.items())), 'abis': abis,
                   'largest_files': sorted(runtime, key=lambda row: (-row['bytes'], row['path']))[:50],
                   'entry_count': len(rows), 'duplicates': duplicates, 'violations': errors,
                   'payload_measurement': 'uncompressed regular files plus links; hardlinked data counted once'})
    return report


def compare(report, baseline, *, percent=3.0, allowance=1024**2):
    if (report.get('schema_version') != baseline.get('schema_version')
            or report.get('representation') != baseline.get('representation')
            or report.get('profile') != baseline.get('profile')):
        raise ValueError('Size comparison requires the same profile and representation')
    errors = []
    for field in ('archive_bytes', 'runtime_payload_bytes'):
        old, new = baseline.get(field), report.get(field)
        if old is None or new is None:
            continue
        limit = old + max(allowance, old * percent / 100)
        if new > limit:
            errors.append(f'{field} grew from {old} to {new} (limit {int(limit)})')
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('package', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--profile')
    parser.add_argument('--abis', help='exact comma-separated Android ABI set')
    parser.add_argument('--baseline', type=Path)
    parser.add_argument('--enforce', action='store_true')
    args = parser.parse_args()
    report = measure(args.package, profile=args.profile,
                     expected_abis=args.abis.split(',') if args.abis else None)
    if args.baseline:
        report['violations'].extend(compare(report, json.loads(args.baseline.read_text())))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + '\n')
    print(f"{report['artifact']}: archive={report['archive_bytes']} payload={report['runtime_payload_bytes']} bytes")
    if report['violations']:
        print('\n'.join(report['violations']))
    return 1 if args.enforce and report['violations'] else 0


if __name__ == '__main__':
    raise SystemExit(main())
