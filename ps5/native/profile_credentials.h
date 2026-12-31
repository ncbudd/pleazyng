// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Selects the profile whose provider credentials are active. NULL blocks
// credential access until a valid profile can be loaded.
int pleazyng_profile_credentials_set_active_profile(const char *profile_id);

// A profile switch can rebind the provider store before the UI commits.
int pleazyng_profile_credentials_is_active(const char *profile_id);

// Reads one encrypted provider record. Returns 1 when data was read, 0 when
// the profile has no record, and -1 for corrupt, locked, or invalid storage.
// Legacy internal and removable-media config is claimed by the first profile
// that loads it and migrated into the encrypted profile store.
int pleazyng_profile_credentials_read(const char *provider, const char *legacy_leaf,
                                      const char *removable_path, char *output, size_t capacity);

// Writes or removes one profile-owned provider record. Returns 0 on success.
int pleazyng_profile_credentials_write(const char *provider, const char *data, size_t size);
int pleazyng_profile_credentials_remove(const char *provider);

// Reports whether a profile has a stored record for a provider. Corrupt
// records still report present so the UI can offer reauthentication.
int pleazyng_profile_credentials_has(const char *profile_id, const char *provider);
int pleazyng_profile_credentials_purge_profile(const char *profile_id);

#ifdef __cplusplus
}
#endif
