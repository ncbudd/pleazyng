// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <limits>
#include <pthread.h>
#include <unistd.h>
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
#include <immintrin.h>
#endif

#include "dv_sink.h"
#include "standard_dv_carrier.h"

namespace mpv {
namespace low_latency {

struct Transfer {
  float nits[4096];
  float pq[16385];
  Transfer() {
    constexpr double c1 = 3424./4096, c2 = 2413./128, c3 = 2392./128;
    constexpr double m1 = 2610./16384, m2 = 2523./32;
    for (int i = 0; i <= 4095; ++i) {
      double t = std::pow(i / 4095., 1/m2);
      nits[i] = 10000 * std::pow(std::max(t - c1, 0.) / (c2 - c3*t), 1/m1);
    }
    // Fourth-root indexing retains sub-nit precision near black.
    for (int i = 0; i <= 16384; ++i) {
      double t = std::pow(i / 16384., 4*m1);
      pq[i] = std::pow((c1 + c2*t) / (1 + c3*t), m2);
    }
  }
  float Encode(float value) const {
    return pq[static_cast<int>(16384 * std::sqrt(std::sqrt(std::clamp(value * .0001f, 0.f, 1.f))) + .5f)];
  }
};

struct Yuv { float y, u, v; };

struct Mapper {
  const Transfer& lut;
  const DvTarget& target;
  float black, peak, knee, roll;
  float nonlinear[9]{}, linear[9]{};

  Mapper(const Transfer& table, const DvTarget& sink, const pleazyng_standard_dv_frame& frame)
      : lut(table), target(sink) {
    black = (frame.flags & PLEAZYNG_STANDARD_DV_IPT) ? 0 : 256;
    peak = lut.nits[target.peak_pq];
    float scene = lut.nits[frame.level1[1] ? frame.level1[1] : frame.source_max_pq];
    knee = scene > peak ? peak * .6f : peak;
    // Unit slope at the knee. Map the authored scene maximum to the display peak.
    roll = scene > peak ? 1.f/(peak-knee) - 1.f/(scene-knee) : 0.f;
    constexpr float hpe[] = {3.06439677f,-2.16596123f,.10155741f, -.65613131f,1.78556941f,-.12943951f,
                             .01736063f,-.04724453f,1.02988947f};
    for (int i = 0; i < 9; ++i) {
      nonlinear[i] = frame.opponent_to_rgb_q13[i] * (4095.f/(4096.f*8192.f));
      for (int k = 0; k < 3; ++k)
        linear[i] += hpe[(i/3)*3+k] * frame.rgb_to_lms_q14[k*3+i%3] / 16384.f;
    }
  }

  Yuv Map(const uint16_t* p) const {
    float rgb[3], value[3];
    const float y = p[0] - black, u = p[1] - 2048.f, v = p[2] - 2048.f;
    for (int c = 0; c < 3; ++c) {
      const float* row = nonlinear + c*3;
      rgb[c] = lut.nits[std::clamp(static_cast<int>(y*row[0] + u*row[1] + v*row[2] + .5f), 0, 4095)];
    }
    for (int c = 0; c < 3; ++c) {
      const float* row = linear + c*3;
      value[c] = std::max(0.f, row[0]*rgb[0] + row[1]*rgb[1] + row[2]*rgb[2]);
    }
    float maximum = std::max({value[0], value[1], value[2]});
    float gain = 1;
    if (maximum > knee) {
      float over = maximum - knee;
      gain = std::min(peak, knee + over/(1+roll*over)) / maximum;
    }
    // Compress towards the same-luminance neutral until all three sink
    // channels are in range. The wire colour system remains Rec.2020.
    const float neutral = .2627f*value[0] + .678f*value[1] + .0593f*value[2];
    float saturation = 1;
    for (int c = 0; c < 3; ++c) {
      const float* row = target.gamut.data() + 3*c;
      float s = row[0]*value[0] + row[1]*value[1] + row[2]*value[2];
      if (s < 0) saturation = std::min(saturation, neutral / (neutral-s));
      if (s*gain > peak && s > neutral)
        saturation = std::min(saturation, std::max(0.f, (peak/gain-neutral)/(s-neutral)));
    }
    for (int c = 0; c < 3; ++c)
      rgb[c] = lut.Encode(gain * (neutral + saturation*(value[c]-neutral)));
    float luma = .2627f*rgb[0] + .678f*rgb[1] + .0593f*rgb[2];
    return {luma, (rgb[2]-luma)/1.8814f, (rgb[0]-luma)/1.4746f};
  }
};

inline uint32_t Carrier(float luma, float chroma) {
  const uint32_t y = std::clamp(static_cast<int>(256.5f + 3504*luma), 256, 3760);
  const uint32_t c = std::clamp(static_cast<int>(2048.5f + 3584*chroma), 256, 3840);
  // All twelve bits are picture data. No Standard DV metadata or parity.
  return ((c >> 4) << 16) | ((y >> 4) << 8) | ((c & 15) << 4) | (y & 15);
}

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
// Keep the binary portable: only these routines need AVX2. The eight pixels
// are processed in adjacent pairs 01 45 23 67 to avoid cross-lane shuffles.
#define DV_AVX __attribute__((target("avx2")))
DV_AVX inline __m256 Dot(const float* row, __m256 x, __m256 y, __m256 z) {
  return _mm256_add_ps(_mm256_add_ps(_mm256_mul_ps(x, _mm256_set1_ps(row[0])),
                                     _mm256_mul_ps(y, _mm256_set1_ps(row[1]))),
                       _mm256_mul_ps(z, _mm256_set1_ps(row[2])));
}

DV_AVX inline __m256 Lookup(const float* table, __m256 index) {
  return _mm256_i32gather_ps(table, _mm256_cvttps_epi32(_mm256_add_ps(index, _mm256_set1_ps(.5f))), 4);
}

DV_AVX inline bool VectorRow(const Mapper& m, const uint16_t* in, uint32_t* out, size_t w) {
  const __m256 zero = _mm256_setzero_ps(), one = _mm256_set1_ps(1.f);
  const __m256 knee = _mm256_set1_ps(m.knee), peak = _mm256_set1_ps(m.peak);
  constexpr float luma[] = {.2627f, .678f, .0593f};
  const __m256i mask = _mm256_set1_epi32(65535);
  const __m256i invalid = _mm256_set1_epi32(0xf000f000u);
  for (size_t x = 0; x < w; x += 8, in += 32) {
    __m256 a = _mm256_castsi256_ps(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(in)));
    __m256 b = _mm256_castsi256_ps(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(in+16)));
    __m256i yu = _mm256_castps_si256(_mm256_shuffle_ps(a,b,0x88));
    __m256i v = _mm256_and_si256(mask, _mm256_castps_si256(_mm256_shuffle_ps(a,b,0xdd)));
    if (!_mm256_testz_si256(invalid, _mm256_or_si256(yu,v))) return false;
    __m256 y0 = _mm256_sub_ps(_mm256_cvtepi32_ps(_mm256_and_si256(yu,mask)), _mm256_set1_ps(m.black));
    __m256 u0 = _mm256_sub_ps(_mm256_cvtepi32_ps(_mm256_srli_epi32(yu,16)), _mm256_set1_ps(2048));
    __m256 v0 = _mm256_sub_ps(_mm256_cvtepi32_ps(v), _mm256_set1_ps(2048));
    __m256 rgb[3], linear[3];
    for (int c = 0; c < 3; ++c) {
      __m256 value = Dot(m.nonlinear+3*c, y0,u0,v0);
      rgb[c] = Lookup(m.lut.nits, _mm256_min_ps(_mm256_set1_ps(4095), _mm256_max_ps(zero,value)));
    }
    for (int c = 0; c < 3; ++c)
      linear[c] = _mm256_max_ps(zero, Dot(m.linear+3*c, rgb[0],rgb[1],rgb[2]));
    __m256 high = _mm256_max_ps(linear[0], _mm256_max_ps(linear[1],linear[2]));
    __m256 over = _mm256_max_ps(zero, _mm256_sub_ps(high,knee));
    __m256 shoulder = _mm256_div_ps(over, _mm256_add_ps(one, _mm256_mul_ps(over, _mm256_set1_ps(m.roll))));
    __m256 gain = _mm256_div_ps(_mm256_min_ps(peak, _mm256_add_ps(knee,shoulder)), _mm256_max_ps(high,knee));
    __m256 grey = Dot(luma,linear[0],linear[1],linear[2]);
    __m256 hi = grey, lo = grey;
    for (int c = 0; c < 3; ++c) {
      __m256 s = Dot(m.target.gamut.data()+3*c, linear[0],linear[1],linear[2]);
      hi = _mm256_max_ps(hi,s);
      lo = _mm256_min_ps(lo,s);
    }
    __m256 sat = one;
    if (_mm256_movemask_ps(_mm256_cmp_ps(lo,zero,_CMP_LT_OQ))) {
      __m256 ratio = _mm256_div_ps(grey, _mm256_max_ps(_mm256_set1_ps(1e-15f), _mm256_sub_ps(grey,lo)));
      sat = _mm256_blendv_ps(one, ratio, _mm256_cmp_ps(lo,zero,_CMP_LT_OQ));
    }
    __m256 above = _mm256_cmp_ps(_mm256_mul_ps(hi,gain),peak,_CMP_GT_OQ);
    if (_mm256_movemask_ps(above)) {
      __m256 num = _mm256_sub_ps(_mm256_div_ps(peak,gain),grey);
      __m256 ratio = _mm256_div_ps(num, _mm256_max_ps(_mm256_set1_ps(1e-15f), _mm256_sub_ps(hi,grey)));
      sat = _mm256_min_ps(sat, _mm256_blendv_ps(one,_mm256_max_ps(zero,ratio),above));
    }
    for (int c = 0; c < 3; ++c) {
      __m256 result = _mm256_add_ps(grey,_mm256_mul_ps(sat,_mm256_sub_ps(linear[c],grey)));
      result = _mm256_mul_ps(_mm256_mul_ps(result,gain), _mm256_set1_ps(.0001f));
      result = _mm256_sqrt_ps(_mm256_sqrt_ps(_mm256_min_ps(one,_mm256_max_ps(zero,result))));
      rgb[c] = Lookup(m.lut.pq, _mm256_mul_ps(result,_mm256_set1_ps(16384)));
    }
    __m256 y = Dot(luma,rgb[0],rgb[1],rgb[2]);
    __m256 cb = _mm256_sub_ps(rgb[2],y), cr = _mm256_sub_ps(rgb[0],y);
    cb = _mm256_add_ps(cb,_mm256_permute_ps(cb,0xb1));
    cr = _mm256_add_ps(cr,_mm256_permute_ps(cr,0xb1));
    __m256 chroma = _mm256_blend_ps(_mm256_mul_ps(cb,_mm256_set1_ps(1792/1.8814f)),
                                     _mm256_mul_ps(cr,_mm256_set1_ps(1792/1.4746f)),0xaa);
    __m256i yc = _mm256_cvttps_epi32(_mm256_add_ps(_mm256_set1_ps(256.5f),_mm256_mul_ps(y,_mm256_set1_ps(3504))));
    __m256i cc = _mm256_cvttps_epi32(_mm256_add_ps(_mm256_set1_ps(2048.5f),chroma));
    __m256i high_bytes = _mm256_or_si256(_mm256_slli_epi32(_mm256_srli_epi32(cc,4),16),
                                          _mm256_slli_epi32(_mm256_srli_epi32(yc,4),8));
    __m256i low = _mm256_or_si256(_mm256_slli_epi32(_mm256_and_si256(cc,_mm256_set1_epi32(15)),4),
                                   _mm256_and_si256(yc,_mm256_set1_epi32(15)));
    __m256i packed = _mm256_permute4x64_epi64(_mm256_or_si256(high_bytes,low),0xd8);
    _mm256_storeu_si256(reinterpret_cast<__m256i*>(out+x),packed);
  }
  return true;
}
#undef DV_AVX
#endif

struct Rows {
  const Mapper* mapper;
  const uint16_t* src;
  uint32_t* dst;
  size_t pitch, stride, width, first, end;
  bool valid;
  static void* Run(void* arg) {
    auto& job = *static_cast<Rows*>(arg);
    for (size_t y = job.first; y < job.end; ++y) {
      auto* in = job.src + y*job.pitch;
      auto* out = job.dst + y*job.stride;
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
      if (!(job.width % 8) && __builtin_cpu_supports("avx2")) {
        if (!VectorRow(*job.mapper, in, out, job.width)) return nullptr;
        continue;
      }
#endif
      for (size_t x = 0; x < job.width; x += 2, in += 8) {
        if ((in[0]|in[1]|in[2]|in[4]|in[5]|in[6]) > 4095) return nullptr;
        auto a = job.mapper->Map(in), b = job.mapper->Map(in+4);
        out[x] = Carrier(a.y, .5f*(a.u+b.u));
        out[x+1] = Carrier(b.y, .5f*(a.v+b.v));
      }
    }
    job.valid = true;
    return nullptr;
  }
};

inline bool Pack(const DvTarget& target, const pleazyng_standard_dv_frame& frame, const uint16_t* rgba,
                 size_t pitch, size_t length, uint32_t* dst, size_t stride, size_t capacity) {
  const size_t w = frame.width, h = frame.height;
  if (!rgba || !dst || !w || !h || w > 4096 || h > 2160 || (w & 1) || pitch < w*4 || stride < w ||
      pitch > SIZE_MAX/h || stride > SIZE_MAX/h || length < (h-1)*pitch + w*4 || capacity < (h-1)*stride + w ||
      frame.level1[1] > 4095 || frame.source_max_pq > 4095 || target.peak_pq < 2055 || target.peak_pq > 4095)
    return false;
  static const Transfer table;
  Mapper mapper(table, target, frame);
  constexpr size_t limit = 12;
  const size_t workers = w*h < 500000 ? 1 : std::clamp<long>(sysconf(_SC_NPROCESSORS_ONLN), 1, limit);
  std::array<Rows, limit> jobs{};
  std::array<pthread_t, limit> threads{};
  std::array<bool, limit> started{};
  for (size_t i = 0; i < workers; ++i) {
    jobs[i] = {&mapper, rgba, dst, pitch, stride, w, h*i/workers, h*(i+1)/workers, false};
    if (i+1 < workers) started[i] = pthread_create(&threads[i], nullptr, Rows::Run, &jobs[i]) == 0;
    if (!started[i]) Rows::Run(&jobs[i]);
  }
  bool valid = true;
  for (size_t i = 0; i < workers; ++i) {
    if (started[i]) pthread_join(threads[i], nullptr);
    valid &= jobs[i].valid;
  }
  return valid;
}

}  // namespace low_latency
}  // namespace mpv
