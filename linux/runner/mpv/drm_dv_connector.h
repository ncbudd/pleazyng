#ifndef PLEAZYNG_DRM_DV_CONNECTOR_H_
#define PLEAZYNG_DRM_DV_CONNECTOR_H_

#include <cstdint>
#include <string>

namespace mpv {

// The PS5's internal DP-to-HDMI converter owns a dedicated atomic switch.
// Never infer HDMI transport from a DisplayPort sink's EDID alone.
inline constexpr char kPs5StandardDv[] = "PS5_HDMI_DV_STANDARD";

// Observations about one connector on one *specific* descriptor. A property
// being present is not an accepted atomic transaction or a DV output claim.
struct DrmDvConnector {
  bool queried = false;
  bool atomic_client = false;
  bool connected_hdmi = false;
  bool connector_leased = false;
  uint64_t device = 0;
  uint32_t connector = 0;
  uint32_t standard_dv_property = 0;
  uint32_t low_latency_property = 0;
  std::string driver;
  std::string error;

  uint32_t hdr10plus_property = 0;
  // Track the PS5 TV through offer, grant and initial modeset. A different
  // EDID needs a fresh admission even when the DP connector ID is unchanged.
  uint32_t ps5_edid_blob = 0;
  uint32_t hdmi_edid_blob = 0;
  uint32_t hdr10_property = 0;
  bool ps5_pro_bridge = false;

  bool can_request_video_lease() const {
    return can_request_standard_dv_lease() ||
           (queried && atomic_client && connected_hdmi &&
            (hdr10plus_property || (hdr10_property && (hdmi_edid_blob || ps5_edid_blob))));
  }

  bool static_only() const {
    return hdr10_property && !hdr10plus_property && !standard_dv_property && !low_latency_property;
  }

  bool can_request_standard_dv_lease() const {
    return queried && atomic_client && connected_hdmi && (standard_dv_property || low_latency_property);
  }
};

// Read-only KMS inspection, except for enabling atomic properties on this
// client's descriptor. Never acquires DRM master, changes a connector property,
// forces an EDID probe, or opens an arbitrary /dev/dri node.
DrmDvConnector InspectDrmDvConnector(int fd, uint32_t connector, bool require_lease);

// The syscall seam exercises the real UAPI structures and hotplug/count races
// without pretending a fake DRM device is physical output evidence.
using DrmIoctl = int (*)(int, unsigned long, void*);
DrmDvConnector InspectDrmDvConnectorWithIoctl(int fd, uint32_t connector, bool require_lease, DrmIoctl ioctl);

}  // namespace mpv
#endif
