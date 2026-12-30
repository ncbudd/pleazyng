"""Properties that protect the approved logo across native icon formats."""

import json
import math
import sys
import unittest
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from generate_brand_assets import BrandRenderer, CONFIG, ROOT


class BrandAssetsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.config = json.loads(CONFIG.read_text())
        cls.renderer = BrandRenderer(cls.config)

    def test_source_change_requires_explicit_approval(self):
        with self.assertRaisesRegex(ValueError, 'checksum changed'):
            BrandRenderer({**self.config, 'source_sha256': '0' * 64})

    def test_ribbon_cutout_remains_transparent_on_both_surfaces(self):
        for appearance in ('light', 'dark'):
            image = self.renderer.frame((512, 512), 1, appearance=appearance)
            self.assertEqual(image.getpixel((256, 256))[3], 0)
            self.assertEqual(image.getpixel((10, 10))[3], 0)
            self.assertGreater(image.getpixel((100, 200))[3], 240)

    def test_badge_only_on_large_marks(self):
        for appearance in ('dark', 'light'):
            for edge in (16, 32, 48, 64, 128, 256):
                path = ROOT / f'assets/branding/web/favicon-{appearance}-{edge}.png'
                with self.subTest(path=path), Image.open(path) as image:
                    self.assertEqual(image.size, (edge, edge))
                    self.assertLess(image.getpixel((edge // 2, edge // 2))[3], 32)
                    badge = image.crop((round(edge * .73), round(edge * .80),
                                        round(edge * .95), round(edge * .95)))
                    if edge < 48:
                        self.assertLess(badge.getchannel('A').getextrema()[1], 16)
                    else:
                        self.assertGreater(badge.getchannel('A').getextrema()[0], 240)
                        self.assertGreater(badge.getchannel('R').getextrema()[1], 195)
                        self.assertLess(badge.getchannel('R').getextrema()[0], 65)

    def test_tiles_have_transparent_corners_and_contrasting_plates(self):
        for shape in ('square', 'circle'):
            for appearance in ('dark', 'light'):
                tile = self.renderer.sources[f'{shape}_{appearance}']
                self.assertEqual(tile.getpixel((0, 0))[3], 0)
                r, g, b, a = tile.getpixel((512, 512))
                self.assertEqual(a, 255)
                self.assertTrue(min(r, g, b) > 210 if appearance == 'light' else max(r, g, b) < 100)

    def test_all_nine_plates_reach_their_platforms(self):
        plates = {
            'square_dark': 'assets/pleazyng.png',
            'square_light': 'assets/branding/pleazyng-square-light.webp',
            'circle_dark': 'android/app/src/main/res/mipmap-night-xxxhdpi/ic_launcher.png',
            'circle_light': 'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
            'panel_dark': 'assets/branding/pleazyng-panel-dark.webp',
            'panel_light': 'assets/branding/pleazyng-panel-light.webp',
            'web_dark': 'assets/branding/web/app-icon-dark-192.png',
            'web_light': 'assets/branding/web/app-icon-light-192.png',
            'tv_dark': 'webos/meta/icon.png',
        }
        for name, path in plates.items():
            with self.subTest(name=name), Image.open(ROOT / path) as actual:
                source = self.renderer.sources[name]
                expected = source.resize(actual.size, Image.Resampling.LANCZOS)
                self.assertEqual(actual.convert('RGBA').tobytes(), expected.tobytes())
                alpha = actual.convert('RGBA').getchannel('A')
                for x in (0, actual.width - 1):
                    for y in (0, actual.height - 1):
                        self.assertEqual(alpha.getpixel((x, y)), 0)

    def test_apple_backgrounds_use_the_same_palette_as_android(self):
        for platform in ('ios', 'macos'):
            definition = json.loads((ROOT / platform / 'plezy.icon/icon.json').read_text())
            self.assertNotIn('fill', definition)
            fills = {entry.get('appearance', 'light'): entry['value']['solid']
                     for entry in definition['fill-specializations']}
            self.assertEqual(set(fills), {'light', 'dark'})
            for appearance, folder in [('light', 'values'), ('dark', 'values-night')]:
                components = fills[appearance].removeprefix('srgb:').split(',')
                color = '#' + bytes(round(float(v) * 255) for v in components[:3]).hex()
                xml = (ROOT / f'android/app/src/main/res/{folder}/colors.xml').read_text()
                self.assertIn(f'name="ic_launcher_background">{color}</color>', xml.lower())

    def test_monochrome_retains_the_open_compact_ribbon(self):
        image = self.renderer.frame((512, 512), 1, mono=True)
        self.assertEqual(image.getpixel((256, 256))[3], 0)
        self.assertGreater(image.crop((240, 360, 470, 490)).getchannel('A').getextrema()[1], 240)
        visible = [pixel for pixel in image.get_flattened_data() if pixel[3] > 200]
        self.assertGreater(len(visible), 15000)
        self.assertTrue(all(pixel[:3] == (255, 255, 255) for pixel in visible))

    def test_entire_adaptive_mark_stays_inside_safe_circle(self):
        size = 432
        image = self.renderer.frame((size, size), self.renderer.adaptive_fit)
        alpha = image.getchannel('A')
        visible = [(x, y) for y in range(size) for x in range(size) if alpha.getpixel((x, y)) > 16]
        self.assertGreater(len(visible), 1000)
        furthest = max(math.hypot(x - size / 2, y - size / 2) for x, y in visible)
        self.assertLessEqual(furthest, size * (33 / 108))

    def test_every_ios_alternate_is_opaque(self):
        for path in (ROOT / 'ios/Runner/AlternateAppIcons.xcassets').glob('*.appiconset/icon.png'):
            with self.subTest(path=path):
                with Image.open(path) as image:
                    self.assertEqual(image.mode, 'RGB')

    def test_runtime_logos_preserve_every_native_png_pixel_with_smaller_files(self):
        for name in ('assets/pleazyng', 'assets/pleazyng_adaptive_foreground',
                     'assets/branding/pleazyng-monochrome',
                     'assets/branding/pleazyng-wordmark-light',
                     'assets/branding/pleazyng-wordmark-dark'):
            with self.subTest(name=name):
                source, runtime = ROOT / (name + '.png'), ROOT / (name + '.webp')
                with Image.open(source) as original, Image.open(runtime) as encoded:
                    self.assertEqual(encoded.size, original.size)
                    self.assertEqual(encoded.info.get('icc_profile'), original.info.get('icc_profile'))
                    self.assertEqual(encoded.convert('RGBA').tobytes(), original.convert('RGBA').tobytes())
                self.assertLess(runtime.stat().st_size, source.stat().st_size)

    def test_both_ico_files_have_all_required_frames(self):
        for name in ('windows/runner/resources/app_icon.ico', 'assets/branding/web/favicon.ico'):
            with Image.open(ROOT / name) as image:
                self.assertEqual(image.ico.sizes(), {(n, n) for n in (16, 24, 32, 48, 64, 128, 256)})


if __name__ == '__main__':
    unittest.main()
