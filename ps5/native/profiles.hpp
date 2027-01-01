// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <fcntl.h>
#include <openssl/rand.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <set>
#include <string>
#include <utility>
#include <vector>

#include "cJSON.h"
#include "settings_backup.hpp"

namespace plz {

struct ProfilePick {
  std::string ref;
  std::string title;
};

struct ProfileDecision {
  std::string ref;
  std::string title;
  std::string action;
};

struct LocalProfile {
  std::string id;
  std::string name;
  std::string pinHash;
  std::vector<ProfilePick> picks;
  std::vector<ProfilePick> watchlist;
  bool collectionsPresent = false;
  std::string discoveryFamily = "Anything";
  std::string discoveryFamiliarity = "Any";
  std::vector<ProfileDecision> discoveryHistory;
  std::vector<std::string> recentQueries;
  // Pairs of truncated SHA-256 identifiers. Do not include in settings exports.
  std::vector<std::string> versions;
  bool discoveryPresent = false;
  bool preferencesPresent = false;
  std::string preferencesJson;
};

// Console-local profile identity and saved-title scope. PINs are stored only
// as the same salted PBKDF2 hashes used by native parental controls.
class ProfileStore {
 public:
  explicit ProfileStore(std::string path) : path_(std::move(path)) {}

  const std::vector<LocalProfile>& profiles() const { return profiles_; }
  const std::string& activeId() const { return activeId_; }
  const LocalProfile* active() const { return find(activeId_); }
  const LocalProfile* find(const std::string& id) const {
    auto it = std::find_if(profiles_.begin(), profiles_.end(), [&](const auto& p) { return p.id == id; });
    return it == profiles_.end() ? nullptr : &*it;
  }
  LocalProfile* find(const std::string& id) {
    auto it = std::find_if(profiles_.begin(), profiles_.end(), [&](const auto& p) { return p.id == id; });
    return it == profiles_.end() ? nullptr : &*it;
  }

  bool load() {
    profiles_.clear();
    activeId_ = "default";
    struct stat info{};
    int fd = open(path_.c_str(), O_RDONLY | O_NOFOLLOW);
    if (fd < 0) {
      if (errno != ENOENT) return false;
      LocalProfile profile;
      profile.id = "default";
      profile.name = "Default";
      profiles_.push_back(std::move(profile));
      return save();
    }
    if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0 || info.st_size > maxFileBytes) {
      close(fd);
      return false;
    }
    std::string data(static_cast<size_t>(info.st_size), '\0');
    size_t offset = 0;
    bool okay = true;
    while (offset < data.size()) {
      ssize_t count = read(fd, data.data() + offset, data.size() - offset);
      if (count < 0 && errno == EINTR) continue;
      if (count <= 0) {
        okay = false;
        break;
      }
      offset += static_cast<size_t>(count);
    }
    if (close(fd) != 0) okay = false;
    if (!okay) return false;
    cJSON* root = cJSON_ParseWithLength(data.data(), data.size());
    if (!cJSON_IsObject(root)) {
      cJSON_Delete(root);
      return false;
    }
    const auto* rows = cJSON_GetObjectItemCaseSensitive(root, "profiles");
    const auto* active = cJSON_GetObjectItemCaseSensitive(root, "activeId");
    if (!cJSON_IsArray(rows) || static_cast<size_t>(cJSON_GetArraySize(rows)) > maxProfiles) {
      cJSON_Delete(root);
      return false;
    }
    std::set<std::string> ids;
    for (auto* row = rows->child; row; row = row->next) {
      LocalProfile profile;
      profile.id = value(row, "id");
      profile.name = normalizeName(value(row, "name"));
      profile.pinHash = value(row, "pinHash");
      if (!validId(profile.id) || profile.name.empty() || profile.pinHash.size() > 256 ||
          !ids.insert(profile.id).second)
        continue;
      const auto* present = cJSON_GetObjectItemCaseSensitive(row, "collectionsPresent");
      profile.collectionsPresent = cJSON_IsTrue(present);
      readPreferences(row, profile);
      readPicks(row, "picks", profile.picks);
      readPicks(row, "watchlist", profile.watchlist);
      readDiscovery(row, profile);
      readSearchHistory(row, profile);
      auto* versions=cJSON_GetObjectItemCaseSensitive(row,"videoVersions");
      if(cJSON_IsArray(versions)){
        for(auto* v=versions->child;v && profile.versions.size()<64;v=v->next)
          if(cJSON_IsString(v) && v->valuestring && validVersion(v->valuestring))
            profile.versions.emplace_back(v->valuestring);
      }
      profiles_.push_back(std::move(profile));
    }
    if (profiles_.empty()) {
      cJSON_Delete(root);
      return false;
    }
    if (cJSON_IsString(active) && active->valuestring && find(active->valuestring))
      activeId_ = active->valuestring;
    else
      activeId_ = profiles_.front().id;
    cJSON_Delete(root);
    return true;
  }

  bool save() const {
    if (profiles_.empty() || profiles_.size() > maxProfiles || !find(activeId_)) return false;
    cJSON* root = cJSON_CreateObject();
    if (!root) return false;
    cJSON_AddNumberToObject(root, "version", 1);
    cJSON_AddStringToObject(root, "activeId", activeId_.c_str());
    cJSON* rows = cJSON_CreateArray();
    cJSON_AddItemToObject(root, "profiles", rows);
    for (const auto& profile : profiles_) {
      if (!validId(profile.id) || normalizeName(profile.name).empty() || profile.pinHash.size() > 256 ||
          profile.picks.size() > maxItems || profile.watchlist.size() > maxItems ||
          !validSearchQueries(profile.recentQueries) ||
          (profile.preferencesPresent && !validPreferences(profile.preferencesJson)) ||
          (profile.discoveryPresent && (!validDiscoveryFamily(profile.discoveryFamily) ||
                                        !validDiscoveryFamiliarity(profile.discoveryFamiliarity) ||
                                        profile.discoveryHistory.size() > maxDecisions ||
                                        !validDiscoveryHistory(profile.discoveryHistory)))) {
        cJSON_Delete(root);
        return false;
      }
      cJSON* row = cJSON_CreateObject();
      cJSON_AddStringToObject(row, "id", profile.id.c_str());
      cJSON_AddStringToObject(row, "name", profile.name.c_str());
      cJSON_AddStringToObject(row, "pinHash", profile.pinHash.c_str());
      cJSON_AddItemToObject(row, "collectionsPresent", cJSON_CreateBool(profile.collectionsPresent));
      writePreferences(row, profile);
      writePicks(row, "picks", profile.picks);
      writePicks(row, "watchlist", profile.watchlist);
      writeDiscovery(row, profile);
      writeSearchHistory(row, profile);
      if(!profile.versions.empty()){
        auto* versions=cJSON_CreateArray();
        cJSON_AddItemToObject(row,"videoVersions",versions);
        for(const auto& v:profile.versions)cJSON_AddItemToArray(versions,cJSON_CreateString(v.c_str()));
      }
      cJSON_AddItemToArray(rows, row);
    }
    char* raw = cJSON_PrintUnformatted(root);
    cJSON_Delete(root);
    if (!raw) return false;
    const std::string data(raw);
    std::free(raw);
    if (data.empty() || data.size() > maxFileBytes) return false;

    const std::string tmp = path_ + ".tmp";
    int fd = open(tmp.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0600);
    if (fd < 0) return false;
    bool okay = fchmod(fd, 0600) == 0;
    size_t offset = 0;
    while (okay && offset < data.size()) {
      ssize_t count = write(fd, data.data() + offset, data.size() - offset);
      if (count < 0 && errno == EINTR) continue;
      if (count <= 0) {
        okay = false;
        break;
      }
      offset += static_cast<size_t>(count);
    }
    if (okay) okay = fsync(fd) == 0;
    if (close(fd) != 0) okay = false;
    if (okay) okay = std::rename(tmp.c_str(), path_.c_str()) == 0;
    if (!okay) std::remove(tmp.c_str());
    return okay;
  }

  bool setActive(const std::string& id) {
    if (!find(id)) return false;
    const auto previous = activeId_;
    activeId_ = id;
    if (save()) return true;
    activeId_ = previous;
    return false;
  }

  bool create(const std::string& rawName, const std::string& pinHash, std::string* createdId = nullptr) {
    const auto name = normalizeName(rawName);
    if (name.empty() || pinHash.size() > 256 || profiles_.size() >= maxProfiles) return false;
    std::string id;
    unsigned char bytes[16]{};
    for (int attempt = 0; attempt < 4; ++attempt) {
      if (RAND_bytes(bytes, sizeof(bytes)) != 1) return false;
      static constexpr char hex[] = "0123456789abcdef";
      id.clear();
      for (auto byte : bytes) {
        id.push_back(hex[byte >> 4]);
        id.push_back(hex[byte & 15]);
      }
      if (!find(id)) break;
      id.clear();
    }
    if (id.empty()) return false;
    LocalProfile profile;
    profile.id = id;
    profile.name = name;
    profile.pinHash = pinHash;
    profile.collectionsPresent = true;
    // New profiles acquire the native defaults on first activation. Leaving
    // preferences absent lets the Hub apply its canonical Home shelf order.
    profiles_.push_back(std::move(profile));
    if (!save()) {
      profiles_.pop_back();
      return false;
    }
    if (createdId) *createdId = id;
    return true;
  }

  bool rename(const std::string& id, const std::string& rawName) {
    auto* profile = find(id);
    const auto name = normalizeName(rawName);
    if (!profile || name.empty()) return false;
    auto previous = profile->name;
    profile->name = name;
    if (save()) return true;
    profile->name = std::move(previous);
    return false;
  }

  bool setPinHash(const std::string& id, const std::string& hash) {
    auto* profile = find(id);
    if (!profile || hash.size() > 256) return false;
    auto previous = profile->pinHash;
    profile->pinHash = hash;
    if (save()) return true;
    profile->pinHash = std::move(previous);
    return false;
  }

  bool setCollections(
      const std::string& id, const std::vector<ProfilePick>& picks, const std::vector<ProfilePick>& watchlist) {
    auto* profile = find(id);
    if (!profile || picks.size() > maxItems || watchlist.size() > maxItems || !validPicks(picks) ||
        !validPicks(watchlist))
      return false;
    auto oldPicks = profile->picks;
    auto oldWatchlist = profile->watchlist;
    bool wasPresent = profile->collectionsPresent;
    profile->picks = picks;
    profile->watchlist = watchlist;
    profile->collectionsPresent = true;
    if (save()) return true;
    profile->picks = std::move(oldPicks);
    profile->watchlist = std::move(oldWatchlist);
    profile->collectionsPresent = wasPresent;
    return false;
  }

  bool setDiscovery(const std::string& id, const std::string& family, const std::string& familiarity,
                    const std::vector<ProfileDecision>& history) {
    auto* profile = find(id);
    if (!profile || !validDiscoveryFamily(family) || !validDiscoveryFamiliarity(familiarity) ||
        history.size() > maxDecisions || !validDiscoveryHistory(history))
      return false;
    if (profile->discoveryPresent && profile->discoveryFamily == family &&
        profile->discoveryFamiliarity == familiarity && sameHistory(profile->discoveryHistory, history))
      return true;
    auto previousFamily = profile->discoveryFamily;
    auto previousFamiliarity = profile->discoveryFamiliarity;
    auto previousHistory = profile->discoveryHistory;
    const bool wasPresent = profile->discoveryPresent;
    profile->discoveryFamily = family;
    profile->discoveryFamiliarity = familiarity;
    profile->discoveryHistory = history;
    profile->discoveryPresent = true;
    if (save()) return true;
    profile->discoveryFamily = std::move(previousFamily);
    profile->discoveryFamiliarity = std::move(previousFamiliarity);
    profile->discoveryHistory = std::move(previousHistory);
    profile->discoveryPresent = wasPresent;
    return false;
  }

  bool setPreferences(const std::string& id, const PortableSettings& preferences) {
    auto* profile = find(id);
    if (!profile) return false;
    auto encoded = portableSettingsJson(preferences);
    if (!validPreferences(encoded)) return false;
    auto previous = profile->preferencesJson;
    const bool previousPresent = profile->preferencesPresent;
    profile->preferencesJson = std::move(encoded);
    profile->preferencesPresent = true;
    if (save()) return true;
    profile->preferencesJson = std::move(previous);
    profile->preferencesPresent = previousPresent;
    return false;
  }

  static bool validVersion(const std::string& v) {
    return v.size()==64 && v.find_first_not_of("0123456789abcdef")==std::string::npos;
  }
  std::string videoVersion(const std::string& key) const {
    if(key.size()==32 && active())for(const auto& v:active()->versions)
      if(v.compare(0,32,key)==0)return v.substr(32);
    return {};
  }
  bool rememberVersion(const std::string& key,const std::string& version) {
    auto* profile=find(activeId());
    if(!profile || key.size()!=32 || !validVersion(key+version))return false;
    auto& versions=profile->versions;
    if(videoVersion(key)==version)return true;
    auto previous=versions;
    versions.erase(std::remove_if(versions.begin(),versions.end(),[&](const auto& v){
      return !v.compare(0,32,key);
    }),versions.end());
    versions.insert(versions.begin(),key+version);
    if(versions.size()>64)versions.resize(64);
    if(save())return true;
    versions=std::move(previous);
    return false;
  }
  // Recent queries are local to the active profile. Queries are bounded and
  // de-duplicated with the native client's ASCII case-folding behavior.
  bool setRecentQueries(const std::string& id, const std::vector<std::string>& queries) {
    auto* profile = find(id);
    if (!profile || queries.size() > 100) return false;
    std::vector<std::string> next;
    std::set<std::string> seen;
    for (const auto& raw : queries) {
      auto query = normalizeSearchQuery(raw);
      if (query.empty()) continue;
      if (seen.insert(searchKey(query)).second) next.push_back(std::move(query));
      if (next.size() == maxRecentQueries) break;
    }
    if (profile->recentQueries == next) return true;
    auto previous = profile->recentQueries;
    profile->recentQueries = std::move(next);
    if (save()) return true;
    profile->recentQueries = std::move(previous);
    return false;
  }

  bool remove(const std::string& id) {
    if (profiles_.size() <= 1 || activeId_ == id) return false;
    auto it = std::find_if(profiles_.begin(), profiles_.end(), [&](const auto& p) { return p.id == id; });
    if (it == profiles_.end()) return false;
    auto previousProfiles = profiles_;
    const auto previousActive = activeId_;
    profiles_.erase(it);
    if (save()) return true;
    profiles_ = std::move(previousProfiles);
    activeId_ = previousActive;
    return false;
  }

  static constexpr size_t maxProfiles = 16;
  static constexpr size_t maxItems = 128;
  static constexpr size_t maxDecisions = 256;
  static constexpr size_t maxRecentQueries = 20;
  static constexpr size_t maxRecentQueryLength = 256;
  static constexpr size_t maxRecentQueryBytes = 1024;

  static std::string normalizeRecentQuery(const std::string& raw) { return normalizeSearchQuery(raw); }

 private:
  static constexpr size_t maxFileBytes = 4 * 1024 * 1024;
  std::string path_;
  std::vector<LocalProfile> profiles_;
  std::string activeId_ = "default";

  static std::string value(const cJSON* row, const char* key) {
    auto* item = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), key);
    return cJSON_IsString(item) && item->valuestring ? item->valuestring : std::string();
  }
  static bool validId(const std::string& id) {
    if (id == "default") return true;
    if (id.size() != 32) return false;
    return std::all_of(
        id.begin(), id.end(), [](unsigned char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'); });
  }
  static bool validPreferences(const std::string& json) {
    PortableSettings parsed;
    return !json.empty() && json.size() <= 16384 && parsePortableSettings(json, parsed);
  }
  static bool legacyPreferences(const cJSON* row, std::string& encoded) {
    static const std::vector<std::string> homeSections = {
        "resume", "nextup", "recent", "latest", "saved", "favorites", "libraries", "browse"};
    static const std::vector<std::string> startupValues = {
        "discover", "libraries", "liveTv", "explore", "search", "games"};
    PortableSettings preferences;
    preferences.homeOrder = homeSections;
    const auto startup = value(row, "startup");
    if (std::find(startupValues.begin(), startupValues.end(), startup) != startupValues.end())
      preferences.startup = startup;
    const auto* order = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "homeOrder");
    if (cJSON_IsArray(order) && cJSON_GetArraySize(order) <= 16) {
      std::vector<std::string> parsed;
      for (auto* item = order->child; item; item = item->next) {
        if (!cJSON_IsString(item) || !item->valuestring) continue;
        const std::string id = item->valuestring;
        if (std::find(homeSections.begin(), homeSections.end(), id) != homeSections.end() &&
            std::find(parsed.begin(), parsed.end(), id) == parsed.end())
          parsed.push_back(id);
      }
      for (const auto& id : homeSections)
        if (std::find(parsed.begin(), parsed.end(), id) == parsed.end()) parsed.push_back(id);
      preferences.homeOrder = std::move(parsed);
    }
    const auto* hidden = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "hiddenHome");
    if (cJSON_IsArray(hidden) && cJSON_GetArraySize(hidden) <= 16) {
      for (auto* item = hidden->child; item; item = item->next) {
        if (!cJSON_IsString(item) || !item->valuestring) continue;
        const std::string id = item->valuestring;
        if (id != "browse" && std::find(homeSections.begin(), homeSections.end(), id) != homeSections.end() &&
            std::find(preferences.hiddenBands.begin(), preferences.hiddenBands.end(), id) ==
                preferences.hiddenBands.end())
          preferences.hiddenBands.push_back(id);
      }
    }
    const auto* rotate = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "rotateHome");
    preferences.rotateHome = !cJSON_IsFalse(rotate);
    encoded = portableSettingsJson(preferences);
    return validPreferences(encoded);
  }
  static void readPreferences(const cJSON* row, LocalProfile& profile) {
    const auto* present = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "preferencesPresent");
    if (!cJSON_IsTrue(present)) return;
    auto preferences = value(row, "preferencesJson");
    if (!validPreferences(preferences) && !legacyPreferences(row, preferences)) return;
    profile.preferencesJson = std::move(preferences);
    profile.preferencesPresent = true;
  }
  static void writePreferences(cJSON* row, const LocalProfile& profile) {
    cJSON_AddItemToObject(row, "preferencesPresent", cJSON_CreateBool(profile.preferencesPresent));
    if (!profile.preferencesPresent) return;
    cJSON_AddStringToObject(row, "preferencesJson", profile.preferencesJson.c_str());
  }
  static std::string normalizeName(const std::string& raw) {
    size_t begin = 0, end = raw.size();
    while (begin < end && std::isspace(static_cast<unsigned char>(raw[begin]))) ++begin;
    while (end > begin && std::isspace(static_cast<unsigned char>(raw[end - 1]))) --end;
    if (end - begin > 96) return {};
    for (size_t i = begin; i < end; ++i) {
      const auto c = static_cast<unsigned char>(raw[i]);
      if (c < 0x20 || c == 0x7f) return {};
    }
    return raw.substr(begin, end - begin);
  }
  static bool validPick(const ProfilePick& pick) {
    return !pick.ref.empty() && pick.ref.size() <= 1024 && !pick.title.empty() && pick.title.size() <= 384 &&
           pick.title.find("://") == std::string::npos && pick.title.find_first_of("\r\n") == std::string::npos;
  }
  static bool validPicks(const std::vector<ProfilePick>& picks) {
    return std::all_of(picks.begin(), picks.end(), validPick);
  }
  static bool validDiscoveryFamily(const std::string& family) {
    return family == "Anything" || family == "Watch" || family == "Listen" || family == "Read";
  }
  static bool validDiscoveryFamiliarity(const std::string& familiarity) {
    return familiarity == "Any" || familiarity == "New to me" || familiarity == "In progress" ||
           familiarity == "Revisit";
  }
  static bool validDiscoveryDecision(const ProfileDecision& decision) {
    return !decision.ref.empty() && decision.ref.size() <= 1024 && !decision.title.empty() &&
           decision.title.size() <= 384 && decision.ref.find_first_of("\r\n") == std::string::npos &&
           decision.title.find("://") == std::string::npos &&
           decision.title.find_first_of("\r\n") == std::string::npos &&
           (decision.action == "Skipped" || decision.action == "Hidden" || decision.action == "Saved");
  }
  static bool validDiscoveryHistory(const std::vector<ProfileDecision>& history) {
    std::set<std::string> refs;
    for (const auto& decision : history)
      if (!validDiscoveryDecision(decision) || !refs.insert(decision.ref).second) return false;
    return true;
  }
  static std::string normalizeSearchQuery(const std::string& raw) {
    size_t begin = 0, end = raw.size();
    while (begin < end && std::isspace(static_cast<unsigned char>(raw[begin]))) ++begin;
    while (end > begin && std::isspace(static_cast<unsigned char>(raw[end - 1]))) --end;
    if (begin == end || end - begin > maxRecentQueryBytes) return {};
    size_t utf16Units = 0;
    for (size_t i = begin; i < end;) {
      const auto lead = static_cast<unsigned char>(raw[i]);
      size_t length = 0;
      if (lead < 0x80) {
        if (lead < 0x20 || lead == 0x7f) return {};
        length = 1;
      } else if (lead >= 0xc2 && lead <= 0xdf) {
        length = 2;
      } else if (lead >= 0xe0 && lead <= 0xef) {
        length = 3;
      } else if (lead >= 0xf0 && lead <= 0xf4) {
        length = 4;
      } else {
        return {};
      }
      if (i + length > end) return {};
      for (size_t j = 1; j < length; ++j)
        if ((static_cast<unsigned char>(raw[i + j]) & 0xc0) != 0x80) return {};
      if (length == 3) {
        const auto second = static_cast<unsigned char>(raw[i + 1]);
        if ((lead == 0xe0 && second < 0xa0) || (lead == 0xed && second >= 0xa0)) return {};
      }
      if (length == 4) {
        const auto second = static_cast<unsigned char>(raw[i + 1]);
        if ((lead == 0xf0 && second < 0x90) || (lead == 0xf4 && second >= 0x90)) return {};
      }
      i += length;
      utf16Units += length == 4 ? 2 : 1;
      if (utf16Units > maxRecentQueryLength) return {};
    }
    return raw.substr(begin, end - begin);
  }
  static std::string searchKey(std::string value) {
    std::transform(value.begin(), value.end(), value.begin(), [](unsigned char c) {
      return c < 0x80 ? static_cast<char>(std::tolower(c)) : static_cast<char>(c);
    });
    return value;
  }
  static bool validSearchQueries(const std::vector<std::string>& queries) {
    if (queries.size() > maxRecentQueries) return false;
    std::set<std::string> seen;
    for (const auto& query : queries)
      if (normalizeSearchQuery(query) != query || !seen.insert(searchKey(query)).second) return false;
    return true;
  }
  static void readSearchHistory(const cJSON* row, LocalProfile& profile) {
    auto* history = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "searchHistory");
    auto* version = cJSON_IsObject(history) ? cJSON_GetObjectItemCaseSensitive(history, "version") : nullptr;
    auto* queries = cJSON_IsObject(history) ? cJSON_GetObjectItemCaseSensitive(history, "queries") : nullptr;
    if (!cJSON_IsNumber(version) || version->valueint != 1 || !cJSON_IsArray(queries) ||
        cJSON_GetArraySize(queries) > 100)
      return;
    std::set<std::string> seen;
    for (auto* item = queries->child; item && profile.recentQueries.size() < maxRecentQueries; item = item->next) {
      if (!cJSON_IsString(item) || !item->valuestring) continue;
      auto query = normalizeSearchQuery(item->valuestring);
      if (!query.empty() && seen.insert(searchKey(query)).second) profile.recentQueries.push_back(std::move(query));
    }
  }
  static void writeSearchHistory(cJSON* row, const LocalProfile& profile) {
    if (profile.recentQueries.empty()) return;
    cJSON* history = cJSON_CreateObject();
    cJSON_AddNumberToObject(history, "version", 1);
    cJSON* queries = cJSON_CreateArray();
    cJSON_AddItemToObject(history, "queries", queries);
    for (const auto& query : profile.recentQueries) cJSON_AddItemToArray(queries, cJSON_CreateString(query.c_str()));
    cJSON_AddItemToObject(row, "searchHistory", history);
  }
  static bool sameHistory(const std::vector<ProfileDecision>& left, const std::vector<ProfileDecision>& right) {
    if (left.size() != right.size()) return false;
    for (size_t i = 0; i < left.size(); ++i)
      if (left[i].ref != right[i].ref || left[i].title != right[i].title || left[i].action != right[i].action)
        return false;
    return true;
  }
  static void readPicks(const cJSON* row, const char* key, std::vector<ProfilePick>& picks) {
    auto* list = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), key);
    if (!cJSON_IsArray(list) || static_cast<size_t>(cJSON_GetArraySize(list)) > maxItems) return;
    std::set<std::string> refs;
    for (auto* item = list->child; item; item = item->next) {
      ProfilePick pick{value(item, "ref"), value(item, "title")};
      if (validPick(pick) && refs.insert(pick.ref).second) picks.push_back(std::move(pick));
    }
  }
  static void writePicks(cJSON* row, const char* key, const std::vector<ProfilePick>& picks) {
    cJSON* list = cJSON_CreateArray();
    cJSON_AddItemToObject(row, key, list);
    for (const auto& pick : picks) {
      cJSON* item = cJSON_CreateObject();
      cJSON_AddStringToObject(item, "ref", pick.ref.c_str());
      cJSON_AddStringToObject(item, "title", pick.title.c_str());
      cJSON_AddItemToArray(list, item);
    }
  }
  static void readDiscovery(const cJSON* row, LocalProfile& profile) {
    auto* present = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "discoveryPresent");
    if (!cJSON_IsTrue(present)) return;
    profile.discoveryPresent = true;
    const auto family = value(row, "discoveryFamily");
    const auto familiarity = value(row, "discoveryFamiliarity");
    if (validDiscoveryFamily(family)) profile.discoveryFamily = family;
    if (validDiscoveryFamiliarity(familiarity)) profile.discoveryFamiliarity = familiarity;
    auto* list = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "discoveryHistory");
    if (!cJSON_IsArray(list) || static_cast<size_t>(cJSON_GetArraySize(list)) > maxDecisions) return;
    std::set<std::string> refs;
    for (auto* item = list->child; item; item = item->next) {
      ProfileDecision decision{value(item, "ref"), value(item, "title"), value(item, "action")};
      if (validDiscoveryDecision(decision) && refs.insert(decision.ref).second)
        profile.discoveryHistory.push_back(std::move(decision));
    }
  }
  static void writeDiscovery(cJSON* row, const LocalProfile& profile) {
    cJSON_AddItemToObject(row, "discoveryPresent", cJSON_CreateBool(profile.discoveryPresent));
    if (!profile.discoveryPresent) return;
    cJSON_AddStringToObject(row, "discoveryFamily", profile.discoveryFamily.c_str());
    cJSON_AddStringToObject(row, "discoveryFamiliarity", profile.discoveryFamiliarity.c_str());
    cJSON* list = cJSON_CreateArray();
    cJSON_AddItemToObject(row, "discoveryHistory", list);
    for (const auto& decision : profile.discoveryHistory) {
      cJSON* item = cJSON_CreateObject();
      cJSON_AddStringToObject(item, "ref", decision.ref.c_str());
      cJSON_AddStringToObject(item, "title", decision.title.c_str());
      cJSON_AddStringToObject(item, "action", decision.action.c_str());
      cJSON_AddItemToArray(list, item);
    }
  }
};

}  // namespace plz
