#!/usr/bin/env python3
"""List App Store Connect builds for a marketing version without changing them."""

import argparse
import json
from pathlib import Path
import re
import tempfile
from urllib.parse import urlencode

from build_apple_store_archive import AppleProfileAPI, _apple_api_token
from stores.prepare_apple_review_draft import APP_ID


PLATFORMS = {'IOS', 'TV_OS', 'MAC_OS'}


def inspect(api, version: str) -> dict:
    filters = urlencode({'filter[app]': APP_ID, 'filter[preReleaseVersion.version]': version})
    builds = []
    for candidate in api.items(f'/v1/builds?{filters}'):
        if candidate.get('type') != 'builds' or not re.fullmatch(r'[A-Za-z0-9-]{1,100}', candidate.get('id', '')):
            raise ValueError('Apple returned an unexpected build resource')
        attributes = candidate.get('attributes')
        if not isinstance(attributes, dict):
            raise ValueError('Apple returned a malformed build resource')
        number = attributes.get('version')
        if not isinstance(number, str) or not re.fullmatch(r'[1-9][0-9]*', number):
            raise ValueError('Apple returned a nonnumeric build number')
        pre_release = api.request(f'/v1/builds/{candidate["id"]}/preReleaseVersion').get('data', {})
        metadata = pre_release.get('attributes', {})
        if (pre_release.get('type') != 'preReleaseVersions' or metadata.get('version') != version
                or metadata.get('platform') not in PLATFORMS):
            raise ValueError('Apple returned a build for a different version or platform')
        builds.append({
            'platform': metadata['platform'], 'build_number': number,
            'processing_state': attributes.get('processingState'),
            'expired': attributes.get('expired'), 'uploaded_date': attributes.get('uploadedDate'),
        })
    builds.sort(key=lambda item: (item['platform'], int(item['build_number'])))
    seen = set()
    for build in builds:
        key = (build['platform'], build['build_number'])
        if key in seen:
            raise ValueError('Apple returned duplicate build numbers for one platform/version')
        seen.add(key)
    return {'app_id': APP_ID, 'store_version': version, 'builds': builds,
            'count': len(builds), 'read_only': True}


def inspect_uploads(api, version: str) -> list[dict]:
    # Failed deliveries can disappear from /builds before Apple creates a build.
    filters = urlencode({'filter[cfBundleShortVersionString]': version})
    uploads = []
    for item in api.items(f'/v1/apps/{APP_ID}/buildUploads?{filters}'):
        attrs = item['attributes']
        if (item.get('type') != 'buildUploads' or attrs.get('cfBundleShortVersionString') != version
                or attrs.get('platform') not in PLATFORMS):
            raise ValueError('Unexpected Apple upload identity')
        state = attrs.get('state') or {}
        uploads.append({'platform': attrs['platform'], 'build_number': attrs.get('cfBundleVersion'),
                        'state': state.get('state'), 'uploaded_date': attrs.get('uploadedDate'),
                        'errors': [{key: issue.get(key) for key in ('code', 'description', 'message')}
                                   for issue in state.get('errors') or []]})
    return uploads


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--receipt', type=Path, required=True)
    args = parser.parse_args()
    if not re.fullmatch(r'\d+\.\d+\.\d+', args.version):
        parser.error('Expected a stable App Store marketing version')
    with tempfile.TemporaryDirectory(prefix='pleazyng-apple-build-inventory-') as directory:
        api = AppleProfileAPI(_apple_api_token(Path(directory)))
        receipt = inspect(api, args.version)
        receipt['uploads'] = inspect_uploads(api, args.version)
        filters = urlencode({'filter[versionString]': args.version})
        receipt['listings'] = []
        for listing in api.items(f'/v1/apps/{APP_ID}/appStoreVersions?{filters}'):
            attrs = listing['attributes']
            if attrs['versionString'] != args.version or attrs['platform'] not in PLATFORMS:
                continue
            linked = api.request(f'/v1/appStoreVersions/{listing["id"]}/build').get('data') or {}
            build = linked.get('attributes', {})
            receipt['listings'].append({
                'platform': attrs['platform'], 'state': attrs.get('appVersionState') or attrs.get('appStoreState'),
                'build': build.get('version'), 'expired': build.get('expired'),
                'processing_state': build.get('processingState'),
            })
    args.receipt.write_text(json.dumps(receipt, indent=2) + '\n')
    print(f"Found {receipt['count']} App Store Connect builds for {args.version}; read-only inspection")


if __name__ == '__main__':
    main()
