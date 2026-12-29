// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <pthread.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <limits>
#include <mutex>
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
#include <immintrin.h>
#endif

#include "dv_sink.h"
#include "dv_trim.h"
#include "standard_dv_carrier.h"

namespace mpv {
namespace low_latency {

struct Transfer {
  float nits[4096];
  float pq[16385];
  Transfer() {
    constexpr double c1 = 3424. / 4096, c2 = 2413. / 128, c3 = 2392. / 128;
    constexpr double m1 = 2610. / 16384, m2 = 2523. / 32;
    for (int i = 0; i <= 4095; ++i) {
      double t = std::pow(i / 4095., 1 / m2);
      nits[i] = 10000 * std::pow(std::max(t - c1, 0.) / (c2 - c3 * t), 1 / m1);
    }
    // Fourth-root indexing retains sub-nit precision near black.
    for (int i = 0; i <= 16384; ++i) {
      double t = std::pow(i / 16384., 4 * m1);
      pq[i] = std::pow((c1 + c2 * t) / (1 + c3 * t), m2);
    }
  }
  static float Encode(float value, const float* codes) {
    return codes[static_cast<int>(16384 * std::sqrt(std::sqrt(std::clamp(value * .0001f, 0.f, 1.f))) + .5f)];
  }
};

struct Yuv {
  float y, u, v;
};

struct Mapper {
  const Transfer& lut;
  const DvTarget& target;
  float black, peak, knee, roll;
  float nonlinear[9]{}, linear[9]{};

  std::array<float, 16385> adjusted;
  bool tone = false, sectors = false;
  float add[3][3]{}, subtract[3][3]{};
  float saturation_gain = 1, chroma_weight = 0;

  const float* Codes() const { return tone ? adjusted.data() : lut.pq; }

  Mapper(const Transfer& table, const DvTarget& sink, const pleazyng_standard_dv_frame& frame, const Trim& trim = {})
      : lut(table), target(sink) {
    tone = trim.Tone();
    if (tone) {
      const float cap = sink.peak_pq / 4095.f;
      for (size_t i = 0; i < adjusted.size(); ++i) adjusted[i] = cap * trim.ToneMap(std::min(1.f, lut.pq[i] / cap));
      adjusted[0] = 0;
    }
    saturation_gain = 1 + trim.saturation;
    chroma_weight = trim.chroma;
    // Decompose each colour into an achromatic component, a primary
    // and a secondary. The two nonzero weights vary continuously at hue
    // boundaries. Rotate towards adjacent hues while preserving grey.
    constexpr float y[] = {.2627f, .678f, .0593f};
    for (int i = 0; i < 3; ++i) {
      const int j = (i + 1) % 3, k = (i + 2) % 3;
      for (int sign : {1, -1}) {
        const int slot = (2 * i + (sign < 0 ? 3 : 0)) % 6;
        float sat = trim.sat[slot], hue = .25f * trim.hue[slot];
        if (!sat && !hue) continue;
        sectors = true;
        for (int c = 0; c < 3; ++c) {
          float spin = ((c == j) - (c == k)) - (y[j] - y[k]);
          (sign > 0 ? add : subtract)[c][i] = sign * (sat * ((c == i) - y[i]) + hue * spin);
        }
      }
    }
    black = (frame.flags & PLEAZYNG_STANDARD_DV_IPT) ? 0 : 256;
    peak = lut.nits[target.peak_pq];
    float scene = lut.nits[frame.level1[1] ? frame.level1[1] : frame.source_max_pq];
    knee = scene > peak ? peak * .6f : peak;
    // Unit slope at the knee. Map the authored scene maximum to the display peak.
    roll = scene > peak ? 1.f / (peak - knee) - 1.f / (scene - knee) : 0.f;
    constexpr float hpe[] = {3.06439677f, -2.16596123f, .10155741f,  -.65613131f, 1.78556941f,
                             -.12943951f, .01736063f,   -.04724453f, 1.02988947f};
    for (int i = 0; i < 9; ++i) {
      nonlinear[i] = frame.opponent_to_rgb_q13[i] * (4095.f / (4096.f * 8192.f));
      for (int k = 0; k < 3; ++k) linear[i] += hpe[(i / 3) * 3 + k] * frame.rgb_to_lms_q14[k * 3 + i % 3] / 16384.f;
    }
  }

  void Linear(const uint16_t* p, float* value) const {
    float rgb[3];
    const float y = p[0] - black, u = p[1] - 2048.f, v = p[2] - 2048.f;
    for (int c = 0; c < 3; ++c) {
      const float* row = nonlinear + c * 3;
      rgb[c] = lut.nits[std::clamp(static_cast<int>(y * row[0] + u * row[1] + v * row[2] + .5f), 0, 4095)];
    }
    for (int c = 0; c < 3; ++c) {
      const float* row = linear + c * 3;
      value[c] = std::max(0.f, row[0] * rgb[0] + row[1] * rgb[1] + row[2] * rgb[2]);
    }
  }

  Yuv Map(const uint16_t* p) const {
    float rgb[3], value[3];
    Linear(p, value);
    if (sectors) {
      float hi[3], lo[3];
      for (int i = 0; i < 3; ++i) {
        float a = value[(i + 1) % 3], b = value[(i + 2) % 3];
        hi[i] = std::max(0.f, value[i] - std::max(a, b));
        lo[i] = std::max(0.f, std::min(a, b) - value[i]);
      }
      for (int c = 0; c < 3; ++c) {
        float a = 0, b = 0;
        for (int i = 0; i < 3; ++i) {
          a += hi[i] * add[c][i];
          b += lo[i] * subtract[c][i];
        }
        value[c] = std::max(0.f, value[c] + (a + b));
      }
    }
    float maximum = std::max({value[0], value[1], value[2]});
    float gain = 1;
    if (maximum > knee) {
      float over = maximum - knee;
      gain = std::min(peak, knee + over / (1 + roll * over)) / maximum;
    }
    // Compress towards the same-luminance neutral until all three sink
    // channels are in range. The wire colour system remains Rec.2020.
    const float neutral = .2627f * value[0] + .678f * value[1] + .0593f * value[2];
    float saturation = saturation_gain * (1 + chroma_weight * (1 - gain));
    if (saturation > 1) {
      float low = std::min({value[0], value[1], value[2]});
      if (low < neutral) saturation = std::min(saturation, neutral / (neutral - low));
      if (maximum > neutral)
        saturation = std::min(saturation, std::max(0.f, (peak / gain - neutral) / (maximum - neutral)));
    }
    for (int c = 0; c < 3; ++c) {
      const float* row = target.gamut.data() + 3 * c;
      float s = row[0] * value[0] + row[1] * value[1] + row[2] * value[2];
      if (s < 0 || (saturation > 1 && s < neutral)) saturation = std::min(saturation, neutral / (neutral - s));
      if ((s * gain > peak || saturation > 1) && s > neutral)
        saturation = std::min(saturation, std::max(0.f, (peak / gain - neutral) / (s - neutral)));
    }
    for (int c = 0; c < 3; ++c)
      rgb[c] = Transfer::Encode(gain * (neutral + saturation * (value[c] - neutral)), Codes());
    float luma = .2627f * rgb[0] + .678f * rgb[1] + .0593f * rgb[2];
    return {luma, (rgb[2] - luma) / 1.8814f, (rgb[0] - luma) / 1.4746f};
  }
};

inline uint32_t Carrier(float luma, float chroma) {
  const uint32_t y = std::clamp(static_cast<int>(256.5f + 3504 * luma), 256, 3760);
  const uint32_t c = std::clamp(static_cast<int>(2048.5f + 3584 * chroma), 256, 3840);
  // All twelve bits are picture data. No Standard DV metadata or parity.
  return ((c >> 4) << 16) | ((y >> 4) << 8) | ((c & 15) << 4) | (y & 15);
}

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
// Keep the binary portable: only these routines need AVX2. The eight pixels
// are processed in adjacent pairs 01 45 23 67 to avoid cross-lane shuffles.
#define DV_AVX __attribute__((target("avx2")))
DV_AVX inline __m256 Dot(const float* row, __m256 x, __m256 y, __m256 z) {
  return _mm256_add_ps(
      _mm256_add_ps(_mm256_mul_ps(x, _mm256_set1_ps(row[0])), _mm256_mul_ps(y, _mm256_set1_ps(row[1]))),
      _mm256_mul_ps(z, _mm256_set1_ps(row[2])));
}

DV_AVX inline __m256 Lookup(const float* table, __m256 index) {
  return _mm256_i32gather_ps(table, _mm256_cvttps_epi32(_mm256_add_ps(index, _mm256_set1_ps(.5f))), 4);
}

// The SIMD input shuffle produces pixel pairs in order 0,2,1,3.
DV_AVX inline bool Linear8(const Mapper& m, const uint16_t* in, __m256* linear) {
  const __m256 zero = _mm256_setzero_ps();
  const __m256i mask = _mm256_set1_epi32(65535);
  const __m256i invalid = _mm256_set1_epi32(0xf000f000u);
  __m256 a = _mm256_castsi256_ps(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(in)));
  __m256 b = _mm256_castsi256_ps(_mm256_loadu_si256(reinterpret_cast<const __m256i*>(in + 16)));
  __m256i yu = _mm256_castps_si256(_mm256_shuffle_ps(a, b, 0x88));
  __m256i v = _mm256_and_si256(mask, _mm256_castps_si256(_mm256_shuffle_ps(a, b, 0xdd)));
  if (!_mm256_testz_si256(invalid, _mm256_or_si256(yu, v))) return false;
  __m256 y0 = _mm256_sub_ps(_mm256_cvtepi32_ps(_mm256_and_si256(yu, mask)), _mm256_set1_ps(m.black));
  __m256 u0 = _mm256_sub_ps(_mm256_cvtepi32_ps(_mm256_srli_epi32(yu, 16)), _mm256_set1_ps(2048));
  __m256 v0 = _mm256_sub_ps(_mm256_cvtepi32_ps(v), _mm256_set1_ps(2048));
  __m256 rgb[3];
  for (int c = 0; c < 3; ++c) {
    __m256 value = Dot(m.nonlinear + 3 * c, y0, u0, v0);
    rgb[c] = Lookup(m.lut.nits, _mm256_min_ps(_mm256_set1_ps(4095), _mm256_max_ps(zero, value)));
  }
  for (int c = 0; c < 3; ++c) linear[c] = _mm256_max_ps(zero, Dot(m.linear + 3 * c, rgb[0], rgb[1], rgb[2]));
  return true;
}

DV_AVX inline bool VectorRow(const Mapper& m, const uint16_t* in, uint32_t* out, size_t w) {
  const __m256 zero = _mm256_setzero_ps(), one = _mm256_set1_ps(1.f);
  const __m256 knee = _mm256_set1_ps(m.knee), peak = _mm256_set1_ps(m.peak);
  constexpr float luma[] = {.2627f, .678f, .0593f};
  for (size_t x = 0; x < w; x += 8, in += 32) {
    __m256 rgb[3], linear[3];
    if (!Linear8(m, in, linear)) return false;
    if (m.sectors) {
      __m256 pos[3], neg[3];
      for (int i = 0; i < 3; ++i) {
        auto a = linear[(i + 1) % 3], b = linear[(i + 2) % 3];
        pos[i] = _mm256_max_ps(zero, _mm256_sub_ps(linear[i], _mm256_max_ps(a, b)));
        neg[i] = _mm256_max_ps(zero, _mm256_sub_ps(_mm256_min_ps(a, b), linear[i]));
      }
      for (int c = 0; c < 3; ++c) {
        auto delta = _mm256_add_ps(Dot(m.add[c], pos[0], pos[1], pos[2]), Dot(m.subtract[c], neg[0], neg[1], neg[2]));
        linear[c] = _mm256_max_ps(zero, _mm256_add_ps(linear[c], delta));
      }
    }
    __m256 high = _mm256_max_ps(linear[0], _mm256_max_ps(linear[1], linear[2]));
    __m256 over = _mm256_max_ps(zero, _mm256_sub_ps(high, knee));
    __m256 shoulder = _mm256_div_ps(over, _mm256_add_ps(one, _mm256_mul_ps(over, _mm256_set1_ps(m.roll))));
    __m256 gain = _mm256_div_ps(_mm256_min_ps(peak, _mm256_add_ps(knee, shoulder)), _mm256_max_ps(high, knee));
    __m256 grey = Dot(luma, linear[0], linear[1], linear[2]);
    __m256 hi = grey, lo = grey;
    for (int c = 0; c < 3; ++c) {
      __m256 s = Dot(m.target.gamut.data() + 3 * c, linear[0], linear[1], linear[2]);
      hi = _mm256_max_ps(hi, s);
      lo = _mm256_min_ps(lo, s);
    }
    __m256 sat = one;
    if (m.saturation_gain != 1 || m.chroma_weight) {
      sat = _mm256_mul_ps(
          _mm256_set1_ps(m.saturation_gain),
          _mm256_add_ps(one, _mm256_mul_ps(_mm256_set1_ps(m.chroma_weight), _mm256_sub_ps(one, gain))));
      hi = _mm256_max_ps(hi, high);
      lo = _mm256_min_ps(lo, _mm256_min_ps(linear[0], _mm256_min_ps(linear[1], linear[2])));
    }
    __m256 boost = _mm256_cmp_ps(sat, one, _CMP_GT_OQ);
    __m256 below =
        _mm256_or_ps(_mm256_cmp_ps(lo, zero, _CMP_LT_OQ), _mm256_and_ps(boost, _mm256_cmp_ps(lo, grey, _CMP_LT_OQ)));
    if (_mm256_movemask_ps(below)) {
      __m256 ratio = _mm256_div_ps(grey, _mm256_max_ps(_mm256_set1_ps(1e-15f), _mm256_sub_ps(grey, lo)));
      sat = _mm256_min_ps(sat, _mm256_blendv_ps(sat, ratio, below));
    }
    __m256 clip = _mm256_cmp_ps(_mm256_mul_ps(hi, gain), peak, _CMP_GT_OQ);
    __m256 above = _mm256_and_ps(_mm256_cmp_ps(hi, grey, _CMP_GT_OQ), _mm256_or_ps(boost, clip));
    if (_mm256_movemask_ps(above)) {
      __m256 num = _mm256_sub_ps(_mm256_div_ps(peak, gain), grey);
      __m256 ratio = _mm256_div_ps(num, _mm256_max_ps(_mm256_set1_ps(1e-15f), _mm256_sub_ps(hi, grey)));
      sat = _mm256_min_ps(sat, _mm256_blendv_ps(sat, _mm256_max_ps(zero, ratio), above));
    }
    for (int c = 0; c < 3; ++c) {
      __m256 result = _mm256_add_ps(grey, _mm256_mul_ps(sat, _mm256_sub_ps(linear[c], grey)));
      result = _mm256_mul_ps(_mm256_mul_ps(result, gain), _mm256_set1_ps(.0001f));
      result = _mm256_sqrt_ps(_mm256_sqrt_ps(_mm256_min_ps(one, _mm256_max_ps(zero, result))));
      rgb[c] = Lookup(m.Codes(), _mm256_mul_ps(result, _mm256_set1_ps(16384)));
    }
    __m256 y = Dot(luma, rgb[0], rgb[1], rgb[2]);
    __m256 cb = _mm256_sub_ps(rgb[2], y), cr = _mm256_sub_ps(rgb[0], y);
    cb = _mm256_add_ps(cb, _mm256_permute_ps(cb, 0xb1));
    cr = _mm256_add_ps(cr, _mm256_permute_ps(cr, 0xb1));
    __m256 chroma = _mm256_blend_ps(
        _mm256_mul_ps(cb, _mm256_set1_ps(1792 / 1.8814f)), _mm256_mul_ps(cr, _mm256_set1_ps(1792 / 1.4746f)), 0xaa);
    __m256i yc = _mm256_cvttps_epi32(_mm256_add_ps(_mm256_set1_ps(256.5f), _mm256_mul_ps(y, _mm256_set1_ps(3504))));
    __m256i cc = _mm256_cvttps_epi32(_mm256_add_ps(_mm256_set1_ps(2048.5f), chroma));
    __m256i high_bytes = _mm256_or_si256(
        _mm256_slli_epi32(_mm256_srli_epi32(cc, 4), 16), _mm256_slli_epi32(_mm256_srli_epi32(yc, 4), 8));
    __m256i low = _mm256_or_si256(
        _mm256_slli_epi32(_mm256_and_si256(cc, _mm256_set1_epi32(15)), 4), _mm256_and_si256(yc, _mm256_set1_epi32(15)));
    __m256i packed = _mm256_permute4x64_epi64(_mm256_or_si256(high_bytes, low), 0xd8);
    _mm256_storeu_si256(reinterpret_cast<__m256i*>(out + x), packed);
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
      auto* in = job.src + y * job.pitch;
      auto* out = job.dst + y * job.stride;
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
      if (!(job.width % 8) && __builtin_cpu_supports("avx2")) {
        if (!VectorRow(*job.mapper, in, out, job.width)) return nullptr;
        continue;
      }
#endif
      for (size_t x = 0; x < job.width; x += 2, in += 8) {
        if ((in[0] | in[1] | in[2] | in[4] | in[5] | in[6]) > 4095) return nullptr;
        auto a = job.mapper->Map(in), b = job.mapper->Map(in + 4);
        out[x] = Carrier(a.y, .5f * (a.u + b.u));
        out[x + 1] = Carrier(b.y, .5f * (a.v + b.v));
      }
    }
    job.valid = true;
    return nullptr;
  }
};

// One bounded pool per render thread, shared by player-led Dolby Vision and
// RGB10. Jobs borrow frame mappings, so every dispatch joins at the barrier,
// including malformed frames and partial thread startup.
class ConversionWorkers {
  using Function = void* (*)(void*);
  static constexpr size_t kHelpers = 11;
  std::array<pthread_t, kHelpers> threads_{};
  std::array<void*, kHelpers> jobs_{};
  size_t helpers_ = 0, queued_ = 0, pending_ = 0;
  Function run_ = nullptr;
  bool stopping_ = false;
  std::mutex mutex_;
  std::condition_variable work_, done_;

  static void* Loop(void* opaque) {
    auto& pool = *static_cast<ConversionWorkers*>(opaque);
    std::unique_lock<std::mutex> lock(pool.mutex_);
    for (;;) {
      pool.work_.wait(lock, [&] { return pool.stopping_ || pool.queued_; });
      if (pool.stopping_) return nullptr;
      auto* job = pool.jobs_[--pool.queued_];
      auto run = pool.run_;
      lock.unlock();
      run(job);
      lock.lock();
      if (!--pool.pending_) pool.done_.notify_one();
    }
  }

 public:
  ~ConversionWorkers() {
    {
      std::lock_guard<std::mutex> lock(mutex_);
      stopping_ = true;
    }
    work_.notify_all();
    for (size_t i = 0; i < helpers_; ++i) pthread_join(threads_[i], nullptr);
  }

  template <typename Job, size_t limit>
  void Dispatch(std::array<Job, limit>& jobs, size_t count) {
    static_assert(limit <= kHelpers + 1);
    while (helpers_ + 1 < count) {
      if (pthread_create(&threads_[helpers_], nullptr, Loop, this)) break;
      ++helpers_;
    }
    const size_t background = std::min(count - 1, helpers_);
    {
      std::lock_guard<std::mutex> lock(mutex_);
      run_ = Job::Run;
      for (size_t i = 0; i < background; ++i) jobs_[i] = &jobs[i];
      pending_ = queued_ = background;
    }
    work_.notify_all();
    for (size_t i = background; i < count; ++i) Job::Run(&jobs[i]);
    std::unique_lock<std::mutex> lock(mutex_);
    done_.wait(lock, [&] { return !pending_; });
    jobs_.fill(nullptr);
  }
};

inline ConversionWorkers& RenderWorkers() {
  thread_local ConversionWorkers pool;
  return pool;
}

template <typename Job, size_t limit>
bool RunRows(std::array<Job, limit>& jobs, size_t workers) {
  if (!workers || workers > limit) return false;
  if (workers == 1)
    Job::Run(&jobs[0]);
  else
    RenderWorkers().Dispatch(jobs, workers);
  for (size_t i = 0; i < workers; ++i)
    if (!jobs[i].valid) return false;
  return true;
}

inline bool Pack(
    const DvTarget& target, const pleazyng_standard_dv_frame& frame, const uint16_t* rgba, size_t pitch, size_t length,
    uint32_t* dst, size_t stride, size_t capacity, const Trim& trim = {}) {
  const size_t w = frame.width, h = frame.height;
  if (!rgba || !dst || !w || !h || w > 4096 || h > 2160 || (w & 1) || pitch < w * 4 || stride < w ||
      pitch > SIZE_MAX / h || stride > SIZE_MAX / h || length < (h - 1) * pitch + w * 4 ||
      capacity < (h - 1) * stride + w || frame.level1[1] > 4095 || frame.source_max_pq > 4095 ||
      target.peak_pq < 2055 || target.peak_pq > 4095)
    return false;
  static const Transfer table;
  Mapper mapper(table, target, frame, trim);
  constexpr size_t limit = 12;
  const size_t workers = w * h < 500000 ? 1 : std::clamp<long>(sysconf(_SC_NPROCESSORS_ONLN), 1, limit);
  std::array<Rows, limit> jobs{};
  for (size_t i = 0; i < workers; ++i)
    jobs[i] = {&mapper, rgba, dst, pitch, stride, w, h * i / workers, h * (i + 1) / workers, false};
  return RunRows(jobs, workers);
}

}  // namespace low_latency
}  // namespace mpv
