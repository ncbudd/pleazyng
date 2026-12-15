from pathlib import Path
import hashlib
import json
import shutil
import tempfile
import unittest

from macos_architecture_packages import applications, prepare, archive
from test_thin_macos_app import universal, image


class ArchitectureDistributionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / 'Release'
        executable = self.root / 'Pleazyng.app/Contents/MacOS/Pleazyng'
        executable.parent.mkdir(parents=True)
        executable.write_bytes(universal())
        library = self.root / 'Pleazyng.app/Contents/Frameworks/libplezy_luajit.dylib'
        library.parent.mkdir(parents=True)
        library.write_bytes(universal())
        receipt = self.root / 'Pleazyng.app/Contents/Resources/playback-notices/luajit-runtime.json'
        receipt.parent.mkdir(parents=True)
        receipt.write_text(json.dumps({'embeddedLibrarySha256': hashlib.sha256(universal()).hexdigest()}))
        receipt.chmod(0o444)
        self.reports = Path(self.temp.name) / 'reports'

    def test_all_variants_keep_universal_and_are_in_notarization_input(self):
        prepare(self.root, self.reports)
        self.assertEqual([a for a, _ in applications(self.root)], ['universal', 'arm64', 'x86_64'])
        captures = []
        def run(command, *, check):
            if command[1] == '-c':
                staged = Path(command[-2])
                captures.extend(a for a, _ in applications(staged))
            else:
                shutil.copytree(command[1], command[2], symlinks=True)
        archive(self.root, Path(self.temp.name) / 'notarization.zip', run=run)
        self.assertEqual(captures, ['universal', 'arm64', 'x86_64'])
        self.assertEqual((self.root / 'Pleazyng.app/Contents/MacOS/Pleazyng').read_bytes(), universal())
        original = hashlib.sha256(universal()).hexdigest()
        for arch in ('arm64', 'x86_64'):
            app = self.root / 'architectures' / arch / 'Pleazyng.app'
            receipt = json.loads((app / 'Contents/Resources/playback-notices/luajit-runtime.json').read_text())
            self.assertEqual(receipt['buildEmbeddedLibrarySha256'], original)
            self.assertEqual(receipt['embeddedLibrarySha256'], hashlib.sha256(
                (app / 'Contents/Frameworks/libplezy_luajit.dylib').read_bytes()).hexdigest())
            self.assertEqual(receipt['signatureStage'], 'architecture selection before signing')
        self.assertEqual(json.loads((self.root / 'Pleazyng.app/Contents/Resources/playback-notices/luajit-runtime.json').read_text()),
                         {'embeddedLibrarySha256': original})

    def test_failed_slice_does_not_publish_partial_variants(self):
        helper = self.root / 'Pleazyng.app/Contents/MacOS/Helper'
        helper.write_bytes(image(0x100000c))
        with self.assertRaisesRegex(ValueError, 'Missing or ambiguous'):
            prepare(self.root, self.reports)
        self.assertFalse((self.root / 'architectures').exists())
        self.assertEqual([a for a, _ in applications(self.root)], ['universal'])

    def test_modern_delivery_cannot_accept_universal_only_recovery(self):
        with self.assertRaisesRegex(ValueError, 'requires universal, ARM64 and Intel'):
            applications(self.root, require_architectures=True)
        with self.assertRaisesRegex(ValueError, 'requires universal, ARM64 and Intel'):
            archive(self.root, Path(self.temp.name) / 'notarization.zip', require_architectures=True,
                    run=lambda *args, **kwargs: self.fail('Incomplete modern app set was archived'))

    def test_incomplete_or_linked_recovered_architectures_are_rejected(self):
        (self.root / 'architectures/arm64/Pleazyng.app').mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, 'both ARM64 and Intel'):
            applications(self.root)
        (self.root / 'architectures/x86_64').symlink_to(self.root / 'architectures/arm64')
        with self.assertRaisesRegex(ValueError, 'Missing real'):
            applications(self.root)


if __name__ == '__main__':
    unittest.main()
