"""Corresponding source stays complete while generated/VCS copies are omitted."""
import io
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
import zipfile

import source_archive as sources


class NativeSourceArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.native, self.repository = self.root / 'native', self.root / 'repo'
        self.repository.mkdir()
        subprocess.run(['git', 'init', '-q', self.repository], check=True)
        recipe = self.repository / 'packages/plezy_torrent/src/CMakeLists.txt'
        recipe.parent.mkdir(parents=True)
        recipe.write_text('# actual downstream recipe\n')
        subprocess.run(['git', '-C', self.repository, 'add', '.'], check=True)
        subprocess.run(['git', '-C', self.repository, '-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
                        'commit', '-qm', 'source fixture'], check=True)
        self.source = self.native / 'sources'
        files = {
            'libsmb2/.git/objects/pack/cache': b'VCS storage',
            'libsmb2/lib/smb.c': b'patched SMB implementation',
            'torrent-dependencies/libtorrent-src/src/torrent.cpp': b'full source',
            'torrent-dependencies/libtorrent-src/build/recipe.cmake': b'legitimate source build recipe',
            'torrent-dependencies/libtorrent-build/libtorrent.a': b'link archive',
            'torrent-dependencies/libtorrent-subbuild/download.tar.gz': b'duplicate input archive',
            'torrent-dependencies/unknown-build/retained.c': b'no paired source: keep it',
            'sqlite/sqlite3.c': b'SQLite C source',
            'sqlite/sqlite3.h': b'SQLite header',
            'sqlite/sqlite3ext.h': b'SQLite extension header',
        }
        for relative, content in files.items():
            path = self.source / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content)
        sqlite_zip = self.source / 'sqlite.zip'
        with zipfile.ZipFile(sqlite_zip, 'w') as archive:
            for name in ('sqlite3.c', 'sqlite3.h', 'sqlite3ext.h'):
                archive.write(self.source / 'sqlite' / name, 'sqlite-amalgamation/' + name)
        self.pins = {'sqlite_sha256': sources.digest(sqlite_zip), 'sqlite_url': 'https://sqlite.example/source.zip'}

    def test_complete_sources_and_recipes_without_generated_duplicates(self):
        output = self.root / 'output'
        result = sources.package_native_sources(self.native, output, 'arm', repository=self.repository, pins=self.pins)
        with tarfile.open(output / result['file']) as archive:
            names = set(archive.getnames())
            self.assertIn('sources/libsmb2/lib/smb.c', names)
            self.assertIn('sources/torrent-dependencies/libtorrent-src/build/recipe.cmake', names)
            self.assertIn('sources/torrent-dependencies/unknown-build/retained.c', names)
            self.assertIn('build-recipe/packages/plezy_torrent/src/CMakeLists.txt', names)
            self.assertFalse(any('/.git/' in name or '/libtorrent-build/' in name or '/libtorrent-subbuild/' in name for name in names))
            self.assertNotIn('sources/sqlite.zip', names)
            manifest = json.load(archive.extractfile('native-source-manifest.json'))
            for name, metadata in manifest['files'].items():
                self.assertEqual(metadata['sha256'], __import__('hashlib').sha256(archive.extractfile(name).read()).hexdigest())
        # Normalizing timestamps and gzip headers makes a repeated build stable.
        for path in self.source.rglob('*'):
            if path.is_file():
                os.utime(path, (123, 456))
        repeated = sources.package_native_sources(self.native, output, 'arm', repository=self.repository, pins=self.pins)
        self.assertEqual(result['sha256'], repeated['sha256'])

    def test_source_download_is_kept_when_extracted_bytes_differ(self):
        (self.source / 'sqlite/sqlite3.c').write_bytes(b'changed compilation input')
        output = self.root / 'output'
        result = sources.package_native_sources(self.native, output, 'arm', repository=self.repository, pins=self.pins)
        with tarfile.open(output / result['file']) as archive:
            self.assertIn('sources/sqlite.zip', archive.getnames())

    def test_whisper_input_archive_is_omitted_only_for_a_complete_exact_extraction(self):
        extracted = self.source / 'whisper'
        extracted.mkdir()
        (extracted / 'LICENSE').write_bytes(b'upstream license')
        archive_path = self.source / 'whisper.tar.gz'
        with tarfile.open(archive_path, 'w:gz') as archive:
            archive.add(extracted / 'LICENSE', arcname='package/LICENSE')
        digest = sources.digest(archive_path)
        self.assertTrue(sources._package_archive_is_redundant(archive_path, extracted, digest))
        (extracted / 'LICENSE').write_bytes(b'changed')
        self.assertFalse(sources._package_archive_is_redundant(archive_path, extracted, digest))

    def test_source_link_cannot_escape_archive_tree(self):
        (self.source / 'outside').symlink_to('/etc/passwd')
        with self.assertRaisesRegex(ValueError, 'Unsafe'):
            sources.source_entries(self.source)

    def test_reused_native_bundle_keeps_original_prepared_sources(self):
        prepared = self.root / 'prepared'
        (prepared / '.git').mkdir(parents=True)
        (prepared / '.git/config').write_bytes(b'local metadata')
        (prepared / 'patched.cpp').write_bytes(b'exact prepared runtime source')
        result = sources.package_native_sources(
            self.native, self.native, 'arm', repository=self.repository, pins=self.pins,
            extra_sources=(('steam-prepared', prepared),))
        # A native bundle moved to another builder must not depend on its old
        # preparation cache or substitute newly modified sources into a release.
        __import__('shutil').rmtree(prepared)
        output = self.root / 'release'
        copied = sources.copy_native_sources(self.native, output, 'arm', {'correspondingSource': result})
        self.assertEqual(result, copied)
        with tarfile.open(output / result['file']) as archive:
            self.assertEqual(b'exact prepared runtime source',
                             archive.extractfile('sources/steam-prepared/patched.cpp').read())
            self.assertNotIn('sources/steam-prepared/.git/config', archive.getnames())
        with (self.native / result['file']).open('ab') as archive:
            archive.write(b'tampered')
        with self.assertRaisesRegex(ValueError, 'native build receipt'):
            sources.copy_native_sources(self.native, self.root / 'invalid', 'arm', {'correspondingSource': result})
        self.assertFalse((self.root / 'invalid').exists())


if __name__ == '__main__':
    unittest.main()
