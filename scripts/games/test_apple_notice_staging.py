"""Verify common corresponding-source resources on every Apple SDK layout."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest

import build_romm_apple as apple


class AppleNoticeStagingTests(unittest.TestCase):
    def fixture(self, root, platform):
        sources = {}
        for sdk, architectures in apple.SPECS[platform]:
            source = root / sdk
            source.mkdir()
            (source / 'core-source.tar.xz').write_bytes(b'exact corresponding source')
            (source / 'licenses').mkdir()
            (source / 'licenses/LICENSE').write_bytes(b'license retained')
            (source / 'build-recipe').mkdir()
            (source / 'build-recipe/CMakeLists.txt').write_bytes(b'exact build recipe')
            manifest = {
                'schemaVersion': 1,
                'platform': {'ios': 'iOS', 'tvos': 'tvOS', 'macos': 'Darwin'}[platform],
                'architecture': architectures.replace(';', ','),
                'cores': [{
                    'core': 'mgba', 'commit': 'a' * 40, 'sha256': hashlib.sha256(sdk.encode()).hexdigest(),
                    'sourceArchive': 'core-source.tar.xz',
                    'sourceSha256': hashlib.sha256(b'exact corresponding source').hexdigest(),
                    'licenses': ['licenses/LICENSE'],
                }],
            }
            (source / 'romm-cores.json').write_text(json.dumps(manifest))
            sources[sdk] = source
        return sources

    def test_all_platforms_have_one_complete_source_tree_and_resolving_sdk_receipts(self):
        for platform in apple.SPECS:
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                sources = self.fixture(root, platform)
                destination = root / 'notices'
                apple.stage_apple_notices(sources, destination, platform)
                self.assertEqual(len(list(destination.rglob('core-source.tar.xz'))), 1)
                self.assertEqual((destination / 'shared/build-recipe/CMakeLists.txt').read_bytes(), b'exact build recipe')
                for sdk, source in sources.items():
                    original = json.loads((source / 'romm-cores.json').read_text())
                    receipt = json.loads((destination / sdk / 'romm-cores.json').read_text())
                    self.assertEqual(receipt['architecture'], original['architecture'])
                    self.assertEqual(receipt['cores'][0]['sha256'], original['cores'][0]['sha256'])
                    row = receipt['cores'][0]
                    archive = (destination / sdk / row['sourceArchive']).resolve()
                    self.assertEqual(archive, destination / 'shared/core-source.tar.xz')
                    self.assertEqual(hashlib.sha256(archive.read_bytes()).hexdigest(), row['sourceSha256'])
                    self.assertEqual((destination / sdk / row['licenses'][0]).read_bytes(), b'license retained')
                spec = (apple.PACKAGE / 'apple' / f'plezy_romm_{platform}.podspec').read_text()
                self.assertIn(f"['Frameworks/{platform}/notices/*']", spec)
                self.assertNotIn(f'Frameworks/{platform}/notices/**/*', spec)

    def test_corrupted_archives_unsafe_paths_and_different_sdk_sources_fail_before_staging(self):
        for damage in ('archive', 'path', 'recipe', 'symlink', 'platform', 'sdk'):
            with self.subTest(damage=damage), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                sources = self.fixture(root, 'tvos')
                source = sources['appletvsimulator']
                if damage == 'archive':
                    (source / 'core-source.tar.xz').write_bytes(b'tampered')
                elif damage == 'recipe':
                    (source / 'build-recipe/CMakeLists.txt').write_bytes(b'unexpected change')
                elif damage == 'symlink':
                    (source / 'link').symlink_to(root / 'appletvos/core-source.tar.xz')
                elif damage == 'sdk':
                    sources.pop('appletvsimulator')
                else:
                    receipt = source / 'romm-cores.json'
                    value = json.loads(receipt.read_text())
                    if damage == 'path':
                        value['cores'][0]['sourceArchive'] = '../appletvos/core-source.tar.xz'
                    else:
                        value['platform'] = 'iOS'
                    receipt.write_text(json.dumps(value))
                destination = root / 'notices'
                with self.assertRaises(RuntimeError):
                    apple.stage_apple_notices(sources, destination, 'tvos')
                self.assertFalse(destination.exists())


if __name__ == '__main__':
    unittest.main()
