import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('subset_icons', Path(__file__).with_name('subset_icons.py'))
icons = importlib.util.module_from_spec(spec)
spec.loader.exec_module(icons)


class TvosIconSubsetTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.assets = self.root / 'flutter_assets'
        self.assets.mkdir()
        self.kernel = self.root / 'actual-tvos.dill'
        self.kernel.write_bytes(b'tvos kernel fixture')
        self.dart, self.finder, self.tool = (self.root / name for name in ('dart', 'const_finder', 'font-subset'))
        for tool in (self.dart, self.finder, self.tool):
            tool.write_bytes(b'tool identity')
        self.manifest = [
            {'family': 'TVIcons', 'fonts': [{'asset': 'tv.ttf'}]},
            {'family': 'MaterialIcons', 'fonts': [{'asset': 'material.ttf'}]},
            {'family': 'ArabicAndCJK', 'fonts': [{'asset': 'reader.ttf'}]},
        ]
        for row in self.manifest:
            (self.assets / row['fonts'][0]['asset']).write_bytes(b'full font data' * 100)
        (self.assets / 'FontManifest.json').write_text(json.dumps(self.manifest))
        self.constants = {'constantInstances': [
            {'fontFamily': 'TVIcons', 'fontPackage': None, 'codePoint': 0xe001},
            {'fontFamily': 'TVIcons', 'fontPackage': None, 'codePoint': 0xe002},
        ], 'nonConstantLocations': []}
        self.commands = []

    def runner(self, command, **options):
        self.commands.append((command, options))
        if str(self.finder) in command:
            return subprocess.CompletedProcess(command, 0, json.dumps(self.constants), '')
        Path(command[1]).write_bytes(b'subset font bytes')
        return subprocess.CompletedProcess(command, 0, '', '')

    def test_real_tvos_kernel_drives_subsets_and_text_fonts_are_unchanged(self):
        reader = (self.assets / 'reader.ttf').read_bytes()
        with patch.object(icons.subprocess, 'run', side_effect=self.runner):
            result = icons.subset(self.kernel, self.assets, self.dart, self.finder, self.tool)
        command, _ = self.commands[0]
        self.assertIn(str(self.kernel), command)
        self.assertIn('_StaticIconProvider', command)
        self.assertEqual(self.commands[1][1]['input'], '57345 57346\n')
        self.assertEqual(self.commands[2][1]['input'], 'optional:32\n')
        self.assertEqual((self.assets / 'reader.ttf').read_bytes(), reader)
        self.assertEqual(len(result['fonts']), 2)
        self.assertGreater(result['raw_bytes_removed'], 0)
        self.assertEqual(result['kernel_sha256'], icons.digest(self.kernel))

    def test_dynamic_and_invalid_icons_do_not_change_any_fonts(self):
        for kind in ('dynamic', 'missing family', 'bad codepoint'):
            with self.subTest(kind=kind):
                original = {path.name: path.read_bytes() for path in self.assets.glob('*.ttf')}
                constants = json.loads(json.dumps(self.constants))
                if kind == 'dynamic':
                    constants['nonConstantLocations'] = [{'line': 3}]
                elif kind == 'missing family':
                    constants['constantInstances'][0]['fontFamily'] = 'Unbundled'
                else:
                    constants['constantInstances'][0]['codePoint'] = -1
                with patch.object(icons.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, json.dumps(constants), '')):
                    with self.assertRaises(ValueError):
                        icons.subset(self.kernel, self.assets, self.dart, self.finder, self.tool)
                self.assertEqual({path.name: path.read_bytes() for path in self.assets.glob('*.ttf')}, original)

    def test_failed_later_subset_keeps_all_original_fonts(self):
        original = {path.name: path.read_bytes() for path in self.assets.glob('*.ttf')}
        def fail_second(command, **options):
            if options.get('input') == 'optional:32\n':
                raise subprocess.CalledProcessError(1, command)
            return self.runner(command, **options)
        with patch.object(icons.subprocess, 'run', side_effect=fail_second):
            with self.assertRaises(subprocess.CalledProcessError):
                icons.subset(self.kernel, self.assets, self.dart, self.finder, self.tool)
        self.assertEqual({path.name: path.read_bytes() for path in self.assets.glob('*.ttf')}, original)

    def test_package_qualified_families_and_system_icons(self):
        result = icons.icon_uses({'constantInstances': [
            {'fontFamily': 'TVIcons', 'fontPackage': 'some_package', 'codePoint': 13},
            {'fontFamily': None, 'fontPackage': None, 'codePoint': 14},
        ], 'nonConstantLocations': []})
        self.assertEqual(result, {'packages/some_package/TVIcons': {13}})

    def test_symlinks_and_parent_paths_are_rejected(self):
        outside = self.root / 'outside.ttf'
        outside.write_bytes(b'font' * 10)
        (self.assets / 'linked.ttf').symlink_to(outside)
        for name in ('../outside.ttf', str(outside), 'linked.ttf', 'bad\\font.ttf'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                icons.safe_asset(self.assets, name)

    def test_tool_resolution_prefers_custom_engine_and_rejects_wrong_kernel_version(self):
        flutter = self.root / 'flutter'
        host = self.root / 'host'
        (flutter / 'bin/cache/dart-sdk').mkdir(parents=True)
        (flutter / 'bin/cache/dart-sdk/version').write_text('3.11.1')
        (host / 'dart-sdk/bin').mkdir(parents=True)
        (host / 'dart-sdk/version').write_text('3.11.1')
        cache = flutter / 'bin/cache/artifacts/engine/darwin-x64'
        cache.mkdir(parents=True)
        (cache / 'const_finder.dart.snapshot').write_bytes(b'finder')
        (cache / 'font-subset').write_bytes(b'font tool')
        dart, finder, subset = icons.resolve_tools(flutter, host)
        self.assertEqual(finder, cache / 'const_finder.dart.snapshot')
        (host / 'dart-sdk/version').write_text('different')
        with self.assertRaisesRegex(ValueError, 'matching the tvOS kernel'):
            icons.resolve_tools(flutter, host)
        (host / 'gen').mkdir()
        (host / 'gen/const_finder.dart.snapshot').write_bytes(b'engine finder')
        (host / 'dart-sdk/bin/dart').write_bytes(b'engine dart')
        with patch.object(icons.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0)):
            dart, finder, subset = icons.resolve_tools(flutter, host)
        self.assertEqual(finder, host / 'gen/const_finder.dart.snapshot')
        self.assertEqual(dart, host / 'dart-sdk/bin/dart')
        (host / 'dart-sdk/version').write_text((flutter / 'bin/cache/dart-sdk/version').read_text())
        with patch.object(icons.subprocess, 'run', side_effect=OSError('wrong host architecture')):
            dart, finder, subset = icons.resolve_tools(flutter, host)
        self.assertEqual(finder, cache / 'const_finder.dart.snapshot')

    def test_xcode_subsets_after_tv_kernel_and_keeps_debug_symbols_external(self):
        script = Path(__file__).with_name('xcode_appletv.sh').read_text()
        release = script[script.index('BuildAppRelease() {'):script.index('\nBuildApp() {')]
        self.assertLess(release.index('--output-dill "$OUTDIR/app.dill"'), release.index('subset_icons.py'))
        self.assertLess(release.index('subset_icons.py'), release.index('--snapshot_kind=app-aot-assembly'))
        self.assertIn('--save-debugging-info="$debug_info_dir/app.tvos-arm64.symbols"', release)
        self.assertIn('--dwarf-stack-traces', release)
        self.assertIn('--resolve-dwarf-paths', release)


if __name__ == '__main__':
    unittest.main()
