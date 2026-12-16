import unittest
from unittest.mock import Mock

from stores import apple_search_metadata as search


class AppleSearchTests(unittest.TestCase):
    def test_limits_and_terms(self):
        self.assertLessEqual(len(search.SUBTITLE), 30)
        self.assertLessEqual(len(search.KEYWORDS.encode()), 100)
        for term in ('Plex', 'Jellyfin', 'Emby'):
            self.assertIn(term, search.SUBTITLE)
        terms = search.KEYWORDS.lower().split(',')
        self.assertTrue({'audiobooks', 'ebooks', 'comics'} <= set(terms))
        self.assertEqual(len(terms), len(set(terms)))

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
