// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "profile_credentials.h"

#include <fcntl.h>
#include <dirent.h>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <cctype>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <iterator>
#include <mutex>
#include <string>
#include <vector>

#include "cJSON.h"
#include "evo_data_path.h"

namespace plz::profile_credentials {

constexpr size_t maxPlainBytes = 8192;
constexpr size_t maxStoredBytes = maxPlainBytes + 7 + 12 + 16;

struct ActiveProfileOverride {
  bool set = false;
  std::string id;
};

inline std::mutex& stateMutex() {
  static std::mutex value;
  return value;
}

inline ActiveProfileOverride& activeOverride() {
  static ActiveProfileOverride value;
  return value;
}

inline bool validPart(const char* value) {
  if (!value || !*value || std::strlen(value) > 64) return false;
  for (const unsigned char* p = reinterpret_cast<const unsigned char*>(value); *p; ++p)
    if (!(std::islower(*p) || std::isdigit(*p) || *p == '-' || *p == '_')) return false;
  return value[0] != '-' && value[0] != '_' && value[std::strlen(value) - 1] != '-' &&
         value[std::strlen(value) - 1] != '_';
}

inline bool validProfileId(const std::string& id) {
  if (id == "default") return true;
  return id.size() == 32 &&
         std::all_of(id.begin(), id.end(), [](unsigned char c) { return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'); });
}

inline std::string dataPath(const char* leaf) {
  const char* path = evo_data_path(leaf);
  return path ? std::string(path) : std::string();
}

inline int readFile(const std::string& path, size_t limit, std::vector<uint8_t>& data, bool requirePrivate = true) {
  data.clear();
  if (path.empty()) return -1;
  int fd = open(path.c_str(), O_RDONLY | O_NOFOLLOW);
  if (fd < 0) return errno == ENOENT ? 0 : -1;
  struct stat info{};
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) || (requirePrivate && (info.st_mode & 0077) != 0) ||
      info.st_size < 0 ||
      static_cast<uint64_t>(info.st_size) > limit) {
    close(fd);
    return -1;
  }
  data.resize(static_cast<size_t>(info.st_size));
  size_t offset = 0;
  while (offset < data.size()) {
    ssize_t count = read(fd, data.data() + offset, data.size() - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) {
      close(fd);
      data.clear();
      return -1;
    }
    offset += static_cast<size_t>(count);
  }
  if (close(fd) != 0) {
    data.clear();
    return -1;
  }
  return 1;
}

inline bool writeAtomic(const std::string& path, const uint8_t* data, size_t size) {
  if (path.empty() || (!data && size)) return false;
  std::array<uint8_t, 8> random{};
  if (RAND_bytes(random.data(), random.size()) != 1) return false;
  static constexpr char hex[] = "0123456789abcdef";
  std::string suffix;
  for (uint8_t value : random) {
    suffix += hex[value >> 4];
    suffix += hex[value & 0x0f];
  }
  const std::string temporary = path + ".tmp-" + std::to_string(static_cast<long long>(getpid())) + "-" + suffix;
  int fd = open(temporary.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  if (fd < 0) return false;
  bool okay = fchmod(fd, 0600) == 0;
  size_t offset = 0;
  while (okay && offset < size) {
    ssize_t count = write(fd, data + offset, size - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) {
      okay = false;
      break;
    }
    offset += static_cast<size_t>(count);
  }
  if (okay) okay = fsync(fd) == 0;
  if (close(fd) != 0) okay = false;
  if (okay) okay = rename(temporary.c_str(), path.c_str()) == 0;
  if (okay) {
    const size_t slash = path.find_last_of('/');
    const std::string parent = slash == std::string::npos ? "." : (slash == 0 ? "/" : path.substr(0, slash));
    int directory = open(parent.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (directory < 0 || fsync(directory) != 0) okay = false;
    if (directory >= 0 && close(directory) != 0) okay = false;
  }
  if (!okay) std::remove(temporary.c_str());
  return okay;
}

inline std::string credentialDirectory() {
  return dataPath("pleazyng-profile-credentials");
}

inline bool ensureDirectory() {
  const std::string directory = credentialDirectory();
  if (directory.empty()) return false;
  if (mkdir(directory.c_str(), 0700) != 0 && errno != EEXIST) return false;
  struct stat info{};
  return lstat(directory.c_str(), &info) == 0 && S_ISDIR(info.st_mode) && chmod(directory.c_str(), 0700) == 0;
}

inline std::string credentialPath(const std::string& profile, const char* provider) {
  if (!validProfileId(profile) || !validPart(provider)) return {};
  return credentialDirectory() + "/" + profile + "." + provider + ".enc";
}

inline std::string claimPath(const char* provider) {
  if (!validPart(provider)) return {};
  return credentialDirectory() + "/legacy-" + provider + ".claim";
}

inline const char* legacyLeafFor(const char* provider) {
  if (!provider) return nullptr;
  if (std::strcmp(provider, "plex") == 0) return "plex.conf";
  if (std::strcmp(provider, "emby") == 0) return "emby.conf";
  if (std::strcmp(provider, "jellyfin") == 0) return "jellyfin.conf";
  return nullptr;
}

inline bool validLegacyLeaf(const char* value) {
  if (!value || !*value || std::strlen(value) > 96 || std::strchr(value, '/') || std::strchr(value, '\\')) return false;
  for (const unsigned char* p = reinterpret_cast<const unsigned char*>(value); *p; ++p)
    if (!(std::islower(*p) || std::isdigit(*p) || *p == '-' || *p == '_' || *p == '.')) return false;
  return true;
}

inline bool currentProfile(std::string& id) {
  {
    std::lock_guard<std::mutex> lock(stateMutex());
    if (activeOverride().set) {
      id = activeOverride().id;
      return validProfileId(id);
    }
  }
  const std::string path = dataPath("pleazyng-profiles.json");
  std::vector<uint8_t> bytes;
  int result = readFile(path, 1024 * 1024, bytes);
  if (result == 0) {
    id = "default";
    return true;
  }
  if (result < 0 || bytes.empty()) return false;
  cJSON* root = cJSON_ParseWithLength(reinterpret_cast<const char*>(bytes.data()), bytes.size());
  if (!cJSON_IsObject(root)) {
    cJSON_Delete(root);
    return false;
  }
  cJSON* active = cJSON_GetObjectItemCaseSensitive(root, "activeId");
  cJSON* rows = cJSON_GetObjectItemCaseSensitive(root, "profiles");
  id = cJSON_IsString(active) && active->valuestring ? active->valuestring : "";
  bool exists = false;
  if (validProfileId(id) && cJSON_IsArray(rows) && cJSON_GetArraySize(rows) <= 16) {
    for (cJSON* row = rows->child; row; row = row->next) {
      cJSON* rowId = cJSON_GetObjectItemCaseSensitive(row, "id");
      if (cJSON_IsString(rowId) && rowId->valuestring && id == rowId->valuestring) exists = true;
    }
  }
  cJSON_Delete(root);
  return exists;
}

inline bool loadKey(std::array<uint8_t, 32>& key, bool create) {
  const std::string path = dataPath("pleazyng-profile-credential-key.bin");
  std::vector<uint8_t> bytes;
  int result = readFile(path, key.size(), bytes);
  if (result == 1) {
    if (bytes.size() != key.size()) {
      OPENSSL_cleanse(bytes.data(), bytes.size());
      return false;
    }
    std::copy(bytes.begin(), bytes.end(), key.begin());
    OPENSSL_cleanse(bytes.data(), bytes.size());
    return true;
  }
  if (result < 0 || !create || !ensureDirectory() || RAND_bytes(key.data(), key.size()) != 1) return false;
  int fd = open(path.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  if (fd < 0 && errno == EEXIST) {
    OPENSSL_cleanse(key.data(), key.size());
    std::vector<uint8_t> existing;
    if (readFile(path, key.size(), existing) != 1 || existing.size() != key.size()) return false;
    std::copy(existing.begin(), existing.end(), key.begin());
    OPENSSL_cleanse(existing.data(), existing.size());
    return true;
  }
  if (fd < 0) {
    OPENSSL_cleanse(key.data(), key.size());
    return false;
  }
  bool okay = fchmod(fd, 0600) == 0;
  size_t offset = 0;
  while (okay && offset < key.size()) {
    ssize_t count = ::write(fd, key.data() + offset, key.size() - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) { okay = false; break; }
    offset += static_cast<size_t>(count);
  }
  if (okay) okay = fsync(fd) == 0;
  if (close(fd) != 0) okay = false;
  if (!okay) std::remove(path.c_str());
  OPENSSL_cleanse(key.data(), key.size());
  if (!okay) return false;
  std::vector<uint8_t> stored;
  if (readFile(path, key.size(), stored) != 1 || stored.size() != key.size()) {
    OPENSSL_cleanse(stored.data(), stored.size());
    return false;
  }
  std::copy(stored.begin(), stored.end(), key.begin());
  OPENSSL_cleanse(stored.data(), stored.size());
  return true;
}

inline std::string aad(const std::string& profile, const char* provider) {
  return profile + "/" + provider;
}

inline bool encrypt(const std::string& profile, const char* provider, const uint8_t* plain, size_t size,
                    std::vector<uint8_t>& output) {
  if (size > maxPlainBytes || (!plain && size) || !ensureDirectory()) return false;
  std::array<uint8_t, 32> key{};
  std::array<uint8_t, 12> nonce{};
  std::array<uint8_t, 16> tag{};
  if (!loadKey(key, true) || RAND_bytes(nonce.data(), nonce.size()) != 1) {
    OPENSSL_cleanse(key.data(), key.size());
    return false;
  }
  std::vector<uint8_t> cipher(size + 16);
  EVP_CIPHER_CTX* context = EVP_CIPHER_CTX_new();
  const std::string associated = aad(profile, provider);
  int out = 0, final = 0;
  bool okay = context && EVP_EncryptInit_ex(context, EVP_aes_256_gcm(), nullptr, nullptr, nullptr) == 1 &&
              EVP_CIPHER_CTX_ctrl(context, EVP_CTRL_GCM_SET_IVLEN, static_cast<int>(nonce.size()), nullptr) == 1 &&
              EVP_EncryptInit_ex(context, nullptr, nullptr, key.data(), nonce.data()) == 1 &&
              EVP_EncryptUpdate(context, nullptr, &out, reinterpret_cast<const uint8_t*>(associated.data()),
                                static_cast<int>(associated.size())) == 1 &&
              EVP_EncryptUpdate(context, cipher.data(), &out, plain ? plain : reinterpret_cast<const uint8_t*>(""),
                                static_cast<int>(size)) == 1 &&
              EVP_EncryptFinal_ex(context, cipher.data() + out, &final) == 1 &&
              EVP_CIPHER_CTX_ctrl(context, EVP_CTRL_GCM_GET_TAG, static_cast<int>(tag.size()), tag.data()) == 1;
  if (context) EVP_CIPHER_CTX_free(context);
  OPENSSL_cleanse(key.data(), key.size());
  if (!okay) return false;
  cipher.resize(static_cast<size_t>(out + final));
  static constexpr uint8_t header[] = {'P', 'L', 'Z', 'P', 'C', '1', '\n'};
  output.assign(std::begin(header), std::end(header));
  output.insert(output.end(), nonce.begin(), nonce.end());
  output.insert(output.end(), tag.begin(), tag.end());
  output.insert(output.end(), cipher.begin(), cipher.end());
  OPENSSL_cleanse(cipher.data(), cipher.size());
  return true;
}

inline bool decrypt(const std::string& profile, const char* provider, const std::vector<uint8_t>& input,
                    std::vector<uint8_t>& plain) {
  static constexpr uint8_t header[] = {'P', 'L', 'Z', 'P', 'C', '1', '\n'};
  if (input.size() < sizeof(header) + 28 || input.size() > maxStoredBytes ||
      !std::equal(std::begin(header), std::end(header), input.begin())) return false;
  std::array<uint8_t, 32> key{};
  if (!loadKey(key, false)) return false;
  const uint8_t* nonce = input.data() + sizeof(header);
  const uint8_t* tag = nonce + 12;
  const uint8_t* cipher = tag + 16;
  const size_t cipherSize = input.size() - sizeof(header) - 28;
  plain.assign(cipherSize + 1, 0);
  EVP_CIPHER_CTX* context = EVP_CIPHER_CTX_new();
  const std::string associated = aad(profile, provider);
  int out = 0, final = 0;
  bool okay = context && EVP_DecryptInit_ex(context, EVP_aes_256_gcm(), nullptr, nullptr, nullptr) == 1 &&
              EVP_CIPHER_CTX_ctrl(context, EVP_CTRL_GCM_SET_IVLEN, 12, nullptr) == 1 &&
              EVP_DecryptInit_ex(context, nullptr, nullptr, key.data(), nonce) == 1 &&
              EVP_DecryptUpdate(context, nullptr, &out, reinterpret_cast<const uint8_t*>(associated.data()),
                                static_cast<int>(associated.size())) == 1 &&
              EVP_DecryptUpdate(context, plain.data(), &out, cipher, static_cast<int>(cipherSize)) == 1 &&
              EVP_CIPHER_CTX_ctrl(context, EVP_CTRL_GCM_SET_TAG, 16, const_cast<uint8_t*>(tag)) == 1 &&
              EVP_DecryptFinal_ex(context, plain.data() + out, &final) == 1;
  if (context) EVP_CIPHER_CTX_free(context);
  OPENSSL_cleanse(key.data(), key.size());
  if (!okay) {
    OPENSSL_cleanse(plain.data(), plain.size());
    plain.clear();
    return false;
  }
  plain.resize(static_cast<size_t>(out + final));
  return true;
}

inline int copyOut(std::vector<uint8_t>& bytes, char* output, size_t capacity) {
  const bool okay = output && capacity && bytes.size() < capacity && bytes.size() <= maxPlainBytes;
  if (okay) {
    if (!bytes.empty()) std::memcpy(output, bytes.data(), bytes.size());
    output[bytes.size()] = '\0';
  }
  if (!bytes.empty()) OPENSSL_cleanse(bytes.data(), bytes.size());
  return okay ? 1 : -1;
}

inline int readClaim(const char* provider, std::string& owner) {
  std::vector<uint8_t> bytes;
  int result = readFile(claimPath(provider), 80, bytes);
  if (result != 1) return result;
  owner.assign(bytes.begin(), bytes.end());
  while (!owner.empty() && (owner.back() == '\n' || owner.back() == '\r')) owner.pop_back();
  return validProfileId(owner) ? 1 : -1;
}

inline int claimLegacy(const char* provider, const std::string& profile) {
  if (!ensureDirectory() || !validProfileId(profile)) return -1;
  const std::string path = claimPath(provider);
  const std::string claim = profile + "\n";
  int fd = open(path.c_str(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
  if (fd < 0) {
    if (errno != EEXIST) return -1;
    std::string owner;
    const int result = readClaim(provider, owner);
    return result == 1 && owner == profile ? 1 : result;
  }
  bool okay = fchmod(fd, 0600) == 0;
  size_t offset = 0;
  while (okay && offset < claim.size()) {
    ssize_t count = ::write(fd, claim.data() + offset, claim.size() - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) { okay = false; break; }
    offset += static_cast<size_t>(count);
  }
  if (okay) okay = fsync(fd) == 0;
  if (close(fd) != 0) okay = false;
  if (!okay) return -1;
  const size_t slash = path.find_last_of('/');
  const std::string parent = slash == std::string::npos ? "." : path.substr(0, slash);
  int directory = open(parent.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
  if (directory < 0 || fsync(directory) != 0) okay = false;
  if (directory >= 0 && close(directory) != 0) okay = false;
  return okay ? 1 : -1;
}

inline int removeLegacyForProfile(const char* provider, const char* legacyLeaf,
                                  const std::string& profile) {
  if (!legacyLeaf || !validLegacyLeaf(legacyLeaf)) return 0;
  std::string owner;
  const int claimStatus = readClaim(provider, owner);
  if (claimStatus < 0) return -1;
  if (claimStatus == 0 || owner != profile) return 0;
  const std::string path = dataPath(legacyLeaf);
  if (path.empty() || (std::remove(path.c_str()) != 0 && errno != ENOENT)) return -1;
  return 0;
}

inline int read(const char* provider, const char* legacyLeaf, const char* removablePath,
                char* output, size_t capacity) {
  if (!validPart(provider) || !output || !capacity) return -1;
  output[0] = '\0';
  std::string profile;
  if (!currentProfile(profile)) return -1;
  std::vector<uint8_t> stored, plain;
  int result = readFile(credentialPath(profile, provider), maxStoredBytes, stored);
  if (result == 1) {
    if (!decrypt(profile, provider, stored, plain)) return -1;
    if (removeLegacyForProfile(provider, legacyLeaf, profile) != 0) {
      if (!plain.empty()) OPENSSL_cleanse(plain.data(), plain.size());
      return -1;
    }
    return copyOut(plain, output, capacity);
  }
  if (result < 0) return -1;

  std::vector<uint8_t> legacy;
  std::string legacyPath;
  bool internal = false;
  std::string claimOwner;
  int claimStatus = readClaim(provider, claimOwner);
  if (claimStatus < 0) return -1;
  if (claimStatus == 1 && claimOwner != profile) return 0;
  if (legacyLeaf && validLegacyLeaf(legacyLeaf)) {
    legacyPath = dataPath(legacyLeaf);
    result = readFile(legacyPath, maxPlainBytes, legacy, false);
    internal = result == 1;
  } else {
    result = 0;
  }
  if (result == 0 && removablePath && *removablePath)
    result = readFile(removablePath, maxPlainBytes, legacy, false);
  if (result <= 0) return result;
  if (claimStatus == 0) {
    claimStatus = claimLegacy(provider, profile);
    if (claimStatus < 0) {
      if (!legacy.empty()) OPENSSL_cleanse(legacy.data(), legacy.size());
      return -1;
    }
    std::string owner;
    if (readClaim(provider, owner) != 1 || owner != profile) {
      if (!legacy.empty()) OPENSSL_cleanse(legacy.data(), legacy.size());
      return 0;
    }
  }
  if (!encrypt(profile, provider, legacy.data(), legacy.size(), stored) ||
      !writeAtomic(credentialPath(profile, provider), stored.data(), stored.size())) {
    if (!legacy.empty()) OPENSSL_cleanse(legacy.data(), legacy.size());
    return -1;
  }
  if (internal && !legacyPath.empty() && std::remove(legacyPath.c_str()) != 0 && errno != ENOENT) {
    if (!legacy.empty()) OPENSSL_cleanse(legacy.data(), legacy.size());
    return -1;
  }
  return copyOut(legacy, output, capacity);
}

inline int write(const char* provider, const char* data, size_t size) {
  if (!validPart(provider) || (!data && size) || size > maxPlainBytes) return -1;
  std::string profile;
  if (!currentProfile(profile)) return -1;
  std::string owner;
  int claimStatus = readClaim(provider, owner);
  if (claimStatus < 0) return -1;
  if (claimStatus == 0 && claimLegacy(provider, profile) < 0) return -1;
  std::vector<uint8_t> stored;
  if (!encrypt(profile, provider, reinterpret_cast<const uint8_t*>(data), size, stored)) return -1;
  if (!writeAtomic(credentialPath(profile, provider), stored.data(), stored.size())) return -1;
  return removeLegacyForProfile(provider, legacyLeafFor(provider), profile);
}

inline int remove(const char* provider) {
  if (!validPart(provider)) return -1;
  std::string profile;
  if (!currentProfile(profile)) return -1;
  std::string owner;
  const int claimStatus = readClaim(provider, owner);
  if (claimStatus < 0) return -1;
  if (claimStatus == 0) {
    if (claimLegacy(provider, profile) < 0) return -1;
    if (readClaim(provider, owner) != 1) return -1;
  }
  if (owner == profile) {
    if (const char* leaf = legacyLeafFor(provider)) {
      const std::string legacy = dataPath(leaf);
      if (!legacy.empty() && std::remove(legacy.c_str()) != 0 && errno != ENOENT) return -1;
    }
  }
  const std::string path = credentialPath(profile, provider);
  if (path.empty() || (std::remove(path.c_str()) != 0 && errno != ENOENT)) return -1;
  return 0;
}

inline int has(const char* profile, const char* provider) {
  if (!profile || !validProfileId(profile) || !validPart(provider)) return -1;
  struct stat info{};
  if (lstat(credentialPath(profile, provider).c_str(), &info) == 0)
    return S_ISREG(info.st_mode) && (info.st_mode & 0077) == 0 ? 1 : -1;
  return errno == ENOENT ? 0 : -1;
}

inline int purgeProfile(const char* profile) {
  if (!profile || !validProfileId(profile)) return -1;
  const std::string directory = credentialDirectory();
  DIR* stream = opendir(directory.c_str());
  if (!stream) return errno == ENOENT ? 0 : -1;
  const std::string prefix = std::string(profile) + ".";
  bool okay = true;
  while (dirent* entry = readdir(stream)) {
    const std::string name = entry->d_name;
    if (name.size() <= prefix.size() + 4 || name.compare(0, prefix.size(), prefix) != 0 ||
        name.compare(name.size() - 4, 4, ".enc") != 0) continue;
    const std::string provider = name.substr(prefix.size(), name.size() - prefix.size() - 4);
    if (!validPart(provider.c_str())) { okay = false; continue; }
    const std::string path = directory + "/" + name;
    struct stat info{};
    if (lstat(path.c_str(), &info) != 0) {
      if (errno != ENOENT) okay = false;
      continue;
    }
    if (!S_ISREG(info.st_mode) || (info.st_mode & 0077) != 0 || std::remove(path.c_str()) != 0) okay = false;
  }
  if (closedir(stream) != 0) okay = false;
  static constexpr const char* providers[] = {"plex", "emby", "jellyfin"};
  for (const char* provider : providers) {
    std::string owner;
    const int claimStatus = readClaim(provider, owner);
    if (claimStatus < 0) { okay = false; continue; }
    if (claimStatus != 1 || owner != profile) continue;
    const char* leaf = legacyLeafFor(provider);
    if (!leaf) continue;
    const std::string legacy = dataPath(leaf);
    if (!legacy.empty() && std::remove(legacy.c_str()) != 0 && errno != ENOENT) okay = false;
  }
  if (okay) {
    int fd = open(directory.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (fd < 0 || fsync(fd) != 0) okay = false;
    if (fd >= 0 && close(fd) != 0) okay = false;
  }
  return okay ? 0 : -1;
}

}  // namespace plz::profile_credentials
