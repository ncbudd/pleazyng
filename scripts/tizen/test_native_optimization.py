"""Exercise target-tool stripping and native receipt updates on real ELF code."""
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import unittest

import package


@unittest.skipUnless(platform.machine().lower() in {'x86_64', 'amd64'} and
                     all(shutil.which(name) for name in ('cc', 'strip', 'objcopy')),
                     'requires a native x64 compiler and binutils')
class NativeOptimizationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.library = self.root / 'fixture_libretro.so'
        source = self.root / 'fixture.c'
        source.write_text('int preserved_core_api(void) { return 42; }\n')
        subprocess.run(['cc', '-g', '-O0', '-shared', '-fPIC', source, '-o', self.library], check=True)
        cache = self.root / 'torrent-build/CMakeCache.txt'
        cache.parent.mkdir()
        cache.write_text('CMAKE_STRIP:FILEPATH=' + shutil.which('strip') + '\n'
                         'CMAKE_OBJCOPY:FILEPATH=' + shutil.which('objcopy') + '\n')
        self.manifest = self.root / 'romm-notices/romm-cores.json'
        self.manifest.parent.mkdir()
        self.manifest.write_text(json.dumps({'cores': [{'library': self.library.name,
                                                       'sha256': package.sha256(self.library)}]}))

    def test_target_strip_preserves_callable_code_and_refreshes_core_identity(self):
        before = package.sha256(self.library)
        result = package.strip_native_outputs(self.root, [self.library.name], 'x64')
        record = result['files'][0]
        self.assertTrue(record['changed'])
        self.assertGreater(record['inputBytes'], record['bytes'])
        self.assertTrue((self.root / 'symbols' / record['debugPath']).is_file())
        receipt = json.loads(self.manifest.read_text())['cores'][0]
        self.assertEqual(before, receipt['prePackagingSha256'])
        self.assertEqual(package.sha256(self.library), receipt['sha256'])
        subprocess.run([sys.executable, '-c', 'import ctypes,sys; '
                        'assert ctypes.CDLL(sys.argv[1]).preserved_core_api() == 42', str(self.library)], check=True)
        self.assertFalse(result['physicalDeviceQualified'])
        self.assertEqual(result, json.loads((self.root / 'native-symbols.json').read_text()))

    def test_missing_target_binutils_fails_without_modifying_runtime(self):
        before = self.library.read_bytes()
        (self.root / 'torrent-build/CMakeCache.txt').write_text('CMAKE_STRIP:FILEPATH=/missing/strip\n')
        with self.assertRaises(ValueError):
            package.strip_native_outputs(self.root, [self.library.name], 'x64')
        self.assertEqual(before, self.library.read_bytes())

    def test_changed_core_fails_before_strip_or_receipt_changes(self):
        receipt = self.manifest.read_bytes()
        with self.library.open('ab') as stream:
            stream.write(b'changed input')
        before = self.library.read_bytes()
        with self.assertRaisesRegex(ValueError, 'pre-strip build receipt'):
            package.strip_native_outputs(self.root, [self.library.name], 'x64')
        self.assertEqual(before, self.library.read_bytes())
        self.assertEqual(receipt, self.manifest.read_bytes())


if __name__ == '__main__':
    unittest.main()
