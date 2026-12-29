"""Generate the native PS5 text subset from Pleazyng's locale catalogs."""
import argparse
from html.parser import HTMLParser
import json
from pathlib import Path
import re


def flatten(value, prefix=""):
    result = {}
    if isinstance(value, dict):
        for key, child in value.items():
            path = f"{prefix}.{key}" if prefix else key
            result.update(flatten(child, path))
    elif isinstance(value, str):
        result[prefix] = value
    return result


def cpp_string(value):
    result = ['"']
    for char in value:
        code = ord(char)
        if char == '"':
            result.append('\\"')
        elif char == "\\":
            result.append("\\\\")
        elif char == "\n":
            result.append("\\n")
        elif char == "\r":
            result.append("\\r")
        elif char == "\t":
            result.append("\\t")
        elif code < 0x20 or code == 0x7f:
            result.append(f"\\{code:03o}")
        else:
            result.append(char)
    result.append('"')
    return "".join(result)


def locale_names(path):
    names = {}
    pattern = re.compile(r'^\s*("(?:[^"\\]|\\.)*")\s*:\s*("(?:[^"\\]|\\.)*")')
    for line in path.read_text().splitlines():
        match = pattern.match(line)
        if match:
            names[json.loads(match.group(1))] = json.loads(match.group(2))
    return names


class RmlText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.values = set()

    def handle_data(self, data):
        value = " ".join(data.split())
        if value:
            self.values.add(value)


def native_literals(native, extra_roots=()):
    literals = set()
    pattern = re.compile(r'"(?:[^"\\]|\\.)*"')
    for root in (Path(native), *(Path(path) for path in extra_roots)):
        paths = [root] if root.is_file() else sorted(root.rglob("*"))
        for path in paths:
            if path.suffix == ".rml":
                parser = RmlText()
                parser.feed(path.read_text(encoding="utf-8"))
                literals.update(parser.values)
                continue
            if path.suffix not in {".h", ".hpp", ".c", ".cpp"}:
                continue
            for raw in pattern.findall(path.read_text()):
                try:
                    literals.add(json.loads(raw))
                except json.JSONDecodeError:
                    continue
    return literals


def compact_catalog(root, extra_roots=()):
    i18n = root / "lib/i18n"
    base = flatten(json.loads((i18n / "en.i18n.json").read_text()))
    literals = native_literals(root / "ps5/native", extra_roots)
    base_values = {value for value in base.values() if value}
    folded_base = {value.casefold() for value in base_values}
    phrases = sorted(value for value in literals if value and value.casefold() in folded_base)
    phrases_by_fold = {}
    for phrase in phrases:
        phrases_by_fold.setdefault(phrase.casefold(), []).append(phrase)
    if not phrases:
        raise ValueError("No English native strings matched the locale catalog")
    names = locale_names(i18n / "locale_names.g.dart")
    files = sorted(i18n.glob("*.i18n.json"), key=lambda path: (
        path.name[:-len(".i18n.json")] != "en", path.name[:-len(".i18n.json")]
    ))
    locales = []
    rows = []
    for file in files:
        code = file.name[:-len(".i18n.json")]
        if code not in names:
            raise ValueError(f"Missing display name for locale {code}")
        translated = flatten(json.loads(file.read_text()))
        candidates = {}
        for key, english in base.items():
            matching_phrases = phrases_by_fold.get(english.casefold())
            if not matching_phrases or key not in translated:
                continue
            for phrase in matching_phrases:
                value = translated[key]
                if phrase.isupper():
                    value = value.upper()
                if value and value != phrase:
                    candidates.setdefault(phrase, set()).add(value)
        row = []
        for phrase in phrases:
            variants = candidates.get(phrase, set())
            row.append(next(iter(variants)) if len(variants) == 1 else None)
        locales.append((code, names[code]))
        rows.append(row)
    catalog = {
        "schema": 1,
        "phrases": phrases,
        "languages": [{"code": code, "name": name} for code, name in locales],
        "translations": rows,
    }
    validate_catalog(catalog)
    return catalog


def validate_catalog(catalog):
    if not isinstance(catalog, dict) or catalog.get("schema") != 1:
        raise ValueError("Unsupported native localization catalog")
    phrases = catalog.get("phrases")
    languages = catalog.get("languages")
    translations = catalog.get("translations")
    if not isinstance(phrases, list) or not phrases or any(not isinstance(item, str) or not item for item in phrases):
        raise ValueError("Invalid native localization phrases")
    if phrases != sorted(set(phrases)):
        raise ValueError("Native localization phrases must be unique and sorted")
    if not isinstance(languages, list) or len(languages) != 37 or not isinstance(translations, list):
        raise ValueError("Native localization catalog must contain 37 languages")
    codes = [item.get("code") for item in languages if isinstance(item, dict)]
    if (len(codes) != len(languages) or any(not isinstance(code, str) for code in codes) or
        len(set(codes)) != len(codes) or not codes or codes[0] != "en"):
        raise ValueError("Invalid native localization language list")
    for item in languages:
        if not isinstance(item.get("name"), str) or not item["name"]:
            raise ValueError("Invalid native localization language name")
    if len(translations) != len(languages):
        raise ValueError("Native localization row count does not match languages")
    for row in translations:
        if not isinstance(row, list) or len(row) != len(phrases) or any(
            value is not None and not isinstance(value, str) for value in row
        ):
            raise ValueError("Invalid native localization translation row")
    return catalog


def read_catalog(root, extra_roots=()):
    i18n = root / "lib/i18n"
    if (i18n / "en.i18n.json").is_file():
        return compact_catalog(root, extra_roots)
    bundled = root / "ps5/localization_catalog.json"
    if not bundled.is_file() or bundled.stat().st_size > 2 * 1024 * 1024:
        raise ValueError("Native localization catalogs are missing")
    return validate_catalog(json.loads(bundled.read_text(encoding="utf-8")))


def generate(root, output, extra_roots=()):
    catalog = read_catalog(Path(root), extra_roots)
    phrases = catalog["phrases"]
    locales = catalog["languages"]
    rows = catalog["translations"]

    lines = [
        "// Generated from lib/i18n/*.i18n.json and ps5/native string literals.",
        "#pragma once",
        "#include <cstring>",
        "#include <string>",
        "namespace plz::i18n {",
        "struct Language { const char *code; const char *name; };",
        "inline constexpr Language languages[]={" + ",".join(
            "{" + cpp_string(language["code"]) + "," + cpp_string(language["name"]) + "}"
            for language in locales
        ) + "};",
        "inline constexpr const char *phrases[]={" + ",".join(cpp_string(item) for item in phrases) + "};",
        "inline constexpr const char *translations[][" + str(len(phrases)) + "]={",
    ]
    for row in rows:
        lines.append("{" + ",".join(cpp_string(item) if item is not None else "nullptr" for item in row) + "},")
    lines.extend([
        "};",
        "inline int languageIndex(const char *code){",
        "    if(!code)return -1;",
        "    for(unsigned i=0;i<sizeof(languages)/sizeof(languages[0]);++i)",
        "        if(std::strcmp(code,languages[i].code)==0)return static_cast<int>(i);",
        "    return -1;",
        "}",
        "inline bool supportsLanguage(const char *code){return languageIndex(code)>=0;}",
        "inline const char *languageName(const char *code){int i=languageIndex(code);return i<0?\"English\":languages[i].name;}",
        "inline const char *text(const char *value,const char *locale){",
        "    if(!value)return \"\";",
        "    int language=languageIndex(locale);if(language<=0)return value;",
        "    for(unsigned i=0;i<sizeof(phrases)/sizeof(phrases[0]);++i)",
        "        if(std::strcmp(value,phrases[i])==0){const char *result=translations[language][i];return result&&*result?result:value;}",
        "    return value;",
        "}",
        "inline std::string text(const std::string& value,const std::string& locale){return text(value.c_str(),locale.c_str());}",
        "}",
        "",
    ])
    output = Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("\n".join(lines), encoding="utf-8")
    return len(phrases), len(locales)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    phrase_count, locale_count = generate(args.root, args.output)
    print(f"Generated {phrase_count} native strings in {locale_count} locales")
