"""Reject stale, corrupted, incomplete, or host-architecture SDK payloads."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import zipfile
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[2] / 'scripts/motion/prepare_android_samsung_litert_runtime.py'
SPEC = importlib.util.spec_from_file_location('samsung_runtime', SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)
PINS, REQUIRED, cache_valid = MODULE.PINS, MODULE.REQUIRED, MODULE.cache_valid
import_published_runtime = MODULE.import_published_runtime
SDK_URL = MODULE.SDK_URL


class SamsungPackageTest(unittest.TestCase):
    def test_sdk_url_uses_published_versioned_resource(self):
        self.assertEqual(
            SDK_URL,
            'https://soc-developer.semiconductor.samsung.com/api/v1/resource/download-file/1.2.0/ai-litecore-ubuntu2404-v1.2.0.tar.gz',
        )

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.elf = b'\x7fELF\x02\x01' + b'\x00' * 12 + b'\xb7\x00' + b'payload'
        for name in REQUIRED:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(self.elf if name.endswith('.so') else b'original licensing')
        self.receipt = {'inputs': PINS.copy(), 'files': {
            name: hashlib.sha256((self.root / name).read_bytes()).hexdigest() for name in REQUIRED}}
        self.save()

    def save(self):
        (self.root / 'source.json').write_text(json.dumps(self.receipt))

    def test_complete_pinned_payload_is_reused(self):
        self.assertTrue(cache_valid(self.root))

    def test_modified_provider_is_rebuilt(self):
        (self.root / REQUIRED[0]).write_bytes(b'corrupt')
        self.assertFalse(cache_valid(self.root))

    def test_changed_sdk_pin_is_rebuilt(self):
        self.receipt['inputs']['sdkSha256'] = '0' * 64
        self.save()
        self.assertFalse(cache_valid(self.root))

    def test_missing_dispatch_provider_is_rebuilt(self):
        del self.receipt['files'][REQUIRED[1]]
        self.save()
        self.assertFalse(cache_valid(self.root))

    def test_host_binary_cannot_satisfy_android_receipt(self):
        binary = self.elf[:18] + b'\x3e\x00' + self.elf[20:]
        (self.root / REQUIRED[0]).write_bytes(binary)
        self.receipt['files'][REQUIRED[0]] = hashlib.sha256(binary).hexdigest()
        self.save()
        self.assertFalse(cache_valid(self.root))

    def test_receipt_cannot_read_outside_output(self):
        self.receipt['files']['../outside'] = '0' * 64
        self.save()
        self.assertFalse(cache_valid(self.root))

    def test_published_bundle_reads_native_libraries_from_lib_tree(self):
        archive = self.root / 'published.aab'
        with zipfile.ZipFile(archive, 'w') as package:
            package.writestr('base/assets/litert/samsung/source.json', json.dumps(self.receipt))
            for name in REQUIRED:
                member = ('base/lib/' + name if name in REQUIRED[:2]
                          else 'base/assets/litert/samsung/' + name)
                data = (self.root / name).read_bytes()
                if name in REQUIRED[:2]:
                    # Play release processing strips symbols from JNI libraries.
                    data += b'packaged-release-library'
                package.writestr(member, data)
        imported = self.root / 'imported'
        with patch.object(MODULE, 'RUNTIME_AAB_SHA256', MODULE.sha256(archive)):
            import_published_runtime(imported, archive)
        self.assertTrue(cache_valid(imported))
        receipt = json.loads((imported / 'source.json').read_text())
        self.assertEqual(receipt['sourceFiles'], self.receipt['files'])
        self.assertNotEqual(receipt['files'][REQUIRED[0]], receipt['sourceFiles'][REQUIRED[0]])

    def test_published_bundle_rejects_changed_litecore_asset(self):
        archive = self.root / 'published.aab'
        with zipfile.ZipFile(archive, 'w') as package:
            package.writestr('base/assets/litert/samsung/source.json', json.dumps(self.receipt))
            for name in REQUIRED:
                member = ('base/lib/' + name if name in REQUIRED[:2]
                          else 'base/assets/litert/samsung/' + name)
                data = (self.root / name).read_bytes()
                if name == REQUIRED[2]:
                    data = b'changed licensing asset'
                package.writestr(member, data)
        with patch.object(MODULE, 'RUNTIME_AAB_SHA256', MODULE.sha256(archive)):
            with self.assertRaisesRegex(ValueError, 'file checksum mismatch'):
                import_published_runtime(self.root / 'imported', archive)


if __name__ == '__main__':
    unittest.main()
