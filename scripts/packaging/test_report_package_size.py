import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
import zipfile

import report_package_size as sizes


class PackageSizeTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)

    def zip(self, entries, name='app.apk'):
        path = self.root / name
        with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            for key, content in entries.items():
                archive.writestr(key, content)
        return path

    def test_android_bundle_separates_upload_symbols_from_runtime(self):
        path = self.zip({'base/lib/arm64-v8a/libapp.so': b'a' * 100,
                         'BUNDLE-METADATA/com.android.tools.build.debugsymbols/arm64-v8a/libapp.so.sym': b'b' * 500,
                         'base/assets/name.txt': b'c' * 50}, 'app.aab')
        report = sizes.measure(path, profile='android-play', expected_abis=['arm64-v8a'])
        self.assertEqual(report['archive_bytes'], path.stat().st_size)
        self.assertEqual(report['runtime_payload_bytes'], 150)
        self.assertEqual(report['upload_metadata_bytes'], 500)
        self.assertEqual(report['violations'], [])

    def test_compatible_abis_and_no_developer_inputs_are_enforced(self):
        path = self.zip({'lib/armeabi-v7a/libapp.so': b'app',
                         'assets/litert/samsung/litecore/lib/arm64-v8a/libvendor.so': b'npu',
                         'lib/libtorrent.a': b'build only'})
        report = sizes.measure(path, expected_abis=['armeabi-v7a'])
        self.assertEqual(report['abis'], ['armeabi-v7a'])
        self.assertTrue(any('Samsung runtime' in error for error in report['violations']))
        self.assertTrue(any('build-only' in error for error in report['violations']))

    def test_samsung_final_packages_verify_mixed_raw_and_packed_libraries(self):
        for prefix, suffix in (('', '.apk'), ('base/', '.aab')):
            with self.subTest(suffix=suffix):
                root = prefix + 'assets/litert/samsung/'
                folder = root + 'litecore/lib/arm64-v8a/'
                data = b'packed'
                digest = hashlib.sha256(data).hexdigest()
                pack = folder + 'large.so.xz'
                small = folder + 'small.so'
                index = folder + 'packed.json'
                entries = {
                    root + 'SHA256SUMS': ''.join(f'{digest}  ./litecore/lib/arm64-v8a/{n}.so\n'
                                                  for n in ('large', 'small')).encode(),
                    small: b'raw', pack: data,
                    index: json.dumps({'large.so': {'sha256': digest, 'bytes': 1000,
                                                    'packedBytes': len(data)}}).encode(),
                }
                self.assertEqual(sizes.measure(self.zip(entries, 'app' + suffix))['violations'], [])
                for invalid in ({**entries, pack: b'broken'}, {**entries, folder + 'large.so': b'raw'},
                                *(dict((k, v) for k, v in entries.items() if k != omit)
                                  for omit in (small, pack, index))):
                    with self.assertRaisesRegex(ValueError, 'LiteCore'):
                        sizes.measure(self.zip(invalid, 'app' + suffix))

    def test_unexpected_android_abi_is_counted_without_counting_source_fixtures(self):
        for prefix, suffix in (('', '.apk'), ('base/', '.aab')):
            with self.subTest(suffix=suffix):
                entries = {prefix + 'lib/arm64-v8a/libapp.so': b'app',
                           prefix + 'lib/x86/libapp.so': b'unexpected native code',
                           prefix + 'assets/romm-notices/shared/source/lib/mips/example.so': b'source fixture'}
                report = sizes.measure(self.zip(entries, 'app' + suffix), expected_abis=['arm64-v8a'])
                self.assertEqual(report['abis'], ['arm64-v8a', 'x86'])
                self.assertTrue(any('ABI set differs' in error for error in report['violations']))
                self.assertTrue(any('Unsupported Android native ABI' in error for error in report['violations']))

    def test_duplicate_sources_use_sha_not_name_or_size(self):
        payload = b'x' * 65536
        path = self.zip({'assets/romm-notices/arm64-v8a/core.tar.xz': payload,
                         'assets/romm-notices/x86_64/core.tar.xz': payload,
                         'assets/romm-notices/shared/other.tar.xz': b'y' * len(payload)})
        report = sizes.measure(path)
        self.assertEqual(len(report['duplicates']), 1)
        self.assertEqual(report['duplicates'][0]['redundant_bytes'], len(payload))
        self.assertEqual(len(report['duplicates'][0]['paths']), 2)
        self.assertIn('duplicate bundled source', report['violations'][0])

    def test_apple_spatial_audio_notice_only_allows_the_two_bundle_paths(self):
        notice = (Path(__file__).resolve().parents[2] / 'assets/licenses/SpatialAudioBridge.txt').read_bytes()
        app = 'Payload/Pleazyng.app/'
        pair = {
            app + 'Frameworks/App.framework/flutter_assets/assets/licenses/SpatialAudioBridge.txt': notice,
            app + 'MPVKit__MPVKit.bundle/licenses/spatialaudiobridge/Sources/SpatialAudioBridge/Resources/ThirdPartyNotices.txt': notice,
        }
        report = sizes.measure(self.zip(pair, 'app.ipa'))
        self.assertEqual(report['violations'], [])
        self.assertEqual(len(report['duplicates']), 1)
        tvos = {key.replace(app, 'Payload/Runner.app/'): notice for key in pair}
        self.assertEqual(sizes.measure(self.zip(tvos, 'tvos.ipa'))['violations'], [])
        mixed = {next(iter(pair)): notice, list(tvos)[1]: notice}
        self.assertTrue(sizes.measure(self.zip(mixed, 'mixed.ipa'))['violations'])
        self.assertTrue(sizes.measure(self.zip(tvos, 'wrong.apk'))['violations'])
        pair[app + 'extra/licenses/ThirdPartyNotices.txt'] = notice
        report = sizes.measure(self.zip(pair, 'extra.ipa'))
        self.assertTrue(any('duplicate bundled source' in error for error in report['violations']))

    def test_macos_spatial_audio_notice_pair_requires_app_layout(self):
        app = self.root / 'Pleazyng.app'
        notice = (Path(__file__).resolve().parents[2] / 'assets/licenses/SpatialAudioBridge.txt').read_bytes()
        for relative in (
            'Contents/Frameworks/App.framework/Versions/A/Resources/flutter_assets/assets/licenses/SpatialAudioBridge.txt',
            'Contents/Resources/MPVKit__MPVKit.bundle/Contents/Resources/licenses/spatialaudiobridge/'
            'Sources/SpatialAudioBridge/Resources/ThirdPartyNotices.txt',
        ):
            target = app / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(notice)
        self.assertFalse(sizes.measure(app)['violations'])
        (target.parent / 'extra.txt').write_bytes(notice)
        self.assertTrue(sizes.measure(app)['violations'])

    def test_identical_qairt_notice_pair_is_retained_without_failing_package(self):
        notice = b'Qualcomm required notice text\n' * 3000
        report = sizes.measure(self.zip({
            'assets/licenses/qairt/NOTICE.txt': notice,
            'assets/licenses/qairt/QNN_NOTICE.txt': notice,
        }))
        self.assertEqual(report['violations'], [])
        self.assertEqual(len(report['duplicates']), 1)
        self.assertEqual(report['duplicates'][0]['paths'], [
            'assets/licenses/qairt/NOTICE.txt',
            'assets/licenses/qairt/QNN_NOTICE.txt',
        ])

    def test_qairt_notice_exception_rejects_an_additional_duplicate(self):
        notice = b'Qualcomm required notice text\n' * 3000
        report = sizes.measure(self.zip({
            'assets/licenses/qairt/NOTICE.txt': notice,
            'assets/licenses/qairt/QNN_NOTICE.txt': notice,
            'assets/licenses/qairt/OTHER_NOTICE.txt': notice,
        }))
        self.assertTrue(any('duplicate bundled source' in error for error in report['violations']))

    def test_directory_hardlinks_count_once_and_directory_symlinks_are_not_followed(self):
        app = self.root / 'runtime'
        app.mkdir()
        (app / 'lib').mkdir()
        (app / 'lib/a.so').write_bytes(b'a' * 100)
        os.link(app / 'lib/a.so', app / 'lib/b.so')
        outside = self.root / 'outside'
        outside.mkdir()
        (outside / 'private').write_bytes(b'not an app entry')
        (app / 'external').symlink_to(outside, target_is_directory=True)
        report = sizes.measure(app)
        self.assertEqual(report['runtime_payload_bytes'], 100 + (app / 'external').lstat().st_size)
        self.assertEqual(report['entry_count'], 3)
        self.assertFalse(any('private' in row['path'] for row in report['largest_files']))

    def test_tar_and_ipk_report_runtime_without_unpacking(self):
        archive = io.BytesIO()
        with tarfile.open(fileobj=archive, mode='w:gz') as tar:
            info = tarfile.TarInfo('usr/palm/applications/app/lib/library.so')
            info.size = 123
            tar.addfile(info, io.BytesIO(b'x' * 123))
            link = tarfile.TarInfo('usr/palm/applications/app/lib/alias.so')
            link.type = tarfile.LNKTYPE
            link.linkname = info.name
            tar.addfile(link)
        payload = archive.getvalue()
        path = self.root / 'app.ipk'
        header = f"{'data.tar.gz/':<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(payload):<10}`\n".encode()
        path.write_bytes(b'!<arch>\n' + header + payload + (b'\n' if len(payload) % 2 else b''))
        report = sizes.measure(path)
        self.assertEqual(report['runtime_payload_bytes'], 123)
        self.assertEqual(report['representation'], 'ar_data_tar')
        self.assertEqual(report['entry_count'], 2)

    def test_path_traversal_duplicate_paths_and_bombs_fail(self):
        with self.assertRaisesRegex(ValueError, 'Unsafe'):
            sizes.measure(self.zip({'../outside': b'x'}))
        path = self.root / 'duplicates.zip'
        with zipfile.ZipFile(path, 'w') as archive:
            archive.writestr('a', b'a')
            archive.writestr('./a', b'b')
        with self.assertRaisesRegex(ValueError, 'Duplicate package paths'):
            sizes.measure(path)
        old = sizes.MAX_PAYLOAD
        try:
            sizes.MAX_PAYLOAD = 5
            with self.assertRaisesRegex(ValueError, 'bounds'):
                sizes.measure(self.zip({'assets/romm-notices/a': b'x' * 10}))
        finally:
            sizes.MAX_PAYLOAD = old

    def test_comparisons_require_matching_profile_and_representation(self):
        report = {'schema_version': 1, 'representation': 'zip', 'profile': 'android-arm64',
                  'archive_bytes': 10_000_000, 'runtime_payload_bytes': 20_000_000}
        self.assertEqual(sizes.compare(report, report), [])
        self.assertEqual(len(sizes.compare(dict(report, archive_bytes=12_000_000), report)), 1)
        with self.assertRaisesRegex(ValueError, 'same profile'):
            sizes.compare(dict(report, profile='android-play'), report)
        with self.assertRaisesRegex(ValueError, 'same profile'):
            sizes.compare(dict(report, representation='tar'), report)

    def test_malformed_known_archive_never_bypasses_payload_or_abi_policy(self):
        for suffix in ('.apk', '.aab', '.ipa', '.tpk', '.zip', '.hap', '.nupkg'):
            path = self.root / ('broken' + suffix)
            path.write_bytes(b'not a ZIP archive')
            with self.assertRaisesRegex(ValueError, 'malformed'):
                sizes.measure(path, expected_abis=['arm64-v8a'])

    def test_unknown_archive_format_keeps_payload_unknown(self):
        path = self.root / 'app.dmg'
        path.write_bytes(b'disk image')
        report = sizes.measure(path)
        self.assertIsNone(report['runtime_payload_bytes'])
        self.assertEqual(report['archive_bytes'], 10)
        self.assertEqual(report['representation'], 'archive_only')

    def test_automotive_policy_checks_the_full_inventory_and_keeps_audio(self):
        audio = ('libmpv.so', 'libplayer.so', 'libavcodec.so', 'libavformat.so',
                 'libavutil.so', 'libswresample.so', 'libffmpegJNI.so')
        entries = {f'base/lib/arm64-v8a/{name}': b'audio' for name in audio}
        entries.update({f'base/assets/{i}.dat': b'larger payload' for i in range(60)})
        path = self.zip(entries, 'automotive.aab')
        self.assertEqual(sizes.measure(path, profile='automotive-play-upload')['violations'], [])
        entries['base/lib/arm64-v8a/libmoonlight.so'] = b'x'
        report = sizes.measure(self.zip(entries, 'automotive.aab'), profile='automotive-play-upload')
        self.assertFalse(any('moonlight' in row['path'] for row in report['largest_files']))
        self.assertTrue(any('excluded native consumer' in error for error in report['violations']))
        del entries['base/lib/arm64-v8a/libmpv.so']
        report = sizes.measure(self.zip(entries, 'automotive.aab'), profile='automotive-play-upload')
        self.assertTrue(any('audio runtime is incomplete' in error for error in report['violations']))

    def test_exact_corresponding_source_paths_are_not_mistaken_for_runtime_sdk_files(self):
        path = self.zip({'tools/dv/sources/reference/build-recipe/input.o': b'source fixture',
                         'data/experimental-dv/sources/test/sample.obj': b'test fixture'})
        report = sizes.measure(path)
        self.assertEqual(report['violations'], [])
        self.assertEqual(report['category_bytes']['source_and_notices'], len(b'source fixturetest fixture'))
        self.assertEqual(report['upload_metadata_bytes'], 0)


if __name__ == '__main__':
    unittest.main()
