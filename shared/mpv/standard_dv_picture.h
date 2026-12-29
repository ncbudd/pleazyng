// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstring>
#include "pleazyng_standard_dv_frame.h"

namespace mpv {

// Compare only fields consumed by the renderer. Unused array tails and ABI
// padding are not part of a picture's identity.
inline bool SameDvPicture(const pleazyng_standard_dv_frame& a, const pleazyng_standard_dv_frame& b) {
  return a.sequence == b.sequence && a.pts_ns == b.pts_ns && a.size == b.size && a.version == b.version &&
         a.width == b.width && a.height == b.height && a.flags == b.flags &&
         a.source_min_pq == b.source_min_pq && a.source_max_pq == b.source_max_pq &&
         a.source_diagonal == b.source_diagonal && a.trim_count == b.trim_count &&
         a.trim_count <= PLEAZYNG_STANDARD_DV_MAX_TRIMS &&
         !std::memcmp(a.level1, b.level1, sizeof(a.level1)) &&
         !std::memcmp(a.opponent_to_rgb_q13, b.opponent_to_rgb_q13, sizeof(a.opponent_to_rgb_q13)) &&
         !std::memcmp(a.rgb_to_lms_q14, b.rgb_to_lms_q14, sizeof(a.rgb_to_lms_q14)) &&
         (!(a.flags & PLEAZYNG_STANDARD_DV_ACTIVE_AREA) ||
          !std::memcmp(a.active_area, b.active_area, sizeof(a.active_area))) &&
         !std::memcmp(a.trims, b.trims, a.trim_count * sizeof(a.trims[0]));
}

}  // namespace mpv
