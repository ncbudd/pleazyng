#include "drm_dv_connector.h"

#include <amdgpu_drm.h>
#include <drm.h>
#include <drm_mode.h>
#include <fcntl.h>
#include <unistd.h>

#include <cassert>
#include <cerrno>
#include <cstdio>
#include <cstring>

namespace {

struct Kernel {
  bool atomic = true;
  bool plus = false, bad_edid = false, hdr10_only = false;
  bool plain = false, pq = true, rgb2020 = true, rgb_control = true;
  unsigned max_depth = 12;
  bool connected = true;
  bool hdmi = true;
  bool amd = false;
  bool ps5 = false;
  bool bridge = false;
  bool hdmi14b = false;
  uint32_t device = 0;
  uint32_t port = 1;
  bool contains_connector = true;
  bool property_exists = true;
  bool low_latency = false;
  bool property_mutable = true;
  bool property_boolean = true;
  bool property_atomic = true;
  bool oversize = false;
  bool hotplug_race = false;
  bool endless_race = false;
  unsigned property_reads = 0;
  unsigned sets = 0;
} kernel;

int Ioctl(int, unsigned long request, void* argument) {
  if (request == DRM_IOCTL_AMDGPU_INFO) {
    const auto& query = *static_cast<drm_amdgpu_info*>(argument);
    assert(kernel.amd && kernel.bridge && query.query == AMDGPU_INFO_DEV_INFO);
    assert(query.return_size == sizeof(drm_amdgpu_info_device));
    if (!kernel.device) return -1;
    reinterpret_cast<drm_amdgpu_info_device*>(query.return_pointer)->device_id = kernel.device;
  } else if (request == DRM_IOCTL_VERSION) {
    auto& version = *static_cast<drm_version*>(argument);
    std::strcpy(version.name, kernel.amd ? "amdgpu" : "fixture");
    version.name_len = std::strlen(version.name);
  } else if (request == DRM_IOCTL_SET_CLIENT_CAP) {
    const auto& cap = *static_cast<drm_set_client_cap*>(argument);
    assert(cap.capability == DRM_CLIENT_CAP_ATOMIC && cap.value == 1);
    ++kernel.sets;
    if (!kernel.atomic) return -1;
  } else if (request == DRM_IOCTL_MODE_GETCONNECTOR) {
    auto& connector = *static_cast<drm_mode_get_connector*>(argument);
    assert(connector.connector_id == 44);
    assert(connector.count_modes == 1 && connector.modes_ptr != 0);
    connector.connector_type_id = kernel.port;
    connector.connection = kernel.connected ? 1 : 2;
    connector.connector_type = kernel.hdmi ? DRM_MODE_CONNECTOR_HDMIA : DRM_MODE_CONNECTOR_DisplayPort;
  } else if (request == DRM_IOCTL_MODE_OBJ_GETPROPERTIES) {
    auto& properties = *static_cast<drm_mode_obj_get_properties*>(argument);
    assert(properties.obj_id == 44 && properties.obj_type == DRM_MODE_OBJECT_CONNECTOR);
    ++kernel.property_reads;
    if (kernel.ps5 && kernel.plain) {
      if (properties.props_ptr) {
        auto* ids = reinterpret_cast<uint32_t*>(properties.props_ptr);
        auto* values = reinterpret_cast<uint64_t*>(properties.prop_values_ptr);
        for (unsigned i = 0; i < 6; ++i) ids[i] = 73 + i;
        if (kernel.plus) ids[6] = 79;
        values[2] = 900;
      }
      properties.count_props = kernel.plus ? 7 : 6;
    } else if (kernel.plain) {
      if (properties.props_ptr) {
        auto* ids = reinterpret_cast<uint32_t*>(properties.props_ptr);
        auto* values = reinterpret_cast<uint64_t*>(properties.prop_values_ptr);
        for (unsigned i = 0; i < 5; ++i) ids[i] = 74 + i;
        values[1] = 900;
      }
      properties.count_props = 5;
    } else if (kernel.plus || kernel.bridge || kernel.ps5) {
      if (properties.props_ptr) {
        auto* ids = reinterpret_cast<uint32_t*>(properties.props_ptr);
        auto* values = reinterpret_cast<uint64_t*>(properties.prop_values_ptr);
        for (unsigned i = 0; i < 3; ++i) ids[i] = 73 + i;
        values[2] = 900;
      }
      properties.count_props = 3;
    } else if (kernel.oversize) {
      properties.count_props = 1000000;
    } else if (properties.props_ptr) {
      if (kernel.endless_race || (kernel.hotplug_race && kernel.property_reads == 2)) {
        properties.count_props = 2;
      } else {
        *reinterpret_cast<uint32_t*>(properties.props_ptr) = 73;
        properties.count_props = 1;
      }
    } else {
      properties.count_props = 1;
    }
  } else if (request == DRM_IOCTL_MODE_GETPROPERTY) {
    auto& property = *static_cast<drm_mode_get_property*>(argument);
    if ((kernel.bridge || kernel.ps5) && property.prop_id == 75) {
      std::strcpy(property.name, "EDID");
      property.flags = DRM_MODE_PROP_BLOB | DRM_MODE_PROP_IMMUTABLE;
      return 0;
    }
    if (property.prop_id == 79) {
      std::strcpy(property.name, "HDR10PLUS_VSIF");
      property.flags = DRM_MODE_PROP_ATOMIC | DRM_MODE_PROP_BLOB;
      return 0;
    }
    if (kernel.plain && property.prop_id >= 76) {
      if (property.prop_id == 76) {
        std::strcpy(property.name, "max bpc");
        property.flags = DRM_MODE_PROP_RANGE;
        property.count_values = 2;
        if (property.values_ptr) {
          auto* limits = reinterpret_cast<uint64_t*>(property.values_ptr);
          limits[0] = 8;
          limits[1] = kernel.max_depth;
        }
      } else {
        std::strcpy(
            property.name, property.prop_id == 77 ? "Colorspace"
                           : kernel.rgb_control   ? "Broadcast RGB"
                                                  : "unrelated");
        property.flags = DRM_MODE_PROP_ENUM;
      }
      return 0;
    }
    if ((kernel.plus || kernel.plain) && !(kernel.ps5 && property.prop_id == 73)) {
      std::strcpy(
          property.name, property.prop_id == 73   ? "HDR10PLUS_VSIF"
                         : property.prop_id == 74 ? "HDR_OUTPUT_METADATA"
                                                  : "EDID");
      property.flags = DRM_MODE_PROP_BLOB;
      if (property.prop_id == 75 || !kernel.property_mutable) property.flags |= DRM_MODE_PROP_IMMUTABLE;
      return 0;
    }
    if (kernel.ps5 && property.prop_id == 74) {
      std::strcpy(property.name, "max bpc");
      property.flags = DRM_MODE_PROP_RANGE;
      return 0;
    }
    assert(property.prop_id == 73 || (kernel.bridge && property.prop_id == 74));
    std::strcpy(
        property.name, kernel.ps5               ? mpv::kPs5StandardDv
                       : kernel.low_latency     ? "DVBRIDGE_DV_LOW_LATENCY_LAB"
                       : kernel.property_exists ? "DVBRIDGE_DV_STANDARD_LAB"
                                                : "HDR_OUTPUT_METADATA");
    if (kernel.bridge && property.prop_id == 74) std::strcpy(property.name, "DVBRIDGE_HDR10_DEEP_COLOR");
    property.flags = DRM_MODE_PROP_RANGE | (kernel.property_atomic ? DRM_MODE_PROP_ATOMIC : 0) |
                     (kernel.property_mutable ? 0 : DRM_MODE_PROP_IMMUTABLE);
    property.count_values = 2;
    if (property.values_ptr) {
      auto* range = reinterpret_cast<uint64_t*>(property.values_ptr);
      range[0] = 0;
      range[1] = kernel.property_boolean ? 1 : 99;
    }
  } else if (request == DRM_IOCTL_MODE_GETPROPBLOB) {
    auto& blob = *static_cast<drm_mode_get_blob*>(argument);
    assert(blob.blob_id == 900);
    if (blob.data) {
      auto* p = reinterpret_cast<uint8_t*>(blob.data);
      assert(blob.length == 256);
      std::memset(p + 1, 255, 6);
      p[126] = 1;
      p[127] = kernel.bad_edid ? 6 : 5;
      const uint8_t cta[] = {2, 3, 18, 0, 0xe5, 1, 0x8b, 0x84, 0x90, 1, 0xe3, 5, 0x80, 0, 0xe3, 6, 4, 1};
      const uint8_t standard[] = {2, 3, 16, 16, 0xeb, 1, 0x46, 0xd0, 0, 0x41, 0, 130, 136, 98, 0x76, 0x8d};
      if (kernel.plain && !kernel.plus) {
        const uint8_t plain[] = {2, 3, 12, 0, 0xe3, 5, 0x80, 0, 0xe3, 6, 4, 1};
        std::memcpy(p + 128, plain, sizeof(plain));
        if (!kernel.pq) p[138] = 8;  // HLG alone cannot carry the PQ conversion.
        if (!kernel.rgb2020) p[134] = 0x40;
      } else if (kernel.plus || kernel.hdr10_only)
        std::memcpy(p + 128, cta, sizeof(cta));
      else
        std::memcpy(p + 128, standard, sizeof(standard));
      if (kernel.hdmi14b) p[137] = 0x22;
      for (int i = 128; i < 255; ++i) p[255] -= p[i];
    }
    blob.length = 256;
  } else if (request == DRM_IOCTL_MODE_GET_LEASE) {
    auto& lease = *static_cast<drm_mode_get_lease*>(argument);
    lease.count_objects = 1;
    if (lease.objects_ptr) {
      *reinterpret_cast<uint32_t*>(lease.objects_ptr) = kernel.contains_connector ? 44 : 45;
    }
  } else {
    // Any modeset, property write, set-master or other side effect is a failure.
    assert(false && "unexpected DRM ioctl");
    return -1;
  }
  return 0;
}

}  // namespace

int main() {
  const int fd = open("/dev/null", O_RDWR | O_CLOEXEC);
  assert(fd >= 0);
  unsigned probes = 0;
  auto probe = [fd, &probes](bool leased = false) {
    ++probes;
    return mpv::InspectDrmDvConnectorWithIoctl(fd, 44, leased, Ioctl);
  };
  assert(!mpv::InspectDrmDvConnector(fd, 44, false).queried);
  assert(!mpv::InspectDrmDvConnector(-1, 44, false).queried);
  assert(!mpv::InspectDrmDvConnectorWithIoctl(fd, 0, false, Ioctl).queried);
  auto result = probe();
  assert(result.can_request_standard_dv_lease() && !result.connector_leased);
  assert(result.driver == "fixture" && result.standard_dv_property == 73);
  result = probe(true);
  assert(result.connector_leased && result.can_request_standard_dv_lease());
  kernel.low_latency = true;
  result = probe(true);
  assert(result.can_request_standard_dv_lease() && result.low_latency_property == 73 && !result.standard_dv_property);
  kernel.low_latency = false;
  kernel.contains_connector = false;
  result = probe(true);
  assert(!result.connector_leased && result.error == "requested-connector-not-in-lease");
  kernel = {};
  kernel.atomic = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.connected = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.hdmi = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel.amd = true;
  assert(!probe().can_request_standard_dv_lease());
  kernel.bridge = true;
  assert(!probe().can_request_standard_dv_lease());  // GPU query failed
  assert(probe().error == "ps5-pro-bridge-rejected");
  kernel.device = 0x13db;
  assert(!probe().can_request_standard_dv_lease());
  kernel.device = 0x13da;
  kernel.port = 2;
  assert(!probe().can_request_standard_dv_lease());
  kernel.port = 1;
  assert(probe(true).can_request_standard_dv_lease() && probe().ps5_edid_blob == 900);
  assert(probe().ps5_pro_bridge);
  kernel.hdmi14b = true;
  assert(!probe().can_request_video_lease());
  kernel.hdmi14b = false;
  kernel.bad_edid = true;
  assert(!probe().can_request_video_lease());
  kernel.bad_edid = false;
  kernel.hdr10_only = true;
  assert(!probe().can_request_video_lease());
  kernel.hdr10_only = false;
  kernel.property_boolean = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel.property_boolean = true;
  kernel.bridge = false;
  kernel.ps5 = true;
  assert(probe(true).can_request_standard_dv_lease() && probe(true).ps5_edid_blob == 900);
  assert(!probe().ps5_pro_bridge);
  kernel.hdmi14b = true;
  assert(probe().can_request_standard_dv_lease());
  kernel.hdmi14b = false;
  kernel.hdr10_only = true;
  assert(!probe().can_request_video_lease());
  kernel.plain = true;
  result = probe(true);
  assert(result.can_request_video_lease() && !result.can_request_standard_dv_lease());
  assert(result.ps5_edid_blob == 900 && result.static_only() && result.hdr10_property == 74);
  kernel.rgb_control = false;
  assert(!probe().can_request_video_lease());
  kernel.rgb_control = true;
  kernel.max_depth = 8;
  assert(!probe().can_request_video_lease());
  kernel.max_depth = 10;
  kernel.plus = true;
  result = probe(true);
  assert(result.hdr10plus_property == 79 && !result.static_only() && !result.can_request_standard_dv_lease());
  kernel.bad_edid = true;
  assert(!probe().can_request_video_lease());
  kernel.bad_edid = kernel.plus = kernel.plain = kernel.hdr10_only = false;
  kernel.property_mutable = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel.property_mutable = true;
  kernel.amd = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.property_exists = false;
  assert(probe().queried && !probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.property_mutable = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.property_atomic = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.property_boolean = false;
  assert(!probe().can_request_standard_dv_lease());
  kernel = {};
  kernel.oversize = true;
  assert(probe().error == "connector-properties-unstable");
  kernel = {};
  kernel.hotplug_race = true;
  assert(probe().can_request_standard_dv_lease() && kernel.property_reads == 4);
  kernel = {};
  kernel.endless_race = true;
  assert(!probe().queried && kernel.property_reads == 8);
  kernel = {};
  kernel.plus = true;
  result = probe();
  assert(
      result.can_request_video_lease() && !result.can_request_standard_dv_lease() && result.hdr10plus_property == 73);
  kernel.bad_edid = true;
  assert(!probe().can_request_video_lease());
  kernel.bad_edid = false;
  kernel.property_mutable = false;
  assert(!probe().can_request_video_lease());
  kernel = {};
  kernel.plain = true;
  result = probe(true);
  assert(result.can_request_video_lease() && result.static_only() && !result.can_request_standard_dv_lease());
  assert(result.hdr10_property == 74 && result.hdmi_edid_blob == 900 && !result.ps5_edid_blob);
  kernel.pq = false;
  assert(!probe().can_request_video_lease());
  kernel.pq = true;
  kernel.rgb2020 = false;
  assert(!probe().can_request_video_lease());
  kernel.rgb2020 = true;
  kernel.rgb_control = false;
  assert(!probe().can_request_video_lease());
  kernel.rgb_control = true;
  kernel.max_depth = 8;
  assert(!probe().can_request_video_lease());
  kernel.max_depth = 10;
  assert(probe().can_request_video_lease());
  kernel.bad_edid = true;
  assert(!probe().can_request_video_lease());
  close(fd);
  std::printf("DRM connector query: %u simulated probes passed (no output writes)\n", probes);
}
