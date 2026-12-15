from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET
from generate_appcast import generate, spark


class UpdateFeedTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.mac = self.root / 'macos-dmg'
        self.mac.mkdir()
        self.kw = dict(version='3.0.59', build_number='218', release_url='https://github.com/snapetech-org/pleazyng/releases/tag/v3.0.59')
        self.asset('universal')

    def asset(self, arch):
        prefix = 'macos' if arch == 'universal' else f'macos-{arch}'
        package = 'pleazyng-' + prefix + '.dmg'
        (self.mac / package).write_bytes(b'payload')
        (self.mac / (prefix + '-ed-signature.txt')).write_text('A'*86+'==\n')
        (self.mac / (prefix + '-dmg-size.txt')).write_text('7\n')

    def test_architecture_feeds_are_separate_and_keep_universal_clients_safe(self):
        self.asset('arm64'); self.asset('x86_64')
        generate(self.root, **self.kw)
        for arch in ('arm64', 'x86_64'):
            row = ET.parse(self.root / f'appcast-macos-{arch}.xml').find('.//enclosure')
            self.assertTrue(row.attrib['url'].endswith(f'pleazyng-macos-{arch}.dmg'))
            self.assertEqual(row.attrib[spark('edSignature')], 'A'*86+'==')
        self.assertTrue(ET.parse(self.root / 'appcast.xml').find('.//enclosure').attrib['url'].endswith('/pleazyng-macos.dmg'))

    def test_legacy_recovery_arch_feeds_fall_back_to_verified_universal(self):
        generate(self.root, **self.kw)
        for arch in ('arm64', 'x86_64'):
            self.assertTrue(ET.parse(self.root / f'appcast-macos-{arch}.xml').find('.//enclosure').attrib['url'].endswith('/pleazyng-macos.dmg'))

    def test_partial_architecture_or_bad_size_is_not_published(self):
        self.asset('arm64')
        with self.assertRaisesRegex(ValueError, 'Both architecture'):
            generate(self.root, **self.kw)
        self.asset('x86_64')
        (self.mac / 'macos-arm64-dmg-size.txt').write_text('8')
        with self.assertRaisesRegex(ValueError, 'size metadata'):
            generate(self.root, **self.kw)

    def test_unsigned_assets_are_never_offered_as_updates(self):
        (self.mac / 'macos-ed-signature.txt').write_text('')
        for path in generate(self.root, **self.kw):
            self.assertIsNone(ET.parse(path).find('.//enclosure'))


if __name__ == '__main__':
    unittest.main()
