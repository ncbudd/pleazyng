// SPDX-License-Identifier: GPL-3.0-or-later
#include "profile_credentials.hpp"

extern "C" int pleazyng_profile_credentials_set_active_profile(const char* profile_id) {
  std::lock_guard<std::mutex> lock(plz::profile_credentials::stateMutex());
  auto& state = plz::profile_credentials::activeOverride();
  state.set = true;
  state.id = profile_id && plz::profile_credentials::validProfileId(profile_id) ? profile_id : "";
  return plz::profile_credentials::validProfileId(state.id) ? 0 : -1;
}

extern "C" int pleazyng_profile_credentials_is_active(const char* profile_id) {
  std::string current;
  return profile_id && plz::profile_credentials::currentProfile(current) && current == profile_id;
}

extern "C" int pleazyng_profile_credentials_read(const char* provider, const char* legacy_leaf,
                                                   const char* removable_path, char* output, size_t capacity) {
  return plz::profile_credentials::read(provider, legacy_leaf, removable_path, output, capacity);
}

extern "C" int pleazyng_profile_credentials_write(const char* provider, const char* data, size_t size) {
  return plz::profile_credentials::write(provider, data, size);
}

extern "C" int pleazyng_profile_credentials_remove(const char* provider) {
  return plz::profile_credentials::remove(provider);
}

extern "C" int pleazyng_profile_credentials_has(const char* profile_id, const char* provider) {
  return plz::profile_credentials::has(profile_id, provider);
}

extern "C" int pleazyng_profile_credentials_purge_profile(const char* profile_id) {
  return plz::profile_credentials::purgeProfile(profile_id);
}
