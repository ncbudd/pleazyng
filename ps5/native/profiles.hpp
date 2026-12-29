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

namespace plz {

struct ProfilePick {
  std::string ref;
  std::string title;
};

struct LocalProfile {
  std::string id;
  std::string name;
  std::string pinHash;
  std::vector<ProfilePick> picks;
  std::vector<ProfilePick> watchlist;
  bool collectionsPresent = false;
  bool preferencesPresent = false;
  std::string startup = "discover";
  std::vector<std::string> homeOrder = {"resume", "nextup", "recent", "latest", "saved", "favorites", "libraries", "browse"};
  std::vector<std::string> hiddenHome;
  bool rotateHome = true;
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
          (profile.preferencesPresent &&
           (!validStartup(profile.startup) || !validHomeOrder(profile.homeOrder) ||
            !validHiddenHome(profile.hiddenHome)))) {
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
    profile.preferencesPresent = true;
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

  bool setPreferences(const std::string& id, const std::string& startup,
                      const std::vector<std::string>& homeOrder,
                      const std::vector<std::string>& hiddenHome, bool rotateHome) {
    auto* profile = find(id);
    if (!profile || !validStartup(startup) || !validHomeOrder(homeOrder) || !validHiddenHome(hiddenHome))
      return false;
    auto previousStartup = profile->startup;
    auto previousOrder = profile->homeOrder;
    auto previousHidden = profile->hiddenHome;
    const bool previousRotate = profile->rotateHome;
    const bool previousPresent = profile->preferencesPresent;
    profile->startup = startup;
    profile->homeOrder = homeOrder;
    profile->hiddenHome = hiddenHome;
    profile->rotateHome = rotateHome;
    profile->preferencesPresent = true;
    if (save()) return true;
    profile->startup = std::move(previousStartup);
    profile->homeOrder = std::move(previousOrder);
    profile->hiddenHome = std::move(previousHidden);
    profile->rotateHome = previousRotate;
    profile->preferencesPresent = previousPresent;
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
  static const std::vector<std::string>& defaultHomeOrder() {
    static const std::vector<std::string> values = {"resume", "nextup", "recent", "latest", "saved", "favorites", "libraries", "browse"};
    return values;
  }
  static const std::vector<std::string>& startupValues() {
    static const std::vector<std::string> values = {"discover", "libraries", "liveTv", "explore", "search", "games"};
    return values;
  }
  static bool validStartup(const std::string& id) {
    const auto& values = startupValues();
    return std::find(values.begin(), values.end(), id) != values.end();
  }
  static bool validHomeOrder(const std::vector<std::string>& values) {
    if (values.size() != defaultHomeOrder().size()) return false;
    std::set<std::string> seen;
    for (const auto& value : values) {
      if (std::find(defaultHomeOrder().begin(), defaultHomeOrder().end(), value) == defaultHomeOrder().end() ||
          !seen.insert(value).second)
        return false;
    }
    return seen.size() == defaultHomeOrder().size();
  }
  static bool validHiddenHome(const std::vector<std::string>& values) {
    std::set<std::string> seen;
    for (const auto& value : values) {
      if (value == "browse" ||
          std::find(defaultHomeOrder().begin(), defaultHomeOrder().end(), value) == defaultHomeOrder().end() ||
          !seen.insert(value).second)
        return false;
    }
    return values.size() <= defaultHomeOrder().size() - 1;
  }
  static void readPreferences(const cJSON* row, LocalProfile& profile) {
    const auto* present = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "preferencesPresent");
    if (!cJSON_IsTrue(present)) return;
    profile.preferencesPresent = true;
    auto startup = value(row, "startup");
    if (validStartup(startup)) profile.startup = std::move(startup);
    const auto* order = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "homeOrder");
    if (cJSON_IsArray(order) && cJSON_GetArraySize(order) <= 16) {
      std::vector<std::string> parsed;
      for (auto* item = order->child; item; item = item->next) {
        if (!cJSON_IsString(item) || !item->valuestring) continue;
        const std::string id = item->valuestring;
        if (std::find(defaultHomeOrder().begin(), defaultHomeOrder().end(), id) == defaultHomeOrder().end() ||
            std::find(parsed.begin(), parsed.end(), id) != parsed.end())
          continue;
        parsed.push_back(id);
      }
      for (const auto& id : defaultHomeOrder())
        if (std::find(parsed.begin(), parsed.end(), id) == parsed.end()) parsed.push_back(id);
      profile.homeOrder = std::move(parsed);
    }
    profile.hiddenHome.clear();
    const auto* hidden = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "hiddenHome");
    if (cJSON_IsArray(hidden) && cJSON_GetArraySize(hidden) <= 16) {
      for (auto* item = hidden->child; item; item = item->next) {
        if (!cJSON_IsString(item) || !item->valuestring) continue;
        const std::string id = item->valuestring;
        if (id == "browse" ||
            std::find(defaultHomeOrder().begin(), defaultHomeOrder().end(), id) == defaultHomeOrder().end() ||
            std::find(profile.hiddenHome.begin(), profile.hiddenHome.end(), id) != profile.hiddenHome.end())
          continue;
        profile.hiddenHome.push_back(id);
      }
    }
    const auto* rotate = cJSON_GetObjectItemCaseSensitive(const_cast<cJSON*>(row), "rotateHome");
    profile.rotateHome = !cJSON_IsFalse(rotate);
  }
  static void writePreferences(cJSON* row, const LocalProfile& profile) {
    cJSON_AddItemToObject(row, "preferencesPresent", cJSON_CreateBool(profile.preferencesPresent));
    if (!profile.preferencesPresent) return;
    cJSON_AddStringToObject(row, "startup", profile.startup.c_str());
    auto* order = cJSON_CreateArray();
    cJSON_AddItemToObject(row, "homeOrder", order);
    for (const auto& id : profile.homeOrder) cJSON_AddItemToArray(order, cJSON_CreateString(id.c_str()));
    auto* hidden = cJSON_CreateArray();
    cJSON_AddItemToObject(row, "hiddenHome", hidden);
    for (const auto& id : profile.hiddenHome) cJSON_AddItemToArray(hidden, cJSON_CreateString(id.c_str()));
    cJSON_AddItemToObject(row, "rotateHome", cJSON_CreateBool(profile.rotateHome));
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
};

}  // namespace plz
