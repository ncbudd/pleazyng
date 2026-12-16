"""Inspect search fields or update only editable English (US) Apple drafts."""
import argparse
from pathlib import Path
import tempfile

from build_apple_store_archive import AppleProfileAPI, _apple_api_token
from stores.prepare_apple_review_draft import (
    APP_ID, MUTABLE_VERSION_STATES, PLATFORMS, exact_record, platform_versions, version_state,
)

SUBTITLE = 'Video Player, Music & Reader'
# Only integrations supported by the signed Apple editions. Reserve the rest
# for terms that differ by form factor and avoid repeating the subtitle.
COMMON = 'Plex,Jellyfin,Emby,audiobooks,comics,ebooks,podcasts,IPTV'
KEYWORDS = {
    'IOS': COMMON + ',EPUB,PDF,CBZ,manga,offline,OPDS,media,RSS',
    'MAC_OS': COMMON + ',EPUB,PDF,CBZ,manga,NAS,SMB,OPDS,DLNA,NFS',
    'TV_OS': COMMON + ',movies,live,TV,M3U,NAS,SMB,DLNA,EPG,VOD',
}


# When the shared subtitle is locked, keep music and reader searchable
# independently of the live or queued app info.
LOCKED_SUBTITLE_KEYWORDS = {
    'IOS': COMMON + ',music,reader,EPUB,PDF,CBZ,manga,offline',
    'MAC_OS': COMMON + ',music,reader,EPUB,PDF,CBZ,NAS,SMB,OPDS,TV',
    'TV_OS': COMMON + ',music,reader,movies,live,TV,M3U,NAS,DLNA',
}


def search_field(api, parent, field, value, apply):
    kind = {'subtitle': 'appInfoLocalizations', 'keywords': 'appStoreVersionLocalizations'}[field]
    records = api.items(f"/v1/{parent['type']}/{parent['id']}/{kind}")
    english = exact_record(records, kind, lambda a: a.get('locale') == 'en-US')
    path = f"/v1/{kind}/{english['id']}"
    current = english['attributes'].get(field)
    changed = current != value
    print(f"  {field} en-US: {current!r}, other locales: "
          f"{[r['attributes']['locale'] for r in records if r != english]}")
    if apply and changed:
        if version_state(parent) not in MUTABLE_VERSION_STATES:
            raise ValueError('Cannot edit locked Apple metadata')
        api.request(path, {'data': {'type': kind, 'id': english['id'],
                                   'attributes': {field: value}}}, method='PATCH')
        if api.request(path)['data']['attributes'].get(field) != value:
            raise ValueError(f'Apple did not retain {field}')
        print(f'  Verified {field}: {value}')
    return changed


def subtitle(api, apply):
    infos = api.items(f'/v1/apps/{APP_ID}/appInfos')
    editable = [i for i in infos if version_state(i) in MUTABLE_VERSION_STATES]
    if len(editable) > 1:
        raise ValueError('Ambiguous editable app info')
    for info in infos:
        print('Shared app info:', version_state(info))
        if info in editable or not apply:
            search_field(api, info, 'subtitle', SUBTITLE, apply)
    if not editable:
        print('No editable shared app info')
    return bool(editable)


def run(api, apply):
    drafts = []
    for platform in PLATFORMS:
        versions = platform_versions(api, platform)
        editable = [v for v in versions if version_state(v) in MUTABLE_VERSION_STATES]
        if len(editable) > 1:
            raise ValueError(f'Ambiguous editable versions for {platform}')
        drafts.extend(editable)
        for version in versions:
            state = version_state(version)
            if state in {'REPLACED_WITH_NEW_VERSION', 'REMOVED_FROM_SALE'}:
                continue
            print(platform, version['attributes']['versionString'], state)
            if not apply:
                search_field(api, version, 'keywords', KEYWORDS[platform], False)
    if not apply:
        subtitle(api, False)
        return
    if not drafts:
        raise ValueError('No editable versions. No changes made.')
    keywords = KEYWORDS if subtitle(api, True) else LOCKED_SUBTITLE_KEYWORDS
    for draft in drafts:
        print(draft['attributes']['platform'], draft['attributes']['versionString'])
        search_field(api, draft, 'keywords', keywords[draft['attributes']['platform']], True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='apple-search-') as directory:
        run(AppleProfileAPI(_apple_api_token(Path(directory))), args.apply)
