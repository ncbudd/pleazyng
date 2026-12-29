// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace mpv::dv_compute {

// Both transports start with the same reconstructed RGBA16 picture. Each
// invocation owns a complete horizontal pair so the chroma average does not
// depend on work group order. The last header word is the shared error flag.
inline constexpr char kPairs[] = R"glsl(#version 310 es
precision highp float;
precision highp int;
layout(local_size_x=16, local_size_y=8) in;
layout(std430, binding=0) buffer Raster { uint header[1282]; uint rgb[]; };
uniform highp sampler2D picture;
uniform ivec2 extent;
uint carrier(uint y, uint c) {
  return ((c >> 4u) << 16u) | ((y >> 4u) << 8u) | ((c & 15u) << 4u) | (y & 15u);
}
uvec3 sample12(ivec2 p) {
  return uvec3(floor(texelFetch(picture, p, 0).rgb * 65535.0 + 0.5));
}
void emitPair(uint at, uvec3 a, uvec3 b);
void main() {
  ivec2 p = ivec2(gl_GlobalInvocationID.xy) * ivec2(2, 1);
  if (any(greaterThanEqual(p, extent))) return;
  if (any(notEqual(textureSize(picture, 0), extent))) {
    atomicOr(header[1281], 1u);
    return;
  }
  uvec3 a = sample12(p), b = sample12(p + ivec2(1,0));
  if (any(greaterThan(a | b, uvec3(4095u)))) {
    atomicOr(header[1281], 1u);
    return;
  }
  emitPair(uint(p.y * extent.x + p.x), a, b);
}
)glsl";

// The adapter supplies the exact CRC-protected bytes for the next flip.
// The three copies cross row boundaries. All remaining pixels retain every
// chroma bit. No floating point colour transform is allowed in this path.
inline constexpr char kStandard[] = R"glsl(
uniform uint prefixPixels;
uint encode(uint pos, uint y, uint c) {
  if (pos < prefixPixels) {
    uint idx = (pos / 3072u) * 128u + ((pos >> 3u) & 127u);
    uint bit = (header[idx] >> (7u - (pos & 7u))) & 1u;
    uint parity = uint(bitCount((c >> 1u) ^ y)) & 1u;
    c = (c & ~1u) | (bit ^ parity);
  }
  return carrier(y, c);
}
void emitPair(uint at, uvec3 a, uvec3 b) {
  uvec2 chroma = (a.gb + b.gb + 1u) >> 1u;
  rgb[at] = encode(at, a.r, chroma.x);
  rgb[at + 1u] = encode(at + 1u, b.r, chroma.y);
}
)glsl";

// The player-led mode uses the sink-gamut limits, shoulder, tone table and
// six colour sectors already computed by low_latency::Mapper. Unlike a
// Standard carrier, all twelve bits of each sample are picture data.
inline constexpr char kLowLatency[] = R"glsl(
layout(std430, binding=1) readonly buffer Tables { float light[4096]; float pq[16385]; };
uniform vec3 opponent[3], gamut[3], sink[3], positive[3], negative[3];
uniform vec4 limits;
uniform vec2 saturation;
const vec3 weights = vec3(0.2627, 0.678, 0.0593);
// Match the order of the scalar and vector matrix sums. Reassociating
// them near a half-code boundary can select a different transfer entry.
float dot3(vec3 a, vec3 b) {
  vec3 products = a * b;
  return (products.x + products.y) + products.z;
}
vec3 mapPixel(uvec3 raw) {
  vec3 v = vec3(raw) - vec3(limits.x, 2048.0, 2048.0);
  vec3 source, linear;
  for (int c = 0; c < 3; ++c)
    source[c] = light[int(clamp(dot3(v, opponent[c]) + 0.5, 0.0, 4095.0))];
  for (int c = 0; c < 3; ++c) linear[c] = max(0.0, dot3(source, gamut[c]));
  vec3 hi = max(vec3(0.0), linear - max(linear.yzx, linear.zxy));
  vec3 lo = max(vec3(0.0), min(linear.yzx, linear.zxy) - linear);
  for (int c = 0; c < 3; ++c)
    linear[c] = max(0.0, linear[c] + (dot3(hi, positive[c]) + dot3(lo, negative[c])));
  float peak = limits.y, knee = limits.z, roll = limits.w;
  float maximum = max(linear.x, max(linear.y, linear.z));
  float gain = 1.0;
  if (maximum > knee) {
    float over = maximum - knee;
    gain = min(peak, knee + over / (1.0 + roll * over)) / maximum;
  }
  float neutral = dot3(weights, linear);
  float sat = saturation.x * (1.0 + saturation.y * (1.0 - gain));
  if (sat > 1.0) {
    float low = min(linear.x, min(linear.y, linear.z));
    if (low < neutral) sat = min(sat, neutral / (neutral - low));
    if (maximum > neutral) sat = min(sat, max(0.0, (peak / gain - neutral) / (maximum - neutral)));
  }
  for (int c = 0; c < 3; ++c) {
    float s = dot3(sink[c], linear);
    if (s < 0.0 || (sat > 1.0 && s < neutral)) sat = min(sat, neutral / (neutral - s));
    if ((s * gain > peak || sat > 1.0) && s > neutral)
      sat = min(sat, max(0.0, (peak / gain - neutral) / (s - neutral)));
  }
  vec3 code = sqrt(sqrt(clamp(gain * (neutral + sat * (linear - neutral)) * 0.0001, 0.0, 1.0)));
  for (int c = 0; c < 3; ++c) code[c] = pq[int(code[c] * 16384.0 + 0.5)];
  float y = dot3(weights, code);
  return vec3(y, (code.b - y) / 1.8814, (code.r - y) / 1.4746);
}
void emitPair(uint at, uvec3 a, uvec3 b) {
  vec3 left = mapPixel(a), right = mapPixel(b);
  uvec2 c = uvec2(clamp(2048.5 + 1792.0 * (left.yz + right.yz), 256.0, 3840.0));
  uvec2 y = uvec2(clamp(256.5 + 3504.0 * vec2(left.x,right.x), 256.0, 3760.0));
  rgb[at] = carrier(y.x, c.x);
  rgb[at + 1u] = carrier(y.y, c.y);
}
)glsl";

}  // namespace mpv::dv_compute
