#pragma once
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <string_view>
#include <vector>
#if defined(__ARM_NEON)
#include <arm_neon.h>
#endif

namespace pleazyng_tv {
inline bool supportsHdDecoder(std::string_view decoder, std::string_view format) {
  return decoder == "v4l2m2m-copy" ||
         (decoder == "no" && (format == "yuv420p" || format == "yuvj420p" || format == "nv12"));
}


// Single-frame filter. Average the four immediate neighbours, attenuate
// low-contrast residuals and limit edge overshoot to four code values.
// Two cached scanlines keep every tap on the original frame.
inline void enhanceHd(uint8_t* rgba, int width, int height, size_t stride, std::vector<uint8_t>& rows) {
  if (width < 3 || height < 3) return;
  const size_t bytes = size_t(width) * 4;
  rows.resize(bytes * 2);
  auto* above = rows.data();
  auto* center = above + bytes;
  std::memcpy(above, rgba, bytes);
  for (int y = 1; y < height - 1; ++y) {
    auto* out = rgba + y * stride;
    const auto* below = out + stride;
    std::memcpy(center, out, bytes);
    size_t x = 4;
#if defined(__ARM_NEON)
    for (; x + 16 <= bytes - 4; x += 16) {
      const auto h = vrhaddq_u8(vld1q_u8(center + x - 4), vld1q_u8(center + x + 4));
      const auto v = vrhaddq_u8(vld1q_u8(above + x), vld1q_u8(below + x));
      const auto avg = vrhaddq_u8(h, v);
      const auto c = vld1q_u8(center + x);
      const auto d = vabdq_u8(c, avg);
      const auto boost = vminq_u8(vshrq_n_u8(d, 2), vdupq_n_u8(4));
      const auto sharp = vbslq_u8(vcgeq_u8(c, avg), vqaddq_u8(c, boost), vqsubq_u8(c, boost));
      const auto smooth = vrhaddq_u8(c, vrhaddq_u8(c, avg));
      const auto filtered = vbslq_u8(vcleq_u8(d, vdupq_n_u8(6)), smooth, sharp);
      vst1q_u8(out + x, vbslq_u8(vreinterpretq_u8_u32(vdupq_n_u32(0xff000000u)), c, filtered));
    }
#endif
    for (; x < bytes - 4; ++x) {
      if (x % 4 == 3) continue;
      const int h = (center[x - 4] + center[x + 4] + 1) / 2;
      const int v = (above[x] + below[x] + 1) / 2;
      const int avg = (h + v + 1) / 2;
      const int c = center[x], diff = c - avg;
      out[x] = std::abs(diff) <= 6 ? (c + (c + avg + 1) / 2 + 1) / 2
                                  : std::clamp(c + std::clamp(diff / 4, -4, 4), 0, 255);
    }
    std::swap(above, center);
  }
}
}  // namespace pleazyng_tv
