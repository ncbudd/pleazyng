#pragma once

#include <RmlUi/Core/Element.h>

#include <string>
#include <vector>

#include "pleazyng/localization.hpp"

extern "C" const char* pleazyng_app_language();

namespace plz::i18n::rml {

inline void replaceAll(std::string& value, const char* from, const char* to) {
  const std::string needle(from);
  std::size_t offset = 0;
  while ((offset = value.find(needle, offset)) != std::string::npos) {
    value.replace(offset, needle.size(), to);
    offset += std::char_traits<char>::length(to);
  }
}

inline std::string decodeEntities(std::string value) {
  replaceAll(value, "&lt;", "<");
  replaceAll(value, "&gt;", ">");
  replaceAll(value, "&quot;", "\"");
  replaceAll(value, "&apos;", "'");
  replaceAll(value, "&amp;", "&");
  return value;
}

inline std::string escapeRml(const std::string& value) {
  std::string result;
  result.reserve(value.size());
  for (char c : value) {
    switch (c) {
      case '&':
        result += "&amp;";
        break;
      case '<':
        result += "&lt;";
        break;
      case '>':
        result += "&gt;";
        break;
      default:
        result += c;
        break;
    }
  }
  return result;
}

inline std::string collapseWhitespace(const std::string& value) {
  std::string result;
  bool pending = false;
  for (char c : value) {
    const bool space = c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\f';
    if (space) {
      pending = !result.empty();
      continue;
    }
    if (pending) result += ' ';
    result += c;
    pending = false;
  }
  return result;
}

inline void localizeLeaf(Rml::Element* element) {
  if (!element || element->GetNumChildren() != 0) return;
  const std::string decoded = decodeEntities(element->GetInnerRML());
  const std::size_t first = decoded.find_first_not_of(" \t\r\n\f");
  if (first == std::string::npos) return;
  const std::size_t last = decoded.find_last_not_of(" \t\r\n\f");
  const std::string phrase = collapseWhitespace(decoded.substr(first, last - first + 1));
  if (phrase.empty()) return;
  const char* translated = text(phrase.c_str(), pleazyng_app_language());
  if (phrase == translated) return;
  const std::string replacement = decoded.substr(0, first) + translated + decoded.substr(last + 1);
  element->SetInnerRML(escapeRml(replacement));
}

inline void localizeElements(Rml::Element* root) {
  if (!root) return;
  struct Entry {
    Rml::Element* element;
    bool dataBound;
  };
  std::vector<Entry> pending{{root, false}};
  while (!pending.empty()) {
    const Entry entry = pending.back();
    pending.pop_back();
    Rml::Element* element = entry.element;
    const bool dataBound = entry.dataBound || element->HasAttribute("data-for") ||
                           element->HasAttribute("data-value") || element->HasAttribute("data-text");
    if (!dataBound) localizeLeaf(element);
    for (int i = 0; i < element->GetNumChildren(); ++i) pending.push_back({element->GetChild(i), dataBound});
  }
}

template <class Document>
inline Document* localize(Document* document) {
  localizeElements(document);
  return document;
}

}  // namespace plz::i18n::rml
