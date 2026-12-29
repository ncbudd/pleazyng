"""Generate the native PS5 text subset from Pleazyng's locale catalogs."""
import argparse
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


def native_literals(native):
    literals = set()
    pattern = re.compile(r'"(?:[^"\\]|\\.)*"')
    for path in sorted(native.rglob("*")):
        if path.suffix not in {".h", ".hpp", ".c", ".cpp"}:
            continue
        for raw in pattern.findall(path.read_text()):
            try:
                literals.add(json.loads(raw))
            except json.JSONDecodeError:
                continue
    return literals


def generate(root, output):
    i18n = root / "lib/i18n"
    base = flatten(json.loads((i18n / "en.i18n.json").read_text()))
    literals = native_literals(root / "ps5/native")
    phrases = sorted({value for value in base.values() if value in literals and value})
    if not phrases:
        raise ValueError("No English native strings matched the locale catalog")
    phrase_index = {value: index for index, value in enumerate(phrases)}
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
            if english not in phrase_index or key not in translated:
                continue
            value = translated[key]
            if value and value != english:
                candidates.setdefault(english, set()).add(value)
        row = []
        for phrase in phrases:
            variants = candidates.get(phrase, set())
            row.append(next(iter(variants)) if len(variants) == 1 else None)
        locales.append((code, names[code]))
        rows.append(row)

    lines = [
        "// Generated from lib/i18n/*.i18n.json and ps5/native string literals.",
        "#pragma once",
        "#include <cstring>",
        "#include <string>",
        "namespace plz::i18n {",
        "struct Language { const char *code; const char *name; };",
        "inline constexpr Language languages[]={" + ",".join(
            "{" + cpp_string(code) + "," + cpp_string(name) + "}" for code, name in locales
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
