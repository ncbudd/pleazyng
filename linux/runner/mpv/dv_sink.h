// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <optional>

namespace mpv {

// Mapping from linear Rec.2020 into the sink's RGB coordinates (D65).
struct DvTarget {
  int peak_pq = 0;
  std::array<float, 9> gamut{};
};

struct DvSink {
  bool standard = false;
  DvTarget low_latency;
  int hdr10plus_version = -1;
  bool pq_rgb = false;
  bool hdmi14b = false;
  unsigned dm_version = 0;
};

// Derive the display's gamut boundary from barycentric coordinates in
// XYZ. White must be inside the triangle, and no primary can be imaginary.
inline bool DvGamutFromPrimaries(const float (&x)[3], const float (&y)[3], DvTarget& target) {
  for (int i = 0; i < 3; ++i)
    if (!std::isfinite(x[i]) || !std::isfinite(y[i]) || x[i] < 0 || y[i] <= 0) return false;
  for (int i = 0; i < 3; ++i)
    if (x[i] + y[i] > 1.006f) return false;
  const float xyz[3][3] = {{.636958f, .144617f, .168881f}, {.262700f, .677998f, .059302f}, {0.f, .028073f, 1.060985f}};
  for (int i = 0; i < 3; ++i) {
    int a = (i + 1) % 3, b = (i + 2) % 3;
    float dx = y[a] - y[b], dy = x[b] - x[a], d = x[a] * y[b] - y[a] * x[b];
    if (dx * x[i] + dy * y[i] + d < .12f) return false;
    float white = 0;
    for (int c = 0; c < 3; ++c) {
      float t = (dx + d) * xyz[0][c] + (dy + d) * xyz[1][c] + d * xyz[2][c];
      target.gamut[3 * i + c] = t;
      white += t;
    }
    if (white < .01f) return false;
    for (int c = 0; c < 3; ++c) target.gamut[3 * i + c] /= white;
  }
  return true;
}

inline bool DvGamut(const uint8_t* v, DvTarget& target) {
  const float x[] = {0.625f + (v[5] >> 3) / 256.f, (v[3] >> 1) / 256.f, 0.125f + (v[5] & 7) / 256.f};
  const float y[] = {0.25f + (v[6] >> 3) / 256.f, 0.5f + (v[4] >> 1) / 256.f, 0.03125f + (v[6] & 7) / 256.f};
  return DvGamutFromPrimaries(x, y, target);
}

// Validate the EDID and parse independent Dolby and HDR10+ capabilities. Earlier
// revisions keep their Standard route. Never infer a target from HDR10.
inline std::optional<DvSink> ParseDvSink(const uint8_t* edid, size_t size) {
  constexpr uint8_t header[] = {0, 255, 255, 255, 255, 255, 255, 0};
  if (!edid || size < 256 || size > 4096 || std::memcmp(edid, header, sizeof(header)) || size != (1u + edid[126]) * 128)
    return {};
  std::optional<DvSink> sink;
  bool pq = false, rgb2020 = false, vendor_seen = false;
  int version_plus = -1;
  for (size_t offset = 0; offset < size; offset += 128) {
    const uint8_t* block = edid + offset;
    uint8_t checksum = 0;
    for (int i = 0; i < 128; ++i) checksum += block[i];
    if (checksum) return {};
    if (!offset || block[0] != 2 || block[1] < 3 || !block[2]) continue;
    if (block[2] < 4 || block[2] > 127) return {};
    for (int k = 4; k < block[2];) {
      const int tag = block[k] >> 5, n = block[k] & 31;
      const auto* p = block + k + 1;
      k += 1 + n;
      if (k > block[2]) return {};
      if (tag == 7 && n >= 3) {
        if (p[0] == 5 && (p[1] & 0x80)) rgb2020 = true;
        if (p[0] == 6 && (p[1] & 4) && (p[2] & 1)) pq = true;
        if (n >= 4 && p[0] == 1 && p[1] == 0x8b && p[2] == 0x84 && p[3] == 0x90) {
          version_plus = (!vendor_seen && n >= 5) ? p[4] & 3 : -1;
          vendor_seen = true;
        }
      }
      if (tag != 7 || n < 4 || p[0] != 1 || p[1] != 0x46 || p[2] != 0xd0 || p[3]) continue;
      if (sink || n < 5) return {};
      auto& cap = sink.emplace();
      const uint8_t* v = p + 4;
      int version = v[0] >> 5;
      cap.dm_version = 2 + ((v[0] >> 2) & 7);
      if (version < 2) {
        if (version == 0 ? n != 25 : (n != 14 && (n != 11 || (v[3] & 3) > 1))) return {};
        cap.standard = true;
        if (version == 0) cap.dm_version = v[16] >> 4;
        cap.hdmi14b = n != 11 || !(v[3] & 3);
      } else if (version == 2 && n >= 11) {
        cap.standard = v[2] & 2;
        if ((v[0] & 1) && (block[3] & 0x10) && DvGamut(v, cap.low_latency))
          cap.low_latency.peak_pq = 2055 + 65 * (v[2] >> 3);
      } else
        return {};
    }
  }
  if (pq && rgb2020) {
    if (!sink) sink.emplace();
    sink->pq_rgb = true;
    if (version_plus >= 0 && version_plus <= 1) sink->hdr10plus_version = version_plus;
  }
  return sink;
}

}  // namespace mpv
