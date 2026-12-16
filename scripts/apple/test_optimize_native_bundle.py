"""Exercise unsigned and versioned Apple cleanup without altering shared SDKs."""
import hashlib
import json
import subprocess
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

import optimize_native_bundle as native
from test_optimize_ios_bundle import macho

common = native.common


class NativeBundleTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.symbols = self.root / 'symbols'
        self.calls = []

    def bundle(self, platform):
        app = self.root / ('Fixture-' + platform + '.app')
        contents = app / 'Contents' if platform == 'macos' else app
        contents.mkdir(parents=True)
        (contents / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'org.fixture.app'}))
        framework = contents / 'Frameworks/App.framework'
        leaf = framework / 'Versions/A' if platform == 'macos' else framework
        leaf.mkdir(parents=True)
        resources = leaf / 'Resources' if platform == 'macos' else leaf
        resources.mkdir(exist_ok=True)
        (resources / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'App', 'CFBundleIdentifier': 'org.fixture.App'}))
        (leaf / 'App').write_bytes(macho())
        (leaf / 'App').chmod(0o755)
        assets = resources / 'flutter_assets'
        assets.mkdir()
        manifest = {'needed': [{'asset': 'needed'}]}
        (assets / 'needed').write_bytes(b'keep native reader/model')
        for name in common.WEB_ASSETS:
            path = assets / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'web-only wasm/js data')
            manifest[name] = [{'asset': name}]
        (assets / 'AssetManifest.bin').write_bytes(common.encode_manifest(manifest))
        if platform == 'macos':
            (framework / 'Versions/Current').symlink_to('A')
            (framework / 'App').symlink_to('Versions/Current/App')
            (framework / 'Resources').symlink_to('Versions/Current/Resources')
        return app, framework, assets

    def tool(self, arguments):
        self.calls.append(arguments)
        if arguments[:2] == ['xcrun', 'strip']:
            Path(arguments[5]).write_bytes(macho(local=False))
        return b''

    def test_unsigned_ios_and_tvos_preserve_exports_and_archive_removed_symbols(self):
        for platform in ('ios', 'tvos'):
            with self.subTest(platform=platform):
                app, framework, assets = self.bundle(platform)
                original = (framework / 'App').read_bytes()
                with patch.object(common, '_run', side_effect=self.tool), \
                        patch.object(common, '_entitlements', return_value={}), \
                        patch.object(common, '_signature_identifier', return_value='org.fixture.App'):
                    report = native.optimize_bundle(app, platform=platform, identity=None, symbol_dir=self.symbols)
                self.assertFalse(report['signing_enabled'])
                self.assertFalse(report['frameworks'][0]['signature_verified'])
                self.assertTrue(report['frameworks'][0]['runtime_sections_preserved'])
                self.assertEqual(next(self.symbols.rglob('*.unstripped')).read_bytes(), original)
                self.assertEqual(common.decode_manifest((assets / 'AssetManifest.bin').read_bytes()), {'needed': [{'asset': 'needed'}]})
                self.assertEqual((assets / 'needed').read_bytes(), b'keep native reader/model')
                self.assertFalse(any((assets / path).exists() for path in common.WEB_ASSETS))
                self.assertFalse(any('--sign' in call for call in self.calls))

    def test_versioned_macos_frameworks_keep_relative_links_and_reseal_changed_code(self):
        app, framework, assets = self.bundle('macos')
        digest = hashlib.sha256((framework / 'Resources/Info.plist').read_bytes()).hexdigest()
        signature = subprocess.CompletedProcess(
            ['codesign'], 0, stdout='', stderr=f'Hash type=sha256 size=32\n-1={digest}\n',
        )
        with patch.object(common.subprocess, 'run', return_value=signature) as display, \
                patch.object(common, '_run', side_effect=self.tool), \
                patch.object(common, '_entitlements', return_value={'fixture': True}), \
                patch.object(common, '_signature_identifier', return_value='org.fixture.App'), \
                patch.object(common, '_is_ad_hoc_signature', return_value=False):
            report = native.optimize_bundle(app, platform='macos', identity='-', symbol_dir=self.symbols)
        self.assertEqual(display.call_args.args[0][:3], ['codesign', '--display', '--verbose=6'])
        self.assertEqual(report['frameworks'][0]['info_plist_seal'], f'sha256:{digest}')
        self.assertTrue((framework / 'App').is_symlink())
        self.assertTrue((framework / 'Resources').is_symlink())
        self.assertEqual(common.symbol_inventory(framework / 'App')['local_count'], 0)
        self.assertTrue(report['frameworks'][0]['signature_verified'])
        self.assertTrue(any('--sign' in call for call in self.calls))
        self.assertTrue(any(call[:3] == ['codesign', '--verify', '--strict'] for call in self.calls))
        self.assertFalse((assets / next(iter(common.WEB_ASSETS))).exists())

    def test_external_debug_directory_and_framework_links_are_validated_before_changes(self):
        app, framework, assets = self.bundle('macos')
        original = (framework / 'App').read_bytes()
        with self.assertRaisesRegex(ValueError, 'outside'):
            native.optimize_bundle(app, platform='macos', identity=None, symbol_dir=app / 'debug')
        (framework / 'Versions/A/external').symlink_to(self.root)
        with self.assertRaisesRegex(ValueError, 'symlinked'):
            native.optimize_bundle(app, platform='macos', identity=None, symbol_dir=self.symbols)
        self.assertEqual((framework / 'App').read_bytes(), original)

    def test_changed_loaded_sections_abort_even_when_exports_are_unchanged(self):
        app, framework, _ = self.bundle('tvos')
        original = (framework / 'App').read_bytes()
        with patch.object(common, '_run', side_effect=self.tool), \
                patch.object(common, '_entitlements', return_value={}), \
                patch.object(common, 'runtime_fingerprints', side_effect=[['original'], ['changed']]):
            with self.assertRaisesRegex(ValueError, 'loaded code/data'):
                native.optimize_bundle(app, platform='tvos', identity=None, symbol_dir=self.symbols)
        self.assertEqual((framework / 'App').read_bytes(), original)

    def test_xcode_routes_unsigned_apple_and_keeps_existing_signed_ios_policy(self):
        base = {'CONFIGURATION': 'Release', 'PLATFORM_NAME': 'iphoneos', 'CODE_SIGNING_ALLOWED': 'YES'}
        self.assertIn('skipped', native.xcode_phase(base))
        self.assertIn('skipped', native.xcode_phase({**base, 'CONFIGURATION': 'Debug'}))
        for platform in native.PLATFORMS:
            env = {**base, 'PLATFORM_NAME': platform, 'CODE_SIGNING_ALLOWED': 'NO',
                   'TARGET_BUILD_DIR': str(self.root), 'WRAPPER_NAME': 'Candidate.app',
                   'SRCROOT': str(self.root / native.PLATFORMS[platform])}
            with patch.object(native, 'optimize_bundle', return_value={'schema_version': 1}) as optimize:
                native.xcode_phase(env)
                self.assertIsNone(optimize.call_args.kwargs['identity'])
                self.assertEqual(optimize.call_args.kwargs['platform'], native.PLATFORMS[platform])


if __name__ == '__main__':
    unittest.main()
