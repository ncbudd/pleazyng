"""Exercise TV native cache hits and rejected corruption without a cross-compiler."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('tv_native_build', HERE / 'build.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


def audio_receipt(target):
    return {"patches": [f"pleazyng_{target}_audio_resume"], "audioResumeSourceKey": build.audio_resume_key(target)}


class TVNativeCacheTests(unittest.TestCase):
    def test_compiled_output_is_reused_until_its_digest_changes(self):
        names = (build.LIBRARY, 'TV-MPV-LICENSES.txt', 'tv-mpv-build.json')
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            def compile_bundle(target, arch, out, ndk):
                out.mkdir()
                for name in names:
                    contents = json.dumps({**audio_receipt(target), 'steamHevcHdrAbi': 1, 'hdrVideoAbi': 1, 'motionCompensationAbi': 1, 'dvCompositionAbi': 1, 'motionSourceKey': build.motion_source_key()}).encode() if name == 'tv-mpv-build.json' else name.encode()
                    (out / name).write_bytes(contents)
            with (patch.dict(os.environ, PLEAZYNG_TV_MPV_CACHE=str(root / 'cache')),
                  patch.object(build, 'compile_bundle', side_effect=compile_bundle) as compile):
                for version in (1, 2):
                    build.build('tizen', 'armv7l', root / str(version))
                compile.assert_called_once()
                self.assertEqual((root / '2' / build.LIBRARY).read_bytes(), build.LIBRARY.encode())
                (root / 'cache/tizen/armv7l' / build.LIBRARY).write_bytes(b'damaged')
                build.build('tizen', 'armv7l', root / '3')
                self.assertEqual(compile.call_count, 2)

    def test_missing_or_outdated_audio_patch_invalidates_valid_cache_on_both_tvs(self):
        for tv in ('webos', 'tizen'):
            with self.subTest(tv=tv), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                record = {
                    'motionSourceKey': build.motion_source_key(), 'motionCompensationAbi': 1,
                    'dvCompositionAbi': 1, 'steamHevcHdrAbi': 1, 'hdrVideoAbi': 1,
                }

                def compile_bundle(target, arch, out, ndk):
                    out.mkdir()
                    (out / build.LIBRARY).write_bytes(b'library')
                    (out / 'TV-MPV-LICENSES.txt').write_bytes(b'notices')
                    (out / 'tv-mpv-build.json').write_text(json.dumps(record))

                with (patch.dict(os.environ, PLEAZYNG_TV_MPV_CACHE=str(root / 'cache')),
                      patch.object(build, 'compile_bundle', side_effect=compile_bundle) as compile):
                    # Each compile stages a bundle with good checksums for the next lookup.
                    build.build(tv, 'armv7l', root / 'old')
                    record.update(audio_receipt(tv), audioResumeSourceKey='old')
                    build.build(tv, 'armv7l', root / 'changed')
                    record.update(audio_receipt(tv), patches=[])
                    build.build(tv, 'armv7l', root / 'unapplied')
                    record.update(audio_receipt(tv))
                    build.build(tv, 'armv7l', root / 'current')
                    self.assertEqual(compile.call_count, 4)
                    build.build(tv, 'armv7l', root / 'reused')
                    self.assertEqual(compile.call_count, 4)

    def test_checksum_valid_engine_without_hdr_video_abi_is_rebuilt(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cache = root / 'cache/tizen/armv7l'
            cache.mkdir(parents=True)
            (cache / build.LIBRARY).write_bytes(b'older engine')
            (cache / 'TV-MPV-LICENSES.txt').write_bytes(b'license')
            (cache / 'tv-mpv-build.json').write_text(json.dumps({
                **audio_receipt('tizen'), 'steamHevcHdrAbi': 1, 'motionCompensationAbi': 1, 'dvCompositionAbi': 1,
                'motionSourceKey': build.motion_source_key(),
            }))
            (cache / 'checksums.json').write_text(json.dumps({
                name: hashlib.sha256((cache / name).read_bytes()).hexdigest()
                for name in (build.LIBRARY, 'TV-MPV-LICENSES.txt', 'tv-mpv-build.json')
            }))

            def compile_bundle(target, arch, out, ndk):
                out.mkdir()
                (out / build.LIBRARY).write_bytes(b'native HDR engine')
                (out / 'TV-MPV-LICENSES.txt').write_bytes(b'license')
                (out / 'tv-mpv-build.json').write_text(json.dumps({
                    **audio_receipt(target), 'steamHevcHdrAbi': 1, 'hdrVideoAbi': 1, 'motionCompensationAbi': 1, 'dvCompositionAbi': 1,
                    'motionSourceKey': build.motion_source_key(),
                }))

            with (patch.dict(os.environ, PLEAZYNG_TV_MPV_CACHE=str(root / 'cache')),
                  patch.object(build, 'compile_bundle', side_effect=compile_bundle) as compile):
                build.build('tizen', 'armv7l', root / 'out')
                compile.assert_called_once()
                self.assertEqual((root / 'out' / build.LIBRARY).read_bytes(), b'native HDR engine')

    def test_prefetch_reuses_only_checksum_pinned_bytes(self):
        if __package__:
            from . import sources
        else:
            import sources
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            shared = root / 'scripts/shared'
            shared.mkdir(parents=True)
            staged = root / 'stage'
            staged.mkdir()
            content = b'locked source'
            digest = hashlib.sha256(content).hexdigest()
            (shared / '_sources.sha256').write_text(f'{digest}  https://example.org/library.tar.gz\n')
            (shared / '_helpers.sh').write_text('download() {\n  local url="$1" dest="$2"; shift 2\n}\n')
            (staged / digest).write_bytes(content)
            with patch.object(sources.subprocess, 'run', side_effect=AssertionError('unexpected network')):
                sources.prefetch(root, 'tizen', staged)
            self.assertIn('verify_source "$url" "$dest"', (shared / '_helpers.sh').read_text())


if __name__ == '__main__':
    unittest.main()
