import json
from pathlib import Path
import plistlib
import tempfile
from types import SimpleNamespace
import unittest
from finalize_macos_runtime_receipts import rebind_dv


class NativeReceiptTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.app = Path(self.temp.name) / 'Pleazyng.app'
        resources = self.app / 'Contents/Resources'
        resources.mkdir(parents=True)
        (self.app / 'Contents/Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable': 'Pleazyng'}))
        self.path = resources / 'PlezyNGDVRuntime.provenance.json'
        self.slices = [{'architecture': arch, 'runtime_sections_sha256': arch, 'exports': ['api'],
                        'export_tries_sha256':'exports'} for arch in ('arm64','x86_64')]
        self.provenance = {'schema_version': 2, 'configuration':'Release','linkage': {'slices': self.slices}}
        self.path.write_text(json.dumps(self.provenance))

    def abi(self, slices):
        def verify(runtime, consumers, *, release):
            self.assertTrue(release)
            self.assertIn(self.app / 'Contents/MacOS/Pleazyng', consumers)
            return {'slices': slices, 'checked_linked_consumers': ['host']}
        return SimpleNamespace(RUNTIME='PlezyNGDVRuntime', verify_runtime=verify,
                               signing_stable_identity=lambda receipt: receipt['slices'])

    def test_only_verified_subset_replaces_receipt_and_original_lineage_survives(self):
        rebind_dv(self.app, abi=self.abi(self.slices[:1]))
        result = json.loads(self.path.read_text())
        self.assertEqual(result['universal_linkage_before_thinning'], self.provenance['linkage'])
        self.assertEqual(result['linkage']['slices'], self.slices[:1])
        rebind_dv(self.app, abi=self.abi(self.slices[:1]))
        self.assertEqual(json.loads(self.path.read_text()), result)

    def test_modified_runtime_or_unrelated_architecture_never_rewrites_receipt(self):
        original = self.path.read_bytes()
        for rows in ([{**self.slices[0], 'runtime_sections_sha256':'modified'}],
                     [{**self.slices[0], 'architecture':'unknown'}], [], self.slices[:1]*2):
            with self.assertRaisesRegex(ValueError, 'original linked-code identity'):
                rebind_dv(self.app, abi=self.abi(rows))
            self.assertEqual(self.path.read_bytes(), original)

    def test_universal_receipt_remains_unchanged(self):
        original = self.path.read_bytes()
        rebind_dv(self.app, abi=self.abi(self.slices))
        self.assertEqual(self.path.read_bytes(), original)


if __name__ == '__main__':
    unittest.main()
