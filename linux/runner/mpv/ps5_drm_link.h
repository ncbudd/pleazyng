// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <amdgpu_drm.h>

#include "drm_dv_connector.h"

namespace mpv {

inline constexpr char kBridgeStandardDv[] = "DVBRIDGE_DV_STANDARD_LAB";
inline constexpr char kBridgeDeepColor[] = "DVBRIDGE_HDR10_DEEP_COLOR";

// dangerouslaser/linux-ps5 b67d95f52056 uses the native HDMI property
// pair on the PS5 Pro's internal DP-1. Call only after validating the
// amdgpu driver and DP connector on this same DRM descriptor. The device
// and port are additional restrictions, never sufficient to enable DV.
inline bool IsPs5ProBridgePort(int fd, uint32_t port, DrmIoctl call) {
  if (port != 1) return false;
  drm_amdgpu_info_device device{};
  drm_amdgpu_info query{};
  query.query = AMDGPU_INFO_DEV_INFO;
  query.return_pointer = reinterpret_cast<uintptr_t>(&device);
  query.return_size = sizeof(device);
  return call(fd, DRM_IOCTL_AMDGPU_INFO, &query) == 0 && device.device_id == 0x13da;
}

}  // namespace mpv
