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

#include "dv_mapping.h"

namespace mpv {
namespace low_latency {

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
