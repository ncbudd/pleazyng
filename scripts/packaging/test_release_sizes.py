import json
from pathlib import Path
import tempfile
import unittest
import zipfile

from release_sizes import measure_release, policy_for, POLICY_PATH


class ReleaseSizePolicyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.policy = json.loads(POLICY_PATH.read_text())

    def archive(self, name, contents):
        path = self.root / name
        with zipfile.ZipFile(path, 'w') as output:
            for member, data in contents.items():
                output.writestr(member, data)
        return path

    def test_arm_package_rejects_other_architectures(self):
        path = self.archive('pleazyng-android-arm64-v8a.apk', {'lib/x86_64/libapp.so': b'x'})
        reports, errors = measure_release([path])
        self.assertEqual(reports[0]['profile'], 'android-arm64')
        self.assertTrue(any('ABI set differs' in error for error in errors))

    def test_malformed_install_package_fails_closed(self):
        path = self.archive('pleazyng-android-arm64-v8a.apk', {'../a': b'bad'})
        with self.assertRaisesRegex(ValueError, 'Unsafe'):
            measure_release([path])

    def test_source_distribution_is_distinct_from_installed_runtime(self):
        path = self.archive('pleazyng-tizen-arm-native-sources.tar.gz', {'build/test.a': b'build input'})
        reports, errors = measure_release([path])
        self.assertEqual(errors, [])
        self.assertIsNone(reports[0]['runtime_payload_bytes'])
        self.assertEqual(reports[0]['distribution_kind'], 'source')

    def test_handoff_cannot_grow_back_into_an_installer_source_bundle(self):
        path = self.archive('pleazyng-tizen-arm-tester-handoff.zip', {'payload': bytes(3*1024**2)})
        reports, errors = measure_release([path])
        self.assertTrue(any('ceiling' in error for error in errors))
        self.assertEqual(reports[0]['distribution_kind'], 'handoff')

    def test_new_harmony_and_vega_profiles_have_explicit_unknown_baselines(self):
        for name in ('pleazyng.hap', 'pleazyng.vpk'):
            selected = policy_for(name, self.policy)
            self.assertEqual(selected['kind'], 'runtime')
            self.assertNotIn('baseline_archive_bytes', selected)
            self.assertGreater(selected['maximum_archive_bytes'], 0)
            self.assertIn('not_a_size_estimate', selected['ceiling_basis'])

    def test_checked_in_ceiling_is_a_measured_format_specific_comparison(self):
        selected = policy_for('pleazyng-ios-unsigned.ipa', self.policy)
        self.assertEqual(selected['baseline_archive_bytes'], 182328359)
        self.assertEqual(selected['maximum_archive_bytes'], 191444777)
        self.assertNotEqual(policy_for('pleazyng-ios-appstore.ipa', self.policy)['ceiling_basis'], selected['ceiling_basis'])

    def test_ratchet_compares_qualified_receipt_and_detects_payload_growth(self):
        small = self.archive('app.apk', {'assets/data': b'x'})
        original, _ = measure_release([small])
        baseline = {'schema_version': 2, 'package_sizes': original}
        self.archive('app.apk', {'assets/data': bytes(2*1024**2)})
        _, errors = measure_release([small], baseline=baseline)
        self.assertTrue(any('grew' in error for error in errors))
        baseline['package_sizes'][0]['profile'] = 'other'
        with self.assertRaisesRegex(ValueError, 'same profile'):
            measure_release([small], baseline=baseline)


if __name__ == '__main__':
    unittest.main()
