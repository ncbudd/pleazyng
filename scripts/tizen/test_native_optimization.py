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
        self.library = self.root / 'fixture_native.so'
        source = self.root / 'fixture.c'
        source.write_text('int preserved_native_api(void) { return 42; }\n')
        subprocess.run(['cc', '-g', '-O0', '-shared', '-fPIC', source, '-o', self.library], check=True)
        cache = self.root / 'torrent-build/CMakeCache.txt'
        cache.parent.mkdir()
        cache.write_text('CMAKE_STRIP:FILEPATH=' + shutil.which('strip') + '\n'
                         'CMAKE_OBJCOPY:FILEPATH=' + shutil.which('objcopy') + '\n')

    def test_target_strip_preserves_callable_code_and_records_digests(self):
        before = package.sha256(self.library)
        result = package.strip_native_outputs(self.root, [self.library.name], 'x64')
        record = result['files'][0]
        self.assertTrue(record['changed'])
        self.assertEqual(before, record['inputSha256'])
        self.assertEqual(package.sha256(self.library), record['sha256'])
        self.assertGreater(record['inputBytes'], record['bytes'])
        self.assertTrue((self.root / 'symbols' / record['debugPath']).is_file())
        subprocess.run([sys.executable, '-c', 'import ctypes,sys; '
                        'assert ctypes.CDLL(sys.argv[1]).preserved_native_api() == 42', str(self.library)], check=True)
        self.assertFalse(result['physicalDeviceQualified'])
        self.assertEqual(result, json.loads((self.root / 'native-symbols.json').read_text()))

    def test_missing_target_binutils_fails_without_modifying_runtime(self):
        before = self.library.read_bytes()
        (self.root / 'torrent-build/CMakeCache.txt').write_text('CMAKE_STRIP:FILEPATH=/missing/strip\n')
        with self.assertRaises(ValueError):
            package.strip_native_outputs(self.root, [self.library.name], 'x64')
        self.assertEqual(before, self.library.read_bytes())


if __name__ == '__main__':
    unittest.main()
