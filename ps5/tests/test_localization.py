import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from ps5.localization import compact_catalog, generate, locale_names, native_literals, read_catalog


ROOT = Path(__file__).resolve().parents[2]


class LocalizationGenerationTests(unittest.TestCase):
    def test_prepare_import_works_as_package_and_build_script(self):
        subprocess.run(
            [
                sys.executable,
                "-c",
                "from ps5.prepare import content_version; assert content_version('3.0.64') == '03.000.064'",
            ],
            cwd=ROOT,
            check=True,
            capture_output=True,
            text=True,
        )
        subprocess.run(
            [sys.executable, str(ROOT / "ps5/prepare.py"), "--help"],
            cwd=ROOT,
            check=True,
            capture_output=True,
            text=True,
        )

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

    def test_player_literals_are_localized_without_adding_unmatched_text(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "player.cpp"
            source.write_text(
                'const char *label = "SETTINGS";\n'
                'const char *title = "A user supplied media title";\n',
                encoding="utf-8",
            )
            catalog = compact_catalog(ROOT, extra_roots=(source,))
            self.assertIn("SETTINGS", catalog["phrases"])
            self.assertNotIn("A user supplied media title", catalog["phrases"])
            french = next(i for i, item in enumerate(catalog["languages"]) if item["code"] == "fr")
            settings = catalog["phrases"].index("SETTINGS")
            self.assertEqual(catalog["translations"][french][settings], "PARAMÈTRES")

    def test_rml_static_copy_uses_catalog_and_ignores_templates(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "settings.rml"
            source.write_text(
                "<div>SETTINGS</div>\n"
                "<div>Decoder, upscaling &amp; HDR</div>\n"
                "<div>Nothing matches '{{ query }}'</div>\n"
                "<!-- SETTINGS must not be duplicated as visible text -->\n",
                encoding="utf-8",
            )
            catalog = compact_catalog(ROOT, extra_roots=(source,))
            self.assertIn("SETTINGS", catalog["phrases"])
            self.assertIn("Decoder, upscaling & HDR", native_literals(ROOT / "ps5/native", (source,)))
            self.assertNotIn("Nothing matches '{{ query }}'", catalog["phrases"])

    def test_player_literal_translation_header_compiles_and_falls_back(self):
        compiler = os.environ.get("CXX") or shutil.which("c++")
        if not compiler:
            self.skipTest("C++ compiler is unavailable")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "player.cpp"
            source.write_text('const char *label = "SETTINGS";\n', encoding="utf-8")
            header = root / "localization.hpp"
            generate(ROOT, header, extra_roots=(source,))
            program = root / "check.cpp"
            program.write_text(
                '#include "localization.hpp"\n'
                '#include <cassert>\n'
                '#include <cstring>\n'
                'int main(){\n'
                '  assert(std::strcmp(plz::i18n::text("SETTINGS", "fr"), "PARAMÈTRES") == 0);\n'
                '  assert(std::strcmp(plz::i18n::text("A user supplied media title", "fr"), '
                '"A user supplied media title") == 0);\n'
                '}\n',
                encoding="utf-8",
            )
            binary = root / "check"
            subprocess.run(
                [compiler, "-std=c++17", "-Wall", "-Wextra", "-Werror", "-pedantic", "-I", str(root),
                 str(program), "-o", str(binary)],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run([str(binary)], check=True, capture_output=True, text=True)

    def test_rml_localization_translates_static_leaves_only(self):
        compiler = os.environ.get("CXX") or shutil.which("c++")
        if not compiler:
            self.skipTest("C++ compiler is unavailable")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            include = root / "include"
            (include / "pleazyng").mkdir(parents=True)
            (include / "RmlUi/Core").mkdir(parents=True)
            shutil.copyfile(ROOT / "ps5/native/rml_localization.hpp",
                            include / "pleazyng/rml_localization.hpp")
            (include / "RmlUi/Core/Element.h").write_text(
                "#pragma once\n#include <string>\n#include <vector>\n"
                "namespace Rml { class Element {\n"
                " public: explicit Element(std::string value = {}) : value_(value) {}\n"
                " int GetNumChildren() const { return static_cast<int>(children_.size()); }\n"
                " Element* GetChild(int index) { return children_.at(static_cast<std::size_t>(index)); }\n"
                " bool HasAttribute(const char* name) const { return data_value_ && std::string(name)==\"data-value\"; }\n"
                " std::string GetInnerRML() const { return value_; }\n"
                " void SetInnerRML(const std::string& value) { value_ = value; }\n"
                " void append(Element* child) { children_.push_back(child); }\n"
                " void markDataValue() { data_value_ = true; }\n"
                " private: std::string value_; std::vector<Element*> children_; bool data_value_=false;\n"
                "}; }\n",
                encoding="utf-8",
            )
            rml_source = root / "settings.rml"
            rml_source.write_text("<div>SETTINGS</div>", encoding="utf-8")
            generate(ROOT, include / "pleazyng/localization.hpp", extra_roots=(rml_source,))
            program = root / "check.cpp"
            program.write_text(
                '#include "pleazyng/rml_localization.hpp"\n'
                '#include <cassert>\n'
                'extern "C" const char *pleazyng_app_language(){return "fr";}\n'
                'int main(){\n'
                '  Rml::Element root, label("SETTINGS"), data("SETTINGS"), dynamic("Movie title");\n'
                '  data.markDataValue(); root.append(&label); root.append(&data); root.append(&dynamic);\n'
                '  assert(plz::i18n::rml::localize(&root)==&root);\n'
                '  assert(label.GetInnerRML()=="PARAMÈTRES");\n'
                '  assert(data.GetInnerRML()=="SETTINGS");\n'
                '  assert(dynamic.GetInnerRML()=="Movie title");\n'
                '}\n',
                encoding="utf-8",
            )
            binary = root / "check"
            subprocess.run(
                [compiler, "-std=c++17", "-Wall", "-Wextra", "-Werror", "-pedantic", "-I", str(include),
                 str(program), "-o", str(binary)],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run([str(binary)], check=True, capture_output=True, text=True)


if __name__ == "__main__":
    unittest.main()
