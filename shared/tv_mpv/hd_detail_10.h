#pragma once
#include <algorithm>
#include <cstddef>
#include <cstdint>
#if defined(__ARM_NEON)
#include <arm_neon.h>
#endif

namespace pleazyng_tv {
// Limited-range BT.709 YUV420P10LE -> straight RGBA. Work in 10-bit luma,
// keeping chroma unchanged, and round only at the final 8-bit texture write.
// Coefficients are Q15 scaled by 255/876 (Y) or 255/896 (Cb/Cr).
inline void detail10(uint8_t* dst, ptrdiff_t pitch, int w, int h, uint8_t* const* planes, const ptrdiff_t* strides) {
  auto row = [&](int plane, int y) { return reinterpret_cast<const uint16_t*>(planes[plane] + y * strides[plane]); };
  for (int y = 0; y < h; ++y) {
    const auto* mid = row(0, y);
    const auto* up = row(0, std::max(0, y - 1));
    const auto* down = row(0, std::min(h - 1, y + 1));
    const auto* u = row(1, y / 2);
    const auto* v = row(2, y / 2);
    auto* out = dst + y * pitch;
    int x = 0;
#if defined(__ARM_NEON)
    for (; x + 8 <= w; x += 8) {
      const auto center = vld1q_u16(mid + x);
      auto luma = vreinterpretq_s16_u16(center);
      if (x && x + 8 < w) {
        const auto lr = vhaddq_u16(vld1q_u16(mid + x - 1), vld1q_u16(mid + x + 1));
        const auto tb = vhaddq_u16(vld1q_u16(up + x), vld1q_u16(down + x));
        const auto avg = vreinterpretq_s16_u16(vrhaddq_u16(lr, tb));
        const auto delta = vsubq_s16(luma, avg);
        const auto edge = vmaxq_s16(vdupq_n_s16(-16), vminq_s16(vdupq_n_s16(16), vrshrq_n_s16(delta, 2)));
        const auto smooth = vrshrq_n_s16(vnegq_s16(delta), 2);
        luma = vaddq_s16(luma, vbslq_s16(vcleq_s16(vabsq_s16(delta), vdupq_n_s16(24)), smooth, edge));
      }
      auto chroma = [x](const uint16_t* p) {
        auto c = vshl_n_s16(vsub_s16(vreinterpret_s16_u16(vld1_u16(p + x / 2)), vdup_n_s16(512)), 5);
        auto both = vzip_s16(c, c);
        return vcombine_s16(both.val[0], both.val[1]);
      };
      const auto cb = chroma(u), cr = chroma(v);
      const auto yy = vqrdmulhq_n_s16(vshlq_n_s16(vsubq_s16(luma, vdupq_n_s16(64)), 5), 9539);
      const auto g = vaddq_s16(vqrdmulhq_n_s16(cb, -1747), vqrdmulhq_n_s16(cr, -4366));
      uint8x8x4_t rgba;
      rgba.val[0] = vqrshrun_n_s16(vaddq_s16(yy, vqrdmulhq_n_s16(cr, 14686)), 5);
      rgba.val[1] = vqrshrun_n_s16(vaddq_s16(yy, g), 5);
      rgba.val[2] = vqrshrun_n_s16(vaddq_s16(yy, vqrdmulhq_n_s16(cb, 17305)), 5);
      rgba.val[3] = vdup_n_u8(255);
      vst4_u8(out + 4 * x, rgba);
    }
#endif
    for (; x < w; ++x) {
      int luma = mid[x];
      if (x && x + 1 < w) {
        const int delta = luma - (mid[x - 1] + mid[x + 1] + up[x] + down[x] + 2) / 4;
        luma += (delta >= -24 && delta <= 24) ? -delta / 4 : std::clamp(delta / 4, -16, 16);
      }
      const int yy = (luma - 64) * 9539, cb = int(u[x / 2]) - 512, cr = int(v[x / 2]) - 512;
      auto quant = [](int n) { return uint8_t(std::clamp((n + 16384) / 32768, 0, 255)); };
      out[4 * x] = quant(yy + 14686 * cr);
      out[4 * x + 1] = quant(yy - 1747 * cb - 4366 * cr);
      out[4 * x + 2] = quant(yy + 17305 * cb);
      out[4 * x + 3] = 255;
    }
  }
}
}  // namespace pleazyng_tv
