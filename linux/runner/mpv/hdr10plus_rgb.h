// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "../../../native/video/hdr10plus_meter.h"
#include "hdr10plus_frame.h"
#include "low_latency_dv.h"

namespace mpv {
namespace hdr10plus {

inline const std::array<unsigned, 1024>& Light() {
  static const auto table = [] {
    std::array<unsigned, 1024> result{};
    for (int i = 0; i < 1024; ++i) result[i] = std::lround(10 * pz_hdr_nits(i / 1023.));
    return result;
  }();
  return table;
}

struct alignas(64) Statistics {
  unsigned bins[1024]{};
  pz_hdr_luminance y{};

  void Record(uint32_t pixel, const unsigned* linear) {
    unsigned r = pixel >> 20, g = (pixel >> 10) & 1023, b = pixel & 1023;
    unsigned high = std::max({r, g, b});
    ++bins[high];
    if (linear[high] > 1000 || linear[high] > y.top[0]) pz_hdr_light(&y, linear[r], linear[g], linear[b], 1);
  }

  // HDMI VSIF profile A. No delay (same flip), no graphics overlay or
  // display-dependent mapping. Wire labels 5 and 10 change meaning in v1.
  bool Payload(int version, unsigned pixels, Hdr10PlusFrame& result) const {
    if (!pixels || (version != 0 && version != 1)) return false;
    const auto& linear = Light();
    auto& p = result.payload;
    p = {0x8b, 0x84, 0x90, static_cast<uint8_t>(version << 6)};
    auto encode = [](unsigned light) { return std::min(255u, (light + 80) / 160); };
    constexpr unsigned cut[] = {100, 500, 1000, 2500, 5000, 7500, 9000, 9500, 9998};
    uint64_t total = 0, sum = 0;
    unsigned index = 0;
    for (unsigned i = 0; i < 1024; ++i) {
      total += bins[i];
      sum += uint64_t(bins[i]) * linear[i];
      while (index < 9 && total * 10000 >= uint64_t(cut[index]) * pixels) {
        p[5 + index] = encode(linear[i]);
        ++index;
      }
    }
    if (total != pixels || index != 9 || y.above100 > pixels) return false;
    p[4] = encode((sum + pixels / 2) / pixels);
    if (version) {
      p[6] = encode(y.top[0]);
      p[7] = ((pixels - y.above100) * 100 + pixels / 2) / pixels;
    }
    p[26] = 0x40;
    return true;
  }
};

// Convert once from the reconstructed opponent signal into linear Rec.2020.
// Do not bake display-specific Dolby trims into the new PQ master.
struct Rows {
  const low_latency::Mapper* mapper;
  const uint16_t* src;
  uint32_t* dst;
  size_t pitch, stride, width, first, end, left, right, top, bottom;
  bool simd, valid;
  Statistics stats;

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
  __attribute__((target("avx2"))) bool Vector(const uint16_t* in, uint32_t* out, bool active) {
    const auto* linear = Light().data();
    for (size_t x = 0; x < width; x += 8) {
      __m256 colors[3];
      if (!low_latency::Linear8(*mapper, in + 4 * x, colors)) return false;
      __m256i rgb = _mm256_setzero_si256();
      for (auto color : colors) {
        auto relative = _mm256_min_ps(_mm256_set1_ps(1.f), _mm256_mul_ps(color, _mm256_set1_ps(.0001f)));
        auto index = _mm256_mul_ps(_mm256_set1_ps(16384), _mm256_sqrt_ps(_mm256_sqrt_ps(relative)));
        auto code = _mm256_mul_ps(low_latency::Lookup(mapper->lut.pq, index), _mm256_set1_ps(1023));
        rgb =
            _mm256_or_si256(_mm256_slli_epi32(rgb, 10), _mm256_cvttps_epi32(_mm256_add_ps(code, _mm256_set1_ps(.5f))));
      }
      rgb = _mm256_permute4x64_epi64(rgb, 0xd8);
      _mm256_storeu_si256(reinterpret_cast<__m256i*>(out + x), rgb);
      if (active && x + 8 > left && x < right) {
        // Never read back a write-combined scanout mapping.
        alignas(32) uint32_t pixels[8];
        _mm256_store_si256(reinterpret_cast<__m256i*>(pixels), rgb);
        for (size_t i = std::max(x, left); i < std::min(x + 8, right); ++i) stats.Record(pixels[i - x], linear);
      }
    }
    return true;
  }
#endif

  static void* Run(void* arg) {
    auto& job = *static_cast<Rows*>(arg);
    const auto* linear = Light().data();
    for (size_t y = job.first; y < job.end; ++y) {
      auto* in = job.src + y * job.pitch;
      auto* out = job.dst + y * job.stride;
      const bool active = y >= job.top && y < job.bottom;
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
      if (job.simd && !(job.width % 8) && __builtin_cpu_supports("avx2")) {
        if (!job.Vector(in, out, active)) return nullptr;
        continue;
      }
#endif
      for (size_t x = 0; x < job.width; ++x, in += 4) {
        if ((in[0] | in[1] | in[2]) > 4095) return nullptr;
        float colors[3];
        job.mapper->Linear(in, colors);
        uint32_t rgb = 0;
        for (float c : colors) {
          auto pq = low_latency::Transfer::Encode(c, job.mapper->lut.pq);
          rgb = (rgb << 10) | static_cast<uint32_t>(pq * 1023 + .5f);
        }
        out[x] = rgb;
        if (active && x >= job.left && x < job.right) job.stats.Record(rgb, linear);
      }
    }
    job.valid = true;
    return nullptr;
  }
};

inline bool Pack(
    int version, const pleazyng_standard_dv_frame& frame, const uint16_t* src, size_t pitch, size_t length,
    uint32_t* dst, size_t stride, size_t capacity, Hdr10PlusFrame& result, bool simd = true) {
  result = {};
  const size_t w = frame.width, h = frame.height;
  if (!src || !dst || !w || !h || w > 4096 || h > 2160 || pitch < w * 4 || stride < w || pitch > SIZE_MAX / h ||
      stride > SIZE_MAX / h || length < (h - 1) * pitch + w * 4 || capacity < (h - 1) * stride + w ||
      frame.level1[1] > 4095 || frame.source_max_pq > 4095 || frame.source_min_pq > frame.source_max_pq)
    return false;
  size_t left = 0, right = w, top = 0, bottom = h;
  if (frame.flags & PLEAZYNG_STANDARD_DV_ACTIVE_AREA) {
    const auto& a = frame.active_area;
    if (a[0] + size_t(a[1]) >= w || a[2] + size_t(a[3]) >= h) return false;
    left = a[0];
    right -= a[1];
    top = a[2];
    bottom -= a[3];
  }
  const unsigned pixels = (right - left) * (bottom - top);
  static const low_latency::Transfer lut;
  const DvTarget full{4095, {}};
  low_latency::Mapper mapper(lut, full, frame);
  constexpr size_t limit = 12;
  size_t workers = w * h < 500000 ? 1 : std::clamp<long>(sysconf(_SC_NPROCESSORS_ONLN), 1, limit);
  std::array<Rows, limit> jobs{};
  for (size_t i = 0; i < workers; ++i) {
    jobs[i] = {&mapper, src, dst,    pitch, stride, w, h * i / workers, h * (i + 1) / workers, left,
               right,   top, bottom, simd,  false,  {}};
    jobs[i].stats.y.count = pixels / 10000 + 1;
  }
  if (!low_latency::RunRows(jobs, workers)) return false;
  auto& stats = jobs[0].stats;
  for (size_t i = 1; i < workers; ++i) {
    for (int j = 0; j < 1024; ++j) stats.bins[j] += jobs[i].stats.bins[j];
    pz_hdr_merge_y(&stats.y, &jobs[i].stats.y);
  }
  result.max_nits = std::lround(lut.nits[frame.source_max_pq]);
  result.min_0001_nits = std::min(65535L, std::lround(10000 * lut.nits[frame.source_min_pq]));
  return stats.Payload(version, pixels, result) && result.Valid(version);
}

}  // namespace hdr10plus
}  // namespace mpv
