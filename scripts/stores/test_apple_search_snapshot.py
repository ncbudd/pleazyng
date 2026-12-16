import io
import json
import unittest
from unittest.mock import patch

from stores import apple_search_snapshot as snapshot


class SnapshotTest(unittest.TestCase):
    @patch.object(snapshot, 'urlopen')
    def test_uses_id_and_actual_count(self, request):
        rows = [{'trackId': 1, 'trackName': 'Pleazyng'},
                {'trackId': snapshot.APP_ID, 'trackName': 'Localized name'}]
        request.return_value = io.BytesIO(json.dumps({'results': rows}).encode())
        self.assertEqual(snapshot.sample('ca', 'comic reader'),
                         (2, 2, ['Pleazyng', 'Localized name']))
        self.assertIn('term=comic+reader&country=ca', request.call_args.args[0])

    @patch.object(snapshot, 'urlopen')
    def test_absence_and_failure_are_distinct(self, request):
        request.side_effect = [io.BytesIO(b'{"results":[]}'), TimeoutError()]
        self.assertEqual(snapshot.sample('us', 'pleazyng'), (0, '', []))
        with self.assertRaises(TimeoutError):
            snapshot.sample('us', 'pleazyng')
