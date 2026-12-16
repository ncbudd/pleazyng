import unittest
from unittest.mock import Mock

from stores import apple_search_metadata as search


class AppleSearchTests(unittest.TestCase):
    def test_limits_and_terms(self):
        self.assertLessEqual(len(search.SUBTITLE), 30)
        self.assertEqual(set(search.KEYWORDS), set(search.PLATFORMS))
        for keywords in (*search.KEYWORDS.values(), *search.LOCKED_SUBTITLE_KEYWORDS.values()):
            self.assertLessEqual(len(keywords.encode()), 100)
            terms = keywords.lower().split(',')
            self.assertTrue({'plex','jellyfin','emby','audiobooks','ebooks','comics','iptv','podcasts'} <= set(terms))
            self.assertEqual(len(terms), len(set(terms)))
        self.assertNotIn('offline', search.KEYWORDS['TV_OS'])

    def test_inspect_never_patches_even_with_editable_versions_and_shared_info(self):
        api = Mock()
        draft = {'id': 'v', 'type': 'appStoreVersions', 'attributes': {
            'appVersionState': 'PREPARE_FOR_SUBMISSION', 'platform': 'IOS', 'versionString': '3.0.54'}}
        info = {'id': 'i', 'type': 'appInfos', 'attributes': {'appStoreState': 'PREPARE_FOR_SUBMISSION'}}
        def items(path):
            if path.endswith('/appInfos'):
                return [info]
            if path.endswith('Localizations'):
                return [{'id': 'en', 'type': path.split('/')[-1], 'attributes': {'locale': 'en-US'}}]
            return [draft]
        api.items.side_effect = items
        search.run(api, False)
        api.request.assert_not_called()

    def test_apply_with_queued_ios_and_shared_info_only_updates_editable_tv(self):
        api = Mock()
        def version(platform, state):
            return {'type': 'appStoreVersions', 'id': platform, 'attributes': {
                'platform': platform, 'appVersionState': state, 'versionString': '3.0.54'}}
        api.items.side_effect = [
            [version('IOS', 'WAITING_FOR_REVIEW')], [], [version('TV_OS', 'PREPARE_FOR_SUBMISSION')],
            [{'type': 'appInfos', 'id': 'i', 'attributes': {'appStoreState': 'WAITING_FOR_REVIEW'}}],
            [{'type': 'appStoreVersionLocalizations', 'id': 'tv', 'attributes': {'locale': 'en-US'}}],
        ]
        expected = {'keywords': search.LOCKED_SUBTITLE_KEYWORDS['TV_OS']}
        api.request.return_value = {'data': {'attributes': expected}}
        search.run(api, True)
        patch, verify = api.request.call_args_list
        self.assertEqual(patch.args[0], '/v1/appStoreVersionLocalizations/tv')
        self.assertEqual(patch.args[1]['data']['attributes'], expected)
        self.assertEqual(verify.args, (patch.args[0],))

    def test_shared_subtitle_only_updates_editable_english_and_checks_readback(self):
        api = Mock()
        infos = [{'type': 'appInfos', 'id': state, 'attributes': {'appStoreState': state}}
                 for state in ('READY_FOR_SALE', 'PREPARE_FOR_SUBMISSION')]
        locales = [{'type': 'appInfoLocalizations', 'id': code, 'attributes': {'locale': code}}
                   for code in ('fr', 'en-US')]
        api.items.side_effect = [infos, locales]
        api.request.return_value = {'data': {'attributes': {'subtitle': 'unchanged'}}}
        with self.assertRaisesRegex(ValueError, 'did not retain'):
            search.subtitle(api, True)
        self.assertEqual(api.items.call_args.args[0], '/v1/appInfos/PREPARE_FOR_SUBMISSION/appInfoLocalizations')
        patch = api.request.call_args_list[0]
        self.assertEqual(patch.args[0], '/v1/appInfoLocalizations/en-US')
        self.assertEqual(patch.args[1]['data']['attributes'], {'subtitle': search.SUBTITLE})

    def test_locked_and_inspection_never_write(self):
        api = Mock()
        api.items.return_value = []
        search.run(api, False)
        with self.assertRaisesRegex(ValueError, 'No editable'):
            search.run(api, True)
        api.request.assert_not_called()
