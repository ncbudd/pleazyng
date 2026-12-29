import tempfile
import unittest
from pathlib import Path

from ps5.localization import generate, locale_names


ROOT = Path(__file__).resolve().parents[2]


class LocalizationGenerationTests(unittest.TestCase):
    def test_all_catalogs_have_endonyms(self):
        names = locale_names(ROOT / "lib/i18n/locale_names.g.dart")
        files = list((ROOT / "lib/i18n").glob("*.i18n.json"))
        self.assertEqual(len(files), 37)
        codes = {path.name[:-len(".i18n.json")] for path in files}
        self.assertEqual(codes, set(names))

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


if __name__ == "__main__":
    unittest.main()
