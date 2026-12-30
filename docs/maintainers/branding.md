# Pleazyng identity

Pleazyng (pronounced “pleasing”) is published and maintained by SnapeTech.
Use the whole product name with only the initial P capitalized. The Lumen / Drift
symbol is a violet and cyan folded ribbon with a lower-right NG badge.
Keep provider, player and rating marks, attribution and GPL notices intact.

## Artwork

The nine owner-supplied WebPs live in `assets/branding/source/originals/`.
The source checksums are in `assets/branding/source/pleazyng-provenance.json`.
Keep these source files out of the app bundle.

| Use | Dark original | Light original |
| --- | --- | --- |
| Square launchers and desktop | PleazyNG_8.webp | PleazyNG_1.webp |
| Flutter panels | PleazyNG_2.webp | PleazyNG_4.webp |
| Standalone circular launchers | PleazyNG_5.webp | PleazyNG_6.webp |
| Browser app icons | PleazyNG_3.webp | PleazyNG_7.webp |
| webOS | Pleazyng.webp | Shared |

The two square launcher originals share the same ribbon placement. Comparing
their light and dark pixels isolates the transparent foreground for adaptive
launchers, TV layers, banners and alternate themes. It also supplies the small
ribbon used in tabs and monochrome masks.

The existing DejaVu Sans Bold Oblique wordmark and its font licence are unchanged.

- Use `AppBrandMark` and `AppBrandWordmark` in Flutter. The surrounding
  surface controls the appearance. The launcher picker follows the device.
- Use the compact open ribbon for small tabs and rail icons. Use its alpha
  mask for monochrome notifications and system-tinted Android icons.
- The badge can extend past a standalone circle. Keep the entire Android
  adaptive foreground within the 66 dp safe circle on the 108 dp canvas.
- Apple Icon Composer applies the system mask. Keep the primary foreground
  transparent and alternate iOS icon files opaque. Preserve all 23 alternate IDs.
- Keep launcher art separate from screenshots. Use actual device captures
  for store screenshot slots.

## Regeneration

After replacing the approved originals, run
`node scripts/codegen/render_lumen_drift.mjs` with ImageMagick 7.
It updates the masters, records their checksums and preserves the wordmark
and publisher text in the social artwork. Review the masters before exporting.
The README hero is separate editorial artwork.

Normal exports use the pinned PNGs and the dependencies in
`scripts/codegen/requirements-branding.txt`. From the repository root run

```sh
python3 scripts/codegen/generate_brand_assets.py
python3 scripts/codegen/generate_brand_assets.py --check
python3 scripts/checks/check_rebrand.py
python3 -m unittest discover -s scripts/codegen/tests -p 'test_brand_assets.py'
python3 -m unittest discover -s scripts/codegen -p 'test_ios_app_icon_assets.py'
flutter test test/widgets/app_brand_test.dart test/screens/settings/app_icon_setting_test.dart
```

The manifest covers launcher and notification resources, TV stacks and banners,
Windows ICO and MSIX, webOS, HarmonyOS, Roku, browser favicons and store artwork.
Linux, Tizen and console builds consume the shared files during packaging.
The compatibility SVG wrappers reference raster artwork.

The separate website imports verified bytes via its own `scripts/sync_branding.py`.
Check installed launchers on devices before release, especially adaptive masks,
themed icons and tvOS parallax.
