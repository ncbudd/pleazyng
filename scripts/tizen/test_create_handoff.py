import json
from pathlib import Path
import tempfile
import unittest
import zipfile
from create_handoff import create, digest, PACKAGE, SOURCES, DOCUMENTS


class HandoffTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.commit = 'a' * 40
        for name in (PACKAGE, SOURCES, *DOCUMENTS):
            (self.root / name).write_text(name)
        self.receipt = {'source_commit': self.commit, 'source_dirty': False,
                        'signing': 'development-only-requires-tv-resigning', 'tv_install_verified': False}
        (self.root / (PACKAGE + '.json')).write_text(json.dumps(self.receipt))
        (self.root / (PACKAGE + '.sha256')).write_text(digest(self.root / PACKAGE) + '  ' + PACKAGE + '\n')

    def test_installer_and_sources_are_available_without_bundling_them_twice(self):
        manifest = create(self.root, self.commit)
        with zipfile.ZipFile(self.root / 'pleazyng-tizen-arm-tester-handoff.zip') as archive:
            self.assertEqual(set(archive.namelist()), {'external-artifacts.json', *DOCUMENTS})
            self.assertEqual(json.loads(archive.read('external-artifacts.json')), manifest)
        self.assertTrue((self.root / PACKAGE).is_file())
        self.assertTrue((self.root / SOURCES).is_file())
        self.assertEqual(manifest['artifacts'][1]['sha256'], digest(self.root / SOURCES))

    def test_corrupt_installer_is_rejected(self):
        (self.root / PACKAGE).write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'checksum'):
            create(self.root, self.commit)

    def test_source_receipt_is_bound_to_download(self):
        self.receipt['corresponding_source'] = {'file': SOURCES, 'sha256': 'bad', 'bytes': 9}
        (self.root / (PACKAGE + '.json')).write_text(json.dumps(self.receipt))
        with self.assertRaisesRegex(ValueError, 'source archive'):
            create(self.root, self.commit)

    def test_wrong_source_or_promoted_qualification_is_rejected(self):
        for field, value in [('source_commit', 'b'*40), ('source_dirty', True), ('tv_install_verified', True)]:
            (self.root / (PACKAGE + '.json')).write_text(json.dumps({**self.receipt, field:value}))
            with self.assertRaisesRegex(ValueError, 'qualification'):
                create(self.root, self.commit)


if __name__ == '__main__':
    unittest.main()
