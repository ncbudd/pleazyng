#!/usr/bin/env python3
"""Prevent old-bundle, wrong-store and shared-target signing profile reuse."""
import contextlib
import base64
from unittest.mock import Mock, patch
from copy import deepcopy
from datetime import datetime, timedelta
import io
import json
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_apple_store_archive as archive_helper
from build_apple_store_archive import (
    BUNDLE, GROUP, MUSIC_NFC_ENTITLEMENT, MUSIC_NFC_FILE, RELEASE_ENTITLEMENTS_FILE,
    configure_project, music_nfc_allowed, validate_profile,
)
from apple.configure_ios_music_widget import BUNDLE as WIDGET_BUNDLE, TARGET as WIDGET_TARGET, add_music_widget_target, verify_music_widget

TEAM = 'DM9A59DC85'
CERT = b'fixture-distribution-certificate'
UUID = '4fce21b1-451d-4b19-805c-530c11be00e9'


class SizeCleanupReceiptTests(unittest.TestCase):
    def test_historical_cleanup_source_keeps_only_its_original_verification_gate(self):
        project = {'objects': {'cleanup': {'isa': 'PBXShellScriptBuildPhase',
                                           'name': 'Optimize iOS release bundle'}}}
        original_pubspec = 'flutter:\n  assets:\n    - assets/motion_models/anvil-s-540p.onnx\n'
        self.assertEqual(
            archive_helper.size_verification_requirements('ios', project, original_pubspec),
            {'require_size_optimized': True},
        )
        self.assertEqual(
            archive_helper.size_verification_requirements('ios', {'objects': {}}, original_pubspec), {},
        )

    def test_scoped_model_gate_comes_from_product_pubspec_and_only_applies_to_ios(self):
        project = {'objects': {'cleanup': {'isa': 'PBXShellScriptBuildPhase',
                                           'name': 'Optimize iOS release bundle'}}}
        pubspec = (Path(__file__).resolve().parents[1] / 'pubspec.yaml').read_text()
        self.assertEqual(
            archive_helper.size_verification_requirements('ios', project, pubspec),
            {'require_size_optimized': True, 'require_desktop_model_excluded': True},
        )
        self.assertEqual(archive_helper.size_verification_requirements('tvos', project, pubspec), {})
        ios_model = pubspec.replace('platforms: [windows, linux]', 'platforms: [windows, linux, ios]')
        self.assertEqual(
            archive_helper.size_verification_requirements('ios', project, ios_model),
            {'require_size_optimized': True},
        )
        unrelated_section = pubspec.replace('\nflutter:\n', '\nother_settings:\n')
        self.assertEqual(
            archive_helper.size_verification_requirements('ios', project, unrelated_section),
            {'require_size_optimized': True},
        )

    def test_receipt_requires_matching_build_and_verified_frameworks_without_an_ota_claim(self):
        valid = {'schema_version': 1, 'platform': 'ios',
                 'scope': 'staged_frameworks_before_host_signing', 'app_bundle_id': BUNDLE,
                 'app_version': '3.0.56', 'app_build': '215', 'app_store_download_verified': False,
                 'frameworks': [{'signature_verified': True, 'exports_preserved': True, 'uuid_preserved': True,
                                 'info_plist_seal': 'sha256:fixture'}]}
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / 'receipt.json'
            path.write_text(json.dumps(valid))
            self.assertEqual(archive_helper.read_size_cleanup_receipt(path, version='3.0.56', build='215'), valid)
            for change in ({'app_build': '214'}, {'app_version': '3.0.52'}, {'platform': 'tvos'},
                           {'app_store_download_verified': True}, {'frameworks': [{'signature_verified': False}]},
                           {'app_bundle_id': 'other.app'}, {'schema_version': 2}):
                with self.subTest(change=change):
                    path.write_text(json.dumps({**valid, **change}))
                    with self.assertRaisesRegex(ValueError, 'receipt does not match'):
                        archive_helper.read_size_cleanup_receipt(path, version='3.0.56', build='215')


class TvosStoreProfileBootstrapTests(unittest.TestCase):
    def profile(self, bundle):
        return {'UUID': UUID, 'TeamIdentifier': [TEAM], 'DeveloperCertificates': [CERT],
                'Platform': ['tvOS'], 'ExpirationDate': datetime.now() + timedelta(days=365),
                'Entitlements': {'application-identifier': f'{TEAM}.{bundle}',
                                 'com.apple.security.application-groups': [GROUP]}}

    def api(self, bundle, profiles):
        class FakeAPI:
            def __init__(self):
                self.created = []

            def items(inner, path):
                if path.startswith('/v1/bundleIds?'):
                    return [{'id': 'bundle-resource', 'attributes': {'identifier': bundle, 'platform': 'UNIVERSAL'}}]
                if path == '/v1/bundleIds/bundle-resource/profiles?limit=200':
                    return profiles
                raise AssertionError(f'Unexpected Apple API list: {path}')

            def request(inner, path, body):
                inner.created.append((path, body))
                return {'data': {'id': UUID, 'attributes': {
                    'profileType': 'TVOS_APP_STORE', 'profileState': 'ACTIVE',
                    'profileContent': base64.b64encode(b'created profile').decode()}}}

        return FakeAPI()

    def test_reuses_only_active_profile_validated_for_tv_os_bundle_and_certificate(self):
        bundle = BUNDLE
        profiles = [{'id': UUID, 'attributes': {
            'profileType': 'TVOS_APP_STORE', 'profileState': 'ACTIVE',
            'expirationDate': '2030-01-01T00:00:00Z',
            'profileContent': base64.b64encode(b'active profile').decode()}}]
        api = self.api(bundle, profiles)
        with tempfile.TemporaryDirectory() as temporary, \
                patch.object(archive_helper, 'run', return_value=b'cms'), \
                patch.object(archive_helper.plistlib, 'loads', return_value=self.profile(bundle)):
            result = archive_helper._ensure_tvos_store_profile(
                api, Path(temporary), CERT, TEAM, bundle, 'certificate-resource')
        self.assertEqual(result, (b'active profile', UUID, False))
        self.assertEqual(api.created, [])

    def test_creates_new_profile_when_apple_marks_existing_profile_invalid(self):
        bundle = BUNDLE + '.TopShelfExtension'
        profiles = [{'id': UUID, 'attributes': {
            'profileType': 'TVOS_APP_STORE', 'profileState': 'INVALID',
            'expirationDate': '2030-01-01T00:00:00Z',
            'profileContent': base64.b64encode(b'invalid profile').decode()}}]
        api = self.api(bundle, profiles)
        with tempfile.TemporaryDirectory() as temporary, \
                patch.object(archive_helper, 'run', return_value=b'cms'), \
                patch.object(archive_helper.plistlib, 'loads', return_value=self.profile(bundle)):
            result = archive_helper._ensure_tvos_store_profile(
                api, Path(temporary), CERT, TEAM, bundle, 'certificate-resource')
        self.assertEqual(result, (b'created profile', UUID, True))
        request, body = api.created[0]
        self.assertEqual(request, '/v1/profiles')
        self.assertEqual(body['data']['attributes']['profileType'], 'TVOS_APP_STORE')
        self.assertEqual(body['data']['relationships']['bundleId']['data']['id'], 'bundle-resource')
        self.assertEqual(body['data']['relationships']['certificates']['data'][0]['id'], 'certificate-resource')

class AppleStoreSigningTests(unittest.TestCase):
    def profile(self):
        return {'UUID': UUID, 'TeamIdentifier': [TEAM], 'DeveloperCertificates': [CERT],
                'Platform': ['iOS'], 'ExpirationDate': datetime.now() + timedelta(days=365),
                'Entitlements': {'application-identifier': f'{TEAM}.{BUNDLE}',
                                 'com.apple.security.application-groups': [GROUP]}}

    def test_matching_profile_and_wrong_bundle_certificate_platform(self):
        def check(profile, **kwargs):
            return validate_profile(profile, bundle=BUNDLE, platform='ios', team=TEAM, certificate=CERT, **kwargs)
        self.assertEqual(check(self.profile()), UUID)
        changes = [('Entitlements', {'application-identifier': f'{TEAM}.org.snapetech.plezyng'}),
                   ('TeamIdentifier', ['OTHERTEAM1']), ('DeveloperCertificates', [b'other certificate']),
                   ('Platform', ['tvOS']), ('ExpirationDate', datetime.now() - timedelta(days=1))]
        for key, value in changes:
            with self.subTest(field=key):
                profile = self.profile(); profile[key] = value
                with self.assertRaises(ValueError): check(profile)

    def test_bundle_case_is_insensitive_but_team_namespace_and_full_bundle_remain_exact(self):
        profile = self.profile()
        profile['Entitlements']['application-identifier'] = TEAM + '.' + BUNDLE.upper()
        self.assertEqual(validate_profile(profile, bundle=BUNDLE, platform='ios', team=TEAM, certificate=CERT), UUID)
        for identifier in (TEAM.lower() + '.' + BUNDLE, TEAM + '.' + BUNDLE + '.extra',
                           TEAM + '.org.snapetech.*', TEAM + '.' + BUNDLE.replace('s', '\u017f')):
            with self.subTest(identifier=identifier), self.assertRaises(ValueError):
                profile['Entitlements']['application-identifier'] = identifier
                validate_profile(profile, bundle=BUNDLE, platform='ios', team=TEAM, certificate=CERT)

    def test_development_adhoc_enterprise_and_missing_group_are_rejected(self):
        for change in ('development', 'adhoc', 'enterprise', 'group'):
            with self.subTest(kind=change):
                profile = self.profile()
                if change == 'development': profile['Entitlements']['get-task-allow'] = True
                if change == 'adhoc': profile['ProvisionedDevices'] = ['fixture-device']
                if change == 'enterprise': profile['ProvisionsAllDevices'] = True
                if change == 'group': profile['Entitlements']['com.apple.security.application-groups'] = []
                with self.assertRaises(ValueError):
                    validate_profile(profile, bundle=BUNDLE, platform='ios', team=TEAM, certificate=CERT)

    def test_app_and_extension_get_distinct_profiles_without_changing_debug_or_other_targets(self):
        project = {'rootObject': 'root', 'objects': {'root': {'targets': ['app', 'extension', 'other']}}}
        objects = project['objects']
        for target, name in [('app', 'Runner'), ('extension', 'TopShelfExtension'), ('other', 'Other')]:
            objects[target] = {'isa': 'PBXNativeTarget', 'name': name, 'buildConfigurationList': target+'list'}
            objects[target+'list'] = {'buildConfigurations': [target+'release', target+'debug']}
            objects[target+'release'] = {'name': 'Release', 'buildSettings': {'KEEP': 'value'}}
            objects[target+'debug'] = {'name': 'Debug', 'buildSettings': {'KEEP': 'debug'}}
        original = deepcopy(project)
        bindings = {'Runner': {'bundle': BUNDLE, 'uuid': UUID},
                    'TopShelfExtension': {'bundle': BUNDLE+'.TopShelfExtension', 'uuid': 'different-extension-profile'}}
        configure_project(project, bindings, TEAM, 'fixture-fingerprint', Path('/tmp/task-signing.keychain-db'))
        for target, name in [('app', 'Runner'), ('extension', 'TopShelfExtension')]:
            settings = objects[target+'release']['buildSettings']
            self.assertEqual(settings['PROVISIONING_PROFILE_SPECIFIER'], bindings[name]['uuid'])
            self.assertEqual(settings['PRODUCT_BUNDLE_IDENTIFIER'], bindings[name]['bundle'])
            self.assertEqual(settings['KEEP'], 'value')
            self.assertEqual(objects[target+'debug'], original['objects'][target+'debug'])
        self.assertEqual(objects['otherrelease'], original['objects']['otherrelease'])
        with self.assertRaises(ValueError):
            configure_project(project, {'Absent': bindings['Runner']}, TEAM, 'fingerprint', Path('/tmp/keychain'))

    def test_only_explicit_ios_host_capabilities_enter_signed_release_entitlements(self):
        car, siri = archive_helper.CAR_CAPABILITIES
        profile = self.profile()
        profile['Entitlements'].update({car: True, siri: 'true'})
        self.assertEqual(archive_helper.authorized_car_capabilities(profile, 'ios', 'Runner'), [car])
        self.assertEqual(archive_helper.authorized_car_capabilities(profile, 'tvos', 'Runner'), [])
        self.assertEqual(archive_helper.authorized_car_capabilities(profile, 'ios', 'MusicWidget'), [])
        with tempfile.TemporaryDirectory() as temp:
            original = Path(temp) / 'existing.plist'
            original.write_bytes(plistlib.dumps({'existing': ['preserved']}))
            generated = Path(temp) / 'car.plist'
            settings = {'CODE_SIGN_ENTITLEMENTS': str(original)}
            project = {'rootObject': 'root', 'objects': {
                'root': {'targets': ['app']},
                'app': {'isa': 'PBXNativeTarget', 'name': 'Runner', 'buildConfigurationList': 'configs'},
                'configs': {'buildConfigurations': ['release']},
                'release': {'name': 'Release', 'buildSettings': settings},
            }}
            configure_project(project, {'Runner': {'uuid': UUID, 'bundle': BUNDLE, 'car_capabilities': [car]}},
                              TEAM, 'certificate', Path(temp), car_entitlements=generated)
            self.assertEqual(plistlib.loads(Path(settings['CODE_SIGN_ENTITLEMENTS']).read_bytes()),
                             {'existing': ['preserved'], car: True})

    def test_nfc_requires_explicit_tag_capability_without_replacing_other_entitlements(self):
        profile = self.profile()
        self.assertFalse(music_nfc_allowed(profile, 'ios'))
        profile['Entitlements'][MUSIC_NFC_ENTITLEMENT] = ['NDEF']
        self.assertFalse(music_nfc_allowed(profile, 'ios'))
        profile['Entitlements'][MUSIC_NFC_ENTITLEMENT] = ['TAG']
        self.assertTrue(music_nfc_allowed(profile, 'ios'))
        self.assertFalse(music_nfc_allowed(profile, 'tvos'))
        settings = {}
        project = {'rootObject': 'root', 'objects': {
            'root': {'targets': ['app']},
            'app': {'isa': 'PBXNativeTarget', 'name': 'Runner', 'buildConfigurationList': 'configs'},
            'configs': {'buildConfigurations': ['release']},
            'release': {'name': 'Release', 'buildSettings': settings},
        }}
        binding = {'Runner': {'bundle': BUNDLE, 'uuid': UUID, 'music_nfc': False}}
        configure_project(project, binding, TEAM, 'fixture', Path('/tmp/keychain'))
        self.assertNotIn('CODE_SIGN_ENTITLEMENTS', settings)
        self.assertNotIn('PLEAZYNG_MUSIC_NFC_ENABLED', settings)
        binding['Runner']['music_nfc'] = True
        configure_project(project, binding, TEAM, 'fixture', Path('/tmp/keychain'))
        self.assertEqual(settings['CODE_SIGN_ENTITLEMENTS'], MUSIC_NFC_FILE)
        self.assertEqual(settings.pop('PLEAZYNG_MUSIC_NFC_ENABLED'), 'YES')
        settings['CODE_SIGN_ENTITLEMENTS'] = RELEASE_ENTITLEMENTS_FILE
        configure_project(project, binding, TEAM, 'fixture', Path('/tmp/keychain'))
        self.assertEqual(settings['CODE_SIGN_ENTITLEMENTS'], MUSIC_NFC_FILE)
        self.assertEqual(settings.pop('PLEAZYNG_MUSIC_NFC_ENABLED'), 'YES')
        music_nfc_entitlements = plistlib.loads((Path('ios') / MUSIC_NFC_FILE).read_bytes())
        self.assertEqual(music_nfc_entitlements['keychain-access-groups'], [])
        self.assertEqual(music_nfc_entitlements[MUSIC_NFC_ENTITLEMENT], ['TAG'])
        settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Custom.entitlements'
        configure_project(project, binding, TEAM, 'fixture', Path('/tmp/keychain'))
        self.assertEqual(settings['CODE_SIGN_ENTITLEMENTS'], 'Runner/Custom.entitlements')
        self.assertNotIn('PLEAZYNG_MUSIC_NFC_ENABLED', settings)

    def test_runner_keychain_entitlements_are_wired_for_debug_profile_and_release(self):
        project = Path('ios/Runner.xcodeproj/project.pbxproj').read_text(encoding='utf-8')
        self.assertEqual(project.count('CODE_SIGN_ENTITLEMENTS = Runner/DebugProfile.entitlements;'), 2)
        self.assertEqual(project.count('CODE_SIGN_ENTITLEMENTS = Runner/Release.entitlements;'), 1)
        debug_profile = plistlib.loads(Path('ios/Runner/DebugProfile.entitlements').read_bytes())
        release = plistlib.loads(Path('ios/Runner/Release.entitlements').read_bytes())
        music_nfc = plistlib.loads((Path('ios') / MUSIC_NFC_FILE).read_bytes())
        self.assertEqual(debug_profile, {'keychain-access-groups': []})
        self.assertEqual(release, {'keychain-access-groups': []})
        self.assertEqual(music_nfc['keychain-access-groups'], [])
        self.assertEqual(music_nfc[MUSIC_NFC_ENTITLEMENT], ['TAG'])

    def test_widget_build_embeds_a_distinct_profile_without_changing_debug_or_dropping_nfc(self):
        project = {'rootObject': 'root', 'objects': {
            'root': {'targets': ['app'], 'mainGroup': 'sources', 'productRefGroup': 'products'},
            'sources': {'children': []}, 'products': {'children': []},
            'app': {'isa': 'PBXNativeTarget', 'name': 'Runner', 'buildConfigurationList': 'configs',
                    'buildPhases': ['compile', 'thin', 'pods'], 'dependencies': []},
            'configs': {'buildConfigurations': ['release', 'debug']},
            'release': {'name': 'Release', 'buildSettings': {
                'CODE_SIGN_ENTITLEMENTS': RELEASE_ENTITLEMENTS_FILE,
                'OTHER_LDFLAGS': ['$(inherited)', '-lc++'],
            }},
            'debug': {'name': 'Debug', 'buildSettings': {'KEEP': 'debug'}},
            'compile': {'isa': 'PBXSourcesBuildPhase'}, 'thin': {'name': 'Thin Binary'},
            'pods': {'name': '[CP] Embed Pods Frameworks'},
            'snapshot': {'isa': 'PBXFileReference', 'path': 'MusicWidget/MusicWidgetSnapshot.swift'},
            'intent': {'isa': 'PBXFileReference', 'path': 'MusicWidget/MusicWidgetTransportIntent.swift'},
        }}
        objects = project['objects']
        add_music_widget_target(project)
        widget_id = objects['root']['targets'][-1]
        widget = objects[widget_id]
        self.assertEqual(widget['name'], WIDGET_TARGET)
        self.assertEqual(widget['productType'], 'com.apple.product-type.app-extension')
        self.assertEqual(objects[objects['app']['dependencies'][0]]['target'], widget_id)
        phases = objects['app']['buildPhases']
        self.assertEqual(phases[2:], ['thin', 'pods'])
        embed = objects[phases[1]]
        self.assertEqual(embed['dstSubfolderSpec'], '13')
        self.assertEqual(objects[embed['files'][0]]['fileRef'], widget['productReference'])
        self.assertEqual(len(objects[widget['buildPhases'][0]]['files']), 3)
        with self.assertRaises(ValueError):
            add_music_widget_target(project)
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / 'entitlements.plist'
            configure_project(project, {
                'Runner': {'bundle': BUNDLE, 'uuid': UUID, 'music_nfc': True},
                WIDGET_TARGET: {'bundle': WIDGET_BUNDLE, 'uuid': 'widget-profile'},
            }, TEAM, 'fixture', Path(temporary) / 'keychain', widget_host_entitlements=path)
            entitlements = plistlib.loads(path.read_bytes())
            self.assertEqual(entitlements['com.apple.security.application-groups'], [GROUP])
            self.assertEqual(entitlements['keychain-access-groups'], [])
            self.assertEqual(entitlements[MUSIC_NFC_ENTITLEMENT], ['TAG'])
        release = objects['release']['buildSettings']
        self.assertEqual(release['OTHER_LDFLAGS'], ['$(inherited)', '-lc++', '-weak_framework', 'AppIntents'])
        self.assertIn('PLEAZYNG_MUSIC_WIDGET_HOST', release['SWIFT_ACTIVE_COMPILATION_CONDITIONS'])
        self.assertEqual(objects['debug']['buildSettings'], {'KEEP': 'debug'})
        config = next(objects[key] for key in objects[widget['buildConfigurationList']]['buildConfigurations']
                      if objects[key]['name'] == 'Release')['buildSettings']
        self.assertEqual(config['PROVISIONING_PROFILE_SPECIFIER'], 'widget-profile')
        self.assertEqual(config['CODE_SIGN_ENTITLEMENTS'], 'MusicWidget/MusicWidget.entitlements')
        self.assertEqual(config['PRODUCT_BUNDLE_IDENTIFIER'], WIDGET_BUNDLE)

    def test_widget_export_requires_the_expected_extension_bundle(self):
        for bundle, valid in ((WIDGET_BUNDLE, True), (BUNDLE, False), (None, False)):
            with self.subTest(bundle=bundle):
                package = io.BytesIO()
                with zipfile.ZipFile(package, 'w') as output:
                    output.writestr('Payload/Pleazyng.app/Info.plist', plistlib.dumps({'CFBundleIdentifier': BUNDLE}))
                    if bundle:
                        output.writestr(f'Payload/Pleazyng.app/PlugIns/{WIDGET_TARGET}.appex/Info.plist',
                                        plistlib.dumps({'CFBundleIdentifier': bundle}))
                if valid:
                    verify_music_widget(package)
                else:
                    with self.assertRaises(ValueError):
                        verify_music_widget(package)


class AppleProfileBootstrapTests(unittest.TestCase):
    def test_api_rejects_foreign_pagination_and_redacts_errors(self):
        import urllib.error
        api = archive_helper.AppleProfileAPI('fixture-secret-token')
        api.opener = Mock()
        for url in ('https://evil.invalid/v1/profiles', 'http://api.appstoreconnect.apple.com/v1/profiles',
                    'https://api.appstoreconnect.apple.com@evil.invalid/v1/profiles'):
            with self.assertRaises(ValueError): api.request(url)
        api.opener.open.assert_not_called()
        api.opener.open.side_effect = urllib.error.HTTPError('secret-url', 403, 'SECRET BODY', {}, None)
        with self.assertRaisesRegex(RuntimeError, '^Apple provisioning API returned HTTP 403$'):
            api.request('/v1/profiles')
        with patch.object(api, 'request', return_value={'data': [], 'links': {'next': '/v1/profiles'}}):
            with self.assertRaisesRegex(ValueError, 'pagination'):
                api.items('/v1/profiles')

    def test_unsigned_checkpoint_is_attested_and_uploaded_before_store_archive(self):
        workflow = (Path(__file__).resolve().parents[1]/'.github/workflows/build.yml').read_text()
        begin = workflow.index('      - name: Create unsigned developer IPA')
        archive = workflow.index('      - name: Build signed iOS App Store IPA', begin)
        checkpoint = workflow[begin:archive]
        self.assertIn('Attest unsigned developer IPA',checkpoint)
        self.assertIn('name: ios-unsigned-checkpoint',checkpoint)
        self.assertIn('if-no-files-found: error',checkpoint)
        self.assertIn('cp -f pleazyng-ios-unsigned.ipa "$GITHUB_WORKSPACE/"',checkpoint)

    def test_es256_token_signature_verified_with_openssl_and_key_removed(self):
        import base64, io, json, os, subprocess
        with tempfile.TemporaryDirectory() as temporary:
            stage = Path(temporary)
            key = subprocess.run(['openssl', 'genpkey', '-algorithm', 'EC', '-pkeyopt', 'ec_paramgen_curve:P-256'],
                                 check=True, capture_output=True).stdout
            with patch.dict(os.environ, {'APPLE_API_KEY_ID':'FIXTURE123',
                    'APPLE_API_ISSUER_ID':'12345678-1234-1234-1234-123456789012',
                    'APPLE_API_PRIVATE_KEY':key.decode()}), contextlib.redirect_stdout(io.StringIO()) as output:
                token = archive_helper._apple_api_token(stage)
            self.assertFalse((stage/'api-key.p8').exists())
            self.assertIn('::add-mask::'+token, output.getvalue())
            header, payload, raw = token.split('.')
            decode = lambda data: base64.urlsafe_b64decode(data + '='*(-len(data)%4))
            self.assertEqual(json.loads(decode(header))['alg'], 'ES256')
            claims = json.loads(decode(payload))
            self.assertEqual(claims['aud'], 'appstoreconnect-v1')
            self.assertLessEqual(claims['exp']-claims['iat'],1200)
            signature = decode(raw)
            self.assertEqual(len(signature),64)
            def integer(value):
                value = value.lstrip(b'\0') or b'\0'
                if value[0]&0x80: value=b'\0'+value
                return b'\x02'+bytes([len(value)])+value
            pair = integer(signature[:32])+integer(signature[32:])
            (stage/'signature.der').write_bytes(b'\x30'+bytes([len(pair)])+pair)
            (stage/'message').write_text(header+'.'+payload)
            public = subprocess.run(['openssl','pkey','-pubout'], input=key, capture_output=True, check=True).stdout
            (stage/'public.pem').write_bytes(public)
            result = subprocess.run(['openssl','dgst','-sha256','-verify',str(stage/'public.pem'),
                '-signature',str(stage/'signature.der'),str(stage/'message')], capture_output=True)
            self.assertEqual(result.returncode,0,result.stderr)

    def test_prepare_does_not_export_invalid_profile_or_host(self):
        import os, plistlib
        from contextlib import contextmanager
        @contextmanager
        def identity(report):
            with tempfile.TemporaryDirectory() as temporary:
                yield Path(temporary), CERT, 'fingerprint', TEAM, Path('/tmp/fixture-keychain')
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {'GITHUB_ENV': str(Path(temporary)/'env')}), \
                patch.object(archive_helper, 'signing_identity', identity), \
                patch.object(archive_helper, 'decode_secret', return_value=b'host-profile'), \
                patch.object(archive_helper, 'run', return_value=plistlib.dumps({'fixture':True})), \
                patch.object(archive_helper, 'validate_profile', side_effect=ValueError('Wrong host')):
            with self.assertRaisesRegex(ValueError,'Wrong host'): archive_helper.verify_ios_profile()
            self.assertFalse((Path(temporary)/'env').exists())


if __name__ == '__main__':
    unittest.main()
