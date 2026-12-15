"""Qualify native pruning metadata, offline resources and rollback behavior."""
import base64
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import native_flutter_assets as assets


class NativeAssetTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name) / 'flutter_assets'
        self.root.mkdir()
        self.web = sorted(assets.codec.WEB_ASSETS)
        self.original = {name: [{'asset': name}] for name in self.web}
        self.original.update({'画像.png': [{'asset': '画像.png', 'dpr': 2.0}],
                              'assets/reader/book.js': [{'asset': 'assets/reader/book.js'}],
                              'assets/motion_models/fallback.bin': [{'asset': 'assets/motion_models/fallback.bin'}]})
        for name in self.original:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'runtime asset')
        self.binary = assets.codec.encode_manifest(self.original)
        (self.root / 'AssetManifest.bin').write_bytes(self.binary)
        (self.root / 'AssetManifest.bin.json').write_text(json.dumps(base64.b64encode(self.binary).decode()))
        (self.root / 'AssetManifest.json').write_text(json.dumps({name: [name] for name in self.original}))

    def test_default_keeps_reader_models_glyph_assets_and_repairs_all_manifest_forms(self):
        report = assets.prune_assets(self.root)
        expected = {name: value for name, value in self.original.items() if name not in self.web}
        self.assertEqual(report['removed'], self.web)
        self.assertGreater(report['savedBytes'], 0)
        self.assertEqual(assets.codec.decode_manifest((self.root / 'AssetManifest.bin').read_bytes()), expected)
        self.assertEqual(assets.codec.decode_manifest(base64.b64decode(json.loads((self.root / 'AssetManifest.bin.json').read_bytes()))), expected)
        self.assertEqual(json.loads((self.root / 'AssetManifest.json').read_bytes()), {name: [name] for name in expected})
        for name in expected:
            self.assertTrue((self.root / name).is_file())
        self.assertEqual(assets.prune_assets(self.root)['removed'], [])

    def test_explicit_product_profile_removes_only_named_prefixes(self):
        report = assets.prune_assets(self.root, remove_prefixes=('assets/reader/',))
        self.assertIn('assets/reader/book.js', report['removed'])
        self.assertTrue((self.root / 'assets/motion_models/fallback.bin').is_file())
        manifest = assets.codec.decode_manifest((self.root / 'AssetManifest.bin').read_bytes())
        self.assertNotIn('assets/reader/book.js', manifest)
        self.assertIn('assets/motion_models/fallback.bin', manifest)

    def test_unknown_manifest_format_and_unsafe_paths_preserve_every_input(self):
        for value in ('../escape/', '/absolute/', './assets/reader/', 'assets/reader'):
            with self.subTest(value=value), self.assertRaises(ValueError):
                assets.prune_assets(self.root, remove_prefixes=(value,))
        (self.root / 'AssetManifest.bin').write_bytes(b'new unsupported format')
        with self.assertRaises(ValueError):
            assets.prune_assets(self.root)
        for name in self.web:
            self.assertTrue((self.root / name).is_file())

    def test_symlinked_resource_subtree_is_rejected(self):
        (self.root / 'linked').symlink_to(self.root.parent, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'links'):
            assets.prune_assets(self.root)
        self.assertEqual((self.root / 'AssetManifest.bin').read_bytes(), self.binary)

    def test_failed_asset_move_restores_all_files_and_manifests(self):
        replace = os.replace
        def fail_one(source, target):
            if Path(source) == self.root / self.web[1] and Path(target).name == 'asset-1':
                raise OSError('fixture filesystem failure')
            replace(source, target)
        with patch.object(assets.os, 'replace', side_effect=fail_one), self.assertRaises(OSError):
            assets.prune_assets(self.root)
        self.assertEqual((self.root / 'AssetManifest.bin').read_bytes(), self.binary)
        for name in self.web:
            self.assertEqual((self.root / name).read_bytes(), b'runtime asset')

    def test_tizen_private_whisper_override_is_pruned_before_manifest_generation(self):
        package = self.root.parent / 'private-whisper'
        package.mkdir()
        names = sorted(name.removeprefix('packages/flutter_whisper_ggml/') for name in self.web)
        text = 'name: flutter_whisper_ggml\nversion: 0.0.2\nflutter:\n  assets:\n'
        text += ''.join('    - ' + name + '\n' for name in names)
        text += '  plugin:\n    platforms:\n      linux:\n        ffiPlugin: true\n'
        (package / 'pubspec.yaml').write_text(text)
        for name in names:
            path = package / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'web-only')
        (package / 'lib').mkdir()
        (package / 'lib/flutter_whisper.dart').write_text('// native and conditional web API')
        result = assets.prune_whisper_package(package)
        self.assertEqual(result['removed'], names)
        self.assertIn('  assets: []\n  plugin:', (package / 'pubspec.yaml').read_text())
        self.assertTrue((package / 'lib/flutter_whisper.dart').is_file())
        self.assertEqual(assets.prune_whisper_package(package)['removed'], [])


if __name__ == '__main__':
    unittest.main()
