"""macOS plugin selection must preserve real StoreKit/WebView/telemetry consumers."""
import base64
import json
from pathlib import Path
import plistlib
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from apple import select_macos_plugins as profile

ROOT = Path(__file__).resolve().parents[2]


def registrant():
    return ('import FlutterMacOS\n'
            + ''.join(f'import {name}\n' for name in profile.shared.PLUGIN_CLASSES)
            + 'func RegisterGeneratedPlugins(registry: FlutterPluginRegistry) {\n'
            + ''.join(f'  {klass}.register(with: registry.registrar(forPlugin: "{klass}"))\n'
                      for klass in profile.shared.PLUGIN_CLASSES.values()) + '}\n')


def macho(dependency=None):
    data = b''
    if dependency:
        name = dependency.encode() + b'\0'
        size = (24 + len(name) + 7) & ~7
        data = struct.pack('<6I', 0xc, size, 24, 0, 0, 0) + name + b'\0' * (size - 24 - len(name))
    return struct.pack('<8I', 0xfeedfacf, 0x100000c, 0, 6, 1 if data else 0, len(data), 0, 0) + data


class MacosPluginTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_swift_guards_survive_regeneration_and_sentry_switches(self):
        text = registrant()
        disabled = profile.guarded_registrant(text, False)
        self.assertEqual(disabled.count('#if false'), 6)
        self.assertEqual(disabled, profile.guarded_registrant(disabled, False))
        enabled = profile.guarded_registrant(disabled, True)
        self.assertEqual(enabled.count('#if false'), 4)
        self.assertEqual(enabled.count('#if true'), 2)
        self.assertEqual(disabled, profile.guarded_registrant(enabled, False))
        self.assertEqual(enabled, profile.guarded_registrant(text, True))
        # Exercise the actual checked-in generator shape as well.
        generated = (ROOT / 'macos/Flutter/GeneratedPluginRegistrant.swift').read_text()
        self.assertIn('InAppPurchasePlugin.register', profile.guarded_registrant(generated, False))

    def test_missing_or_changed_swift_registrar_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'registrar shape'):
            profile.guarded_registrant(registrant().replace('WebViewFlutterPlugin', 'NewClass'), False)

    def test_active_defines_override_generated_configuration_without_logging_values(self):
        path = self.root / 'macos/Flutter/ephemeral/Flutter-Generated.xcconfig'
        path.parent.mkdir(parents=True)
        value = base64.b64encode(b'ENABLE_SENTRY=true').decode()
        path.write_text('DART_DEFINES=' + value + '\n')
        self.assertTrue(profile.shared.sentry_enabled(profile.read_defines(self.root, {})))
        self.assertFalse(profile.shared.sentry_enabled(profile.read_defines(self.root, {'DART_DEFINES': ''})))

    def test_source_only_inspection_cannot_compile_without_pod_profile(self):
        self.assertIsNone(profile.prepare(self.root, False))
        with self.assertRaisesRegex(ValueError, 'selection is missing'):
            profile.check_build(self.root, False)

    def bundle(self):
        app = self.root / 'Pleazyng.app'
        (app / 'Contents/MacOS').mkdir(parents=True)
        (app / 'Contents/Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'Pleazyng'}))
        (app / 'Contents/MacOS/Pleazyng').write_bytes(macho())
        for name in ('flutter_inappwebview_macos', 'in_app_purchase_storekit'):
            framework = app / 'Contents/Frameworks' / (name + '.framework')
            version = framework / 'Versions/A'
            (version / 'Resources').mkdir(parents=True)
            (version / 'Resources/Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': name}))
            (version / name).write_bytes(macho())
            (framework / 'Versions/Current').symlink_to('A')
            (framework / 'Resources').symlink_to('Versions/Current/Resources')
            (framework / name).symlink_to('Versions/Current/' + name)
        return app

    def test_versioned_frameworks_are_verified_and_excluded_imports_fail(self):
        app = self.bundle()
        self.assertEqual(profile.verify_bundle(app, False)['verified_binaries'], 3)
        binary = app / 'Contents/MacOS/Pleazyng'
        binary.write_bytes(macho('@rpath/OpenIAP.framework/OpenIAP'))
        with self.assertRaisesRegex(ValueError, 'still links an excluded'):
            profile.verify_bundle(app, False)

    def test_external_framework_links_and_missing_required_plugins_fail(self):
        app = self.bundle()
        framework = app / 'Contents/Frameworks/flutter_inappwebview_macos.framework'
        binary = framework / 'flutter_inappwebview_macos'
        binary.unlink()
        outside = self.root / 'outside'
        outside.write_bytes(macho())
        binary.symlink_to(outside)
        with self.assertRaisesRegex(ValueError, 'escapes'):
            profile.verify_bundle(app, False)

    def test_compile_gate_rejects_wrong_telemetry_and_retains_audio_and_purchase_dependencies(self):
        installed = {'schema': 1, 'platform': 'macos', 'policy_identity': profile.policy_identity(),
                     'sentry_enabled': False, 'excluded_plugins': profile.shared.excluded_plugins(False)}
        receipt = self.root / profile.RECEIPT
        receipt.parent.mkdir(parents=True)
        receipt.write_text(json.dumps(installed))
        pods = self.root / 'macos/Pods/Manifest.lock'
        required = ('in_app_purchase_storekit', 'flutter_inappwebview_macos', 'OrderedSet', 'sherpa_onnx_macos', 'flutter_whisper_ggml')
        pods.write_text('PODS:\n' + ''.join(f'  - {name} (1.0)\n' for name in required))
        generated = self.root / 'macos/Flutter/GeneratedPluginRegistrant.swift'
        generated.parent.mkdir(parents=True)
        generated.write_text(registrant())
        with patch.object(profile, 'prepare', return_value=installed):
            profile.check_build(self.root, False)
            self.assertIn('#if false', generated.read_text())
            pods.write_text(pods.read_text() + '  - openiap (1.0)\n')
            with self.assertRaisesRegex(ValueError, 'billing/telemetry'):
                profile.check_build(self.root, False)
        with patch.object(profile, 'prepare', return_value={**installed, 'sentry_enabled': True}):
            with self.assertRaisesRegex(ValueError, 'do not match'):
                profile.check_build(self.root, True)

    def test_build_phase_is_before_swift_compilation_and_bundle_check_after_embedding(self):
        project = (ROOT / 'macos/Runner.xcodeproj/project.pbxproj').read_text()
        start = project.index('33CC10EC2044A3C60003C045 /* Runner */ = {')
        phases = project[start:project.index('buildRules = (', start)]
        self.assertLess(phases.index('Select native macOS plugins'), phases.index('/* Sources */'))
        self.assertGreater(phases.index('Verify native macOS plugins'), phases.index('[CP] Embed Pods Frameworks'))
        podfile = (ROOT / 'macos/Podfile').read_text()
        self.assertLess(podfile.index('pleazyng_select_macos_plugins'), podfile.index('flutter_install_all_macos_pods'))
        self.assertIn('pleazyng_record_macos_plugin_profile', podfile)


if __name__ == '__main__':
    unittest.main()
