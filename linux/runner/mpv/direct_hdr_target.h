#ifndef PLEAZYNG_DIRECT_HDR_TARGET_H_
#define PLEAZYNG_DIRECT_HDR_TARGET_H_

#include <optional>

#include "hdr_metadata.h"
#include "wayland_drm_lease.h"

namespace mpv {

// Discovery and admission must agree about which output would be leased.
// This is a candidate only. The granted descriptor, mode, sink and matching
// frame still pass through the atomic presenter before any signal is reported.
inline std::optional<DrmLeaseTarget> DirectHdrTarget(
    const std::vector<DrmLeaseOffer>& offers, OutputHdrPolicy policy, const char* preferred, bool compositor_active) {
  if (policy == OutputHdrPolicy::kSdr) return std::nullopt;
  std::optional<DrmLeaseTarget> target;
  for (const auto& offer : offers) {
    if (!offer.driver.can_request_video_lease() || (preferred && offer.name != preferred)) continue;
    if (!preferred && offer.driver.static_only() && compositor_active) continue;
    if (target) return std::nullopt;
    target = offer.target;
  }
  return target;
}

}  // namespace mpv

#endif
