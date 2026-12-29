import json
import tempfile
import unittest
from pathlib import Path

from ps5.localization import generate, locale_names, read_catalog


ROOT = Path(__file__).resolve().parents[2]


class LocalizationGenerationTests(unittest.TestCase):
    def test_all_catalogs_have_endonyms(self):
        if (ROOT / "lib/i18n/en.i18n.json").is_file():
            names = locale_names(ROOT / "lib/i18n/locale_names.g.dart")
            files = list((ROOT / "lib/i18n").glob("*.i18n.json"))
            self.assertEqual(len(files), 37)
            codes = {path.name[:-len(".i18n.json")] for path in files}
            self.assertEqual(codes, set(names))
        else:
            catalog = read_catalog(ROOT)
            self.assertEqual(len(catalog["languages"]), 37)
            self.assertEqual(catalog["languages"][0]["name"], "English")

    def test_generated_header_is_deterministic_and_uses_catalog_text(self):
        with tempfile.TemporaryDirectory() as directory:
            first = Path(directory) / "first.hpp"
            second = Path(directory) / "second.hpp"
            phrases, locales = generate(ROOT, first)
            generate(ROOT, second)
            output = first.read_text(encoding="utf-8")
            self.assertGreater(phrases, 100)
            self.assertEqual(locales, 37)
            self.assertEqual(output, second.read_text(encoding="utf-8"))
            self.assertIn('{"fr-CA",', output)
            self.assertIn('"Paramètres"', output)
            self.assertIn('"日本語"', output)
            self.assertIn("inline bool supportsLanguage", output)

    def test_compact_source_catalog_rebuilds_the_same_header(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "ps5/localization_catalog.json"
            source.parent.mkdir(parents=True)
            source.write_text(json.dumps(read_catalog(ROOT), ensure_ascii=False, separators=(",", ":")))
            full = root / "full.hpp"
            bundled = root / "bundled.hpp"
            generate(ROOT, full)
            generate(root, bundled)
            self.assertEqual(full.read_bytes(), bundled.read_bytes())
            self.assertLess(source.stat().st_size, 2 * 1024 * 1024)


if __name__ == "__main__":
    unittest.main()
