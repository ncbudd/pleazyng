// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "dv_sink.h"
#include "dv_trim.h"

namespace mpv::low_latency {

struct Transfer {
  float nits[4096];
  float pq[16385];
  Transfer() {
    constexpr double c1 = 3424. / 4096, c2 = 2413. / 128, c3 = 2392. / 128;
    constexpr double m1 = 2610. / 16384, m2 = 2523. / 32;
    for (int i = 0; i <= 4095; ++i) {
      double t = std::pow(i / 4095., 1 / m2);
      nits[i] = static_cast<float>(10000 * std::pow(std::max(t - c1, 0.) / (c2 - c3 * t), 1 / m1));
    }
    // Fourth-root indexing retains sub-nit precision near black.
    for (int i = 0; i <= 16384; ++i) {
      double t = std::pow(i / 16384., 4 * m1);
      pq[i] = static_cast<float>(std::pow((c1 + c2 * t) / (1 + c3 * t), m2));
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
    black = (frame.flags & PLEAZYNG_STANDARD_DV_IPT) ? 0.f : 256.f;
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

  void Rgb(const uint16_t* p, float* rgb) const {
    float value[3];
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
  }

  Yuv Map(const uint16_t* p) const {
    float rgb[3];
    Rgb(p, rgb);
    float luma = .2627f * rgb[0] + .678f * rgb[1] + .0593f * rgb[2];
    return {luma, (rgb[2] - luma) / 1.8814f, (rgb[0] - luma) / 1.4746f};
  }
};

}  // namespace mpv::low_latency
