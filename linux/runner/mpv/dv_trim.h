// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <array>
#include <cmath>

#include "standard_dv_carrier.h"

namespace mpv::low_latency {

// The player-led path has to make display decisions locally. Keep the
// original metadata intact for TV-led transport and repeated-frame checks.
struct Trim {
  float slope = 0, offset = 0, power = 0, chroma = 0, saturation = 0;
  float mid = 0, clip = 0;
  std::array<float, 6> sat{}, hue{};
  int target = 0, level = 0;

  bool Tone() const { return slope || offset || power || mid || clip; }

  // Bounded approximation in normalized display PQ. Keep zero fixed,
  // taper lift out of the deepest shadows and keep the curve monotone.
  float ToneMap(float x) const {
    float lift = offset * .125f * std::min(1.f, x * 4.f);
    float v = std::clamp((1 + .5f * slope) * x + lift, 0.f, 1.f);
    v = std::pow(v, 1 + .5f * power);
    v += mid * v * (1 - v) * (2 * v - 1);
    float high = std::max(0.f, v - .5f);
    return std::clamp(v + .5f * clip * high * high, 0.f, 1.f);
  }
};

// ST 2084 peak codes for the published target presets. Custom IDs require
// a matching L10. Do not silently interpret unknown indices as 100 nits.
inline int PresetPeak(int id) {
  switch (id) {
    case 1:
      return 2081;
    case 16:
    case 18:
    case 21:
      return 1787;
    case 42:
      return 2112;
    case 24:
    case 25:
      return 2547;
    case 27:
    case 28:
      return 2851;
    case 48:
    case 49:
      return 3079;
    case 37:
    case 38:
      return 3388;
    default:
      return 0;
  }
}

inline Trim SelectTrim(const StandardDvMetadata& meta, int peak) {
  Trim best;
  int distance = 4096, best_id = 256;
  auto consider = [&](int target, int level, int id, const uint16_t* fields, const uint8_t* bytes, int length) {
    const int delta = std::abs(peak - target);
    // Roughly one stop in HDR PQ. A distant SDR grade can otherwise
    // override an untrimmed HDR master on a bright display.
    if (target <= 0 || target > 4095 || delta > 320 || delta > distance ||
        (delta == distance && (level < best.level || (level == best.level && id >= best_id))))
      return;
    for (int i = 0; i < 5; ++i)
      if (fields[i] > 4095) return;
    if (level == 8 && (fields[5] > 4095 || fields[6] > 4095 || fields[7] > 4095)) return;
    auto bias = [](int code) { return (code - 2048) / 2048.f; };
    best = {};
    best.level = level;
    best.target = target;
    best.slope = bias(fields[0]);
    best.offset = bias(fields[1]);
    best.power = bias(fields[2]);
    best.chroma = bias(fields[3]);
    best.saturation = bias(fields[4]);
    // Multi-scale weight is a spatial control. Never use it as a gain.
    if (level == 8) {
      best.mid = bias(fields[6]);
      best.clip = bias(fields[7]);
      for (int c = 0; c < 6; ++c) {
        if (length >= 23) best.sat[c] = (bytes[17 + c] - 128) / 128.f;
        if (length >= 29) best.hue[c] = (bytes[23 + c] - 128) / 128.f;
      }
    }
    distance = delta;
    best_id = id;
  };
  for (const auto& row : meta.level2) consider(row[0], 2, row[0], row.data() + 1, nullptr, 0);
  auto word = [](const uint8_t* p) -> uint16_t { return static_cast<uint16_t>((p[0] << 8) | p[1]); };
  for (const auto& row : meta.extended_blocks) {
    if (row.level != 8 || row.length < 13 || row.length > 29) continue;
    const int id = row.data[0];
    int target = PresetPeak(id);
    for (const auto& b : meta.extended_blocks) {
      if (b.level == 10 && b.length >= 6 && b.data[0] == id) {
        target = word(b.data + 1);
        if (word(b.data + 3) >= target) target = 0;
        break;
      }
    }
    uint16_t fields[8];
    for (int i = 0; i < 8; ++i) fields[i] = row.length >= 3 + 2 * i ? word(row.data + 1 + 2 * i) : uint16_t{2048};
    consider(target, 8, id, fields, row.data, row.length);
  }
  return best;
}

}  // namespace mpv::low_latency
