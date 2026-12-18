#!/usr/bin/env python3
"""Verify the signed Amazon APK and record evidence without exposing signing keys."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile
import xml.etree.ElementTree as ET

PROFILE_ABIS = {
    'device': {'armeabi-v7a', 'arm64-v8a'},
    'emulator': {'x86_64'},
    'tablet': {'armeabi-v7a', 'arm64-v8a'},
    'automotive': {'arm64-v8a'},
}


def has_launcher(xmltree: str, category: str) -> bool:
    """Read aapt's compiled manifest tree, including activity-alias launchers."""
    root = ET.Element('root')
    stack = [(-1, root)]
    for line in xmltree.splitlines():
        element = re.match(r'(\s*)E: ([\w.-]+)', line)
        if element:
            indent = len(element[1])
            while stack[-1][0] >= indent:
                stack.pop()
            node = ET.SubElement(stack[-1][1], element[2])
            stack.append((indent, node))
            continue
        attribute = re.match(r'\s*A: (android:[\w]+)(?:\([^)]*\))?=(.*)', line)
        if attribute:
            value = attribute[2]
            quoted = re.match(r'"([^"]*)"', value)
            if quoted:
                value = quoted[1]
            elif value == '(type 0x12)0x0':
                value = 'false'
            elif value == '(type 0x12)0xffffffff':
                value = 'true'
            stack[-1][1].set(attribute[1], value)
    for application in root.iter('application'):
        if application.get('android:enabled') == 'false':
            continue
        for activity in application:
            if activity.tag not in {'activity', 'activity-alias'}:
                continue
            if activity.get('android:enabled') == 'false' or activity.get('android:exported') != 'true':
                continue
            target = activity.get('android:targetActivity')
            if target and any(node.get('android:name') == target and node.get('android:enabled') == 'false'
                              for node in application.findall('activity')):
                continue
            for intent in activity.findall('intent-filter'):
                actions = {node.get('android:name') for node in intent.findall('action')}
                categories = {node.get('android:name') for node in intent.findall('category')}
                if 'android.intent.action.MAIN' in actions and category in categories:
                    return True
    return False


def has_tv_launcher(xmltree: str) -> bool:
    """Compatibility wrapper retained for existing Fire TV verifier callers."""
    return has_launcher(xmltree, 'android.intent.category.LEANBACK_LAUNCHER')


def inspect_apk(apk: Path, build_tools: Path, *, require_compressed_jni: bool = False,
                profile: str = 'device') -> dict:
    if profile not in PROFILE_ABIS:
        raise ValueError('Unknown Amazon package profile')
    signature = subprocess.run(
        [str(build_tools / 'apksigner'), 'verify', '--verbose', '--print-certs', str(apk)],
        check=True, capture_output=True, text=True,
    ).stdout
    if re.search(r'CN=Android Debug', signature, re.IGNORECASE):
        raise ValueError('Fire TV store APK must not use an Android debug certificate')
    certificates = re.findall(r'Signer #\d+ certificate SHA-256 digest: ([0-9a-fA-F]{64})', signature)
    if not certificates:
        raise ValueError('No verified APK signing certificate')
    badging = subprocess.run(
        [str(build_tools / 'aapt'), 'dump', 'badging', str(apk)],
        check=True, capture_output=True, text=True,
    ).stdout
    if not re.search(r"^package: name='org\.snapetech\.pleazyng' ", badging, re.MULTILINE):
        raise ValueError('Unexpected Amazon package identity')
    manifest = subprocess.run(
        [str(build_tools / 'aapt'), 'dump', 'xmltree', str(apk), 'AndroidManifest.xml'],
        check=True, capture_output=True, text=True,
    ).stdout
    leanback_launcher = has_launcher(manifest, 'android.intent.category.LEANBACK_LAUNCHER')
    phone_launcher = has_launcher(manifest, 'android.intent.category.LAUNCHER')
    touchscreen_required = bool(re.search(
        r"^\s*uses-feature: name='android.hardware.touchscreen'$", badging, re.MULTILINE))
    automotive_required = bool(re.search(
        r"^\s*uses-feature: name='android.hardware.type.automotive'$", badging, re.MULTILINE))
    if profile in {'device', 'emulator'}:
        if not leanback_launcher:
            raise ValueError('Fire TV APK has no enabled exported Leanback launcher entry')
        if touchscreen_required or automotive_required:
            raise ValueError('Fire TV APK must be touchscreen-optional and exclude Automotive')
    elif profile == 'tablet':
        if not phone_launcher or not touchscreen_required or automotive_required:
            raise ValueError('Amazon Tablet APK must have a launcher, require touch and exclude Automotive')
    elif not automotive_required or touchscreen_required:
        raise ValueError('Amazon Automotive APK must require automotive hardware and leave touch optional')
    with zipfile.ZipFile(apk) as archive:
        names = set(archive.namelist())
        abis = sorted({name.split('/')[1] for name in names
                       if name.startswith('lib/') and name.endswith('/libflutter.so')})
        if set(abis) != PROFILE_ABIS[profile]:
            raise ValueError(f'Amazon {profile} APK must contain exactly {sorted(PROFILE_ABIS[profile])}')
        native_abis = {name.split('/')[1] for name in names
                       if name.startswith('lib/') and name.endswith('.so')}
        if native_abis != PROFILE_ABIS[profile]:
            raise ValueError('Amazon APK contains libraries for an incompatible ABI')
        if not all(f'lib/{abi}/libapp.so' in names for abi in abis):
            raise ValueError('Amazon APK must include the Flutter AOT runtime for its profile ABIs')
        if 'assets/AppstoreAuthenticationKey.pem' not in names:
            raise ValueError('Amazon Appstore authentication public key is missing')
        if require_compressed_jni:
            native_libraries = [
                entry for entry in archive.infolist()
                if entry.filename.startswith('lib/') and entry.filename.endswith('.so')
            ]
            if any(entry.compress_type != zipfile.ZIP_DEFLATED for entry in native_libraries):
                raise ValueError('Amazon APK must compress native libraries to reduce install staging space')
            if re.search(r'android:extractNativeLibs(?:\([^)]*\))?=\(type 0x12\)0x0\b', manifest):
                raise ValueError('Amazon APK must allow extraction of its compressed native libraries')
    min_sdk = re.search(r"^sdkVersion:'([0-9]+)'", badging, re.MULTILINE)
    if profile == 'device' and (not min_sdk or int(min_sdk.group(1)) != 25):
        raise ValueError('Amazon Fire TV APK must declare the verified API 25 minimum')
    if profile == 'tablet' and (not min_sdk or int(min_sdk.group(1)) != 25):
        raise ValueError('Amazon Tablet APK must declare the verified API 25 minimum')
    if profile == 'automotive' and (not min_sdk or int(min_sdk.group(1)) != 28):
        raise ValueError('Amazon Automotive APK must declare the verified API 28 minimum')
    version_code = re.search(r"versionCode='([0-9]+)'", badging)
    if not version_code:
        raise ValueError('Amazon APK does not declare a version code')
    code = int(version_code.group(1))
    if profile == 'device' and not 3000 < code < 500_000_000:
        raise ValueError('Amazon Fire TV APK has an invalid Fire TV version-code range')
    if profile == 'tablet' and not 500_000_000 < code < 1_000_000_000:
        raise ValueError('Amazon Tablet APK has an invalid tablet version-code range')
    if profile == 'automotive' and not 1_000_000_000 < code < 2_000_000_000:
        raise ValueError('Amazon Automotive APK has an invalid Automotive version-code range')
    version = re.search(r"versionName='([^']+)'", badging)
    with apk.open('rb') as stream:
        digest = hashlib.file_digest(stream, 'sha256').hexdigest()
    return {
        'schema_version': 2, 'artifact': apk.name, 'profile': profile,
        'sha256': digest,
        'size_bytes': apk.stat().st_size, 'package': 'org.snapetech.pleazyng',
        'version': version.group(1) if version else None,
        'version_code': int(version_code.group(1)) if version_code else None,
        'signer_sha256': [digest.lower() for digest in certificates],
        'abis': abis, 'leanback_launcher': leanback_launcher, 'launcher': phone_launcher,
        'touchscreen_required': touchscreen_required, 'automotive_required': automotive_required,
        'min_sdk': int(min_sdk.group(1)) if min_sdk else None,
        'debug_certificate': False,
        'qualification': 'static APK verification; device playback and IAP testing still required',
    }



def verify_receipt(apk: Path, receipt_path: Path) -> dict:
    receipt = json.loads(receipt_path.read_text())
    with apk.open('rb') as stream:
        digest = hashlib.file_digest(stream, 'sha256').hexdigest()
    schema = receipt.get('schema_version')
    # Immutable old releases retain their three-ABI receipt; all newly built
    # packages use explicit device/emulator profiles with exact ABI sets.
    valid_abis = (set(receipt.get('abis', [])) == {'armeabi-v7a', 'arm64-v8a', 'x86_64'}
                  if schema == 1 else receipt.get('profile') in PROFILE_ABIS
                  and set(receipt.get('abis', [])) == PROFILE_ABIS[receipt['profile']])
    if (schema not in (1, 2)
            or receipt.get('artifact') != apk.name
            or receipt.get('sha256') != digest
            or receipt.get('size_bytes') != apk.stat().st_size
            or receipt.get('package') != 'org.snapetech.pleazyng'
            or (receipt.get('profile') in {'device', 'emulator'} and receipt.get('leanback_launcher') is not True)
            or (receipt.get('profile') == 'tablet' and (
                receipt.get('launcher') is not True or receipt.get('touchscreen_required') is not True
                or receipt.get('automotive_required') is not False))
            or (schema == 2 and receipt.get('profile') == 'device' and (
                receipt.get('touchscreen_required') is not False or receipt.get('automotive_required') is not False
                or receipt.get('min_sdk') != 25))
            or (schema == 2 and receipt.get('profile') == 'automotive' and (
                receipt.get('automotive_required') is not True or receipt.get('touchscreen_required') is not False
                or receipt.get('min_sdk') != 28))
            or receipt.get('debug_certificate') is not False
            or not valid_abis
            or not receipt.get('signer_sha256')
            or not all(re.fullmatch(r'[0-9a-f]{64}', value) for value in receipt['signer_sha256'])):
        raise ValueError('Fire TV verification receipt does not match this signed release APK')
    return receipt


def verify_pair(device: dict, emulator: dict) -> None:
    if (device.get('schema_version') != 2 or device.get('profile') != 'device'
            or emulator.get('schema_version') != 2 or emulator.get('profile') != 'emulator'
            or not device.get('version') or not device.get('version_code')
            or any(device.get(field) != emulator.get(field)
                   for field in ('package', 'version', 'version_code', 'signer_sha256'))):
        raise ValueError('Fire TV device and emulator artifacts are not the same signed product version')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('apk', type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--build-tools', type=Path)
    mode.add_argument('--receipt', type=Path, help='Check an attested build receipt against the downloaded APK')
    parser.add_argument('--require-compressed-jni', action='store_true',
                        help='Require install-time extraction of compressed JNI libraries in new builds')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--profile', choices=sorted(PROFILE_ABIS), default='device')
    parser.add_argument('--emulator-apk', type=Path)
    parser.add_argument('--emulator-receipt', type=Path)
    args = parser.parse_args()
    if args.receipt:
        receipt = verify_receipt(args.apk, args.receipt)
    else:
        if not args.output:
            parser.error('--output is required when inspecting an APK')
        receipt = inspect_apk(args.apk, args.build_tools, require_compressed_jni=args.require_compressed_jni,
                              profile=args.profile)
        args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    if args.emulator_apk or args.emulator_receipt:
        if not args.emulator_apk or not args.emulator_receipt:
            parser.error('--emulator-apk and --emulator-receipt must be supplied together')
        verify_pair(receipt, verify_receipt(args.emulator_apk, args.emulator_receipt))
    print(f"Verified signed Fire TV APK: {args.apk.name}")


if __name__ == '__main__':
    main()
