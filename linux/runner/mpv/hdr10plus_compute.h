// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// Include after the GLES 3.1 declarations (epoxy in the player).
#include <cstring>

#include "dv_compute_shaders.h"
#include "hdr10plus_rgb.h"
#include "standard_dv_frame.h"

namespace mpv::hdr10plus {

// One instance per private mpv GL context, used only on its render thread.
// The context owns the GL names, like the reconstructed picture texture.
// A shader, allocation, synchronization or readback failure leaves the same
// source FBO available for the CPU path. Never re-render a second movie frame.
class Compute {
 public:
  bool Pack(GLuint texture, int version, const pleazyng_standard_dv_frame& frame, uint32_t* dst, size_t stride,
            size_t capacity, Hdr10PlusFrame& result) {
    result = {};
    const size_t w = frame.width, h = frame.height;
    if (disabled_ || !texture || !dst || version < -1 || version > 1 || !w || w > 4096 || !h || h > 2160 ||
        stride < w || stride > SIZE_MAX / h || capacity < (h - 1) * stride + w || frame.source_max_pq > 4095 ||
        frame.source_min_pq > frame.source_max_pq || frame.level1[1] > 4095)
      return false;
    GLint left = 0, top = 0, right = frame.width, bottom = frame.height;
    if (frame.flags & PLEAZYNG_STANDARD_DV_ACTIVE_AREA) {
      left = frame.active_area[0];
      top = frame.active_area[2];
      right -= frame.active_area[1];
      bottom -= frame.active_area[3];
      if (left >= right || top >= bottom) return false;
    }
    if (!Supported()) return false;
    State state;
    static const low_latency::Transfer transfer;
    if (!program_ && !Init(transfer)) return Disable();
    const DvTarget full{4095, {}};
    const low_latency::Mapper mapper(transfer, full, frame);
    glUseProgram(program_);
    glBindTexture(GL_TEXTURE_2D, texture);
    glBindSampler(0, sampler_);
    glUniform1i(source_, 0);
    glUniform1i(black_, static_cast<int>(mapper.black));
    glUniform1i(meter_, version >= 0);
    glUniform4i(area_, left, top, right, bottom);
    glUniform2i(size_, frame.width, frame.height);
    glUniform3fv(opponent_, 3, mapper.nonlinear);
    glUniform3fv(gamut_, 3, mapper.linear);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, tables_);
    static constexpr uint32_t empty[kHeader]{};
    auto* data = Run(w, h, 64, 16, empty);
    if (!data) return Disable();
    Hdr10PlusFrame candidate;
    candidate.max_nits = std::lround(transfer.nits[frame.source_max_pq]);
    candidate.min_0001_nits = std::min(65535L, std::lround(10000 * transfer.nits[frame.source_min_pq]));
    candidate.static_pq = version < 0;
    const unsigned count = (right - left) * (bottom - top);
    const bool ok = !data[1281] && (version < 0 || Summarize(data, count, version, candidate)) && candidate.Valid(version);
    if (!Read(data, ok, dst, w, h, stride)) return false;
    result = candidate;
    return true;
  }

  bool PackDv(GLuint texture, const pleazyng_standard_dv_frame& frame, const PreparedStandardDvFrame& prepared,
              const DvTarget& target, uint32_t* dst, size_t stride, size_t capacity) {
    const size_t w = frame.width, h = frame.height;
    const bool player = target.peak_pq != 0;
    const auto& batch = prepared.packets;
    if (disabled_ || !texture || !dst || !w || w > 4096 || (w & 1) || !h || h > 2160 || stride < w ||
        stride > SIZE_MAX / h || capacity < (h - 1) * stride + w || !frame.sequence ||
        frame.sequence != prepared.sequence || frame.pts_ns != prepared.pts_ns ||
        !batch.count || batch.count > batch.packets.size() ||
        batch.count * StandardDvPacketBatch::kPixelsPerPacket > w * h ||
        (player && (target.peak_pq < 2055 || target.peak_pq > 4095 || frame.source_max_pq > 4095 ||
                    frame.level1[1] > 4095)) || !Supported())
      return false;

    State state;
    auto& shader = player ? player_ : standard_;
    if (!shader) {
      const char* parts[] = {dv_compute::kPairs, player ? dv_compute::kLowLatency : dv_compute::kStandard};
      if (!Build(shader, parts, 2)) return Disable();
    }
    auto location = [shader](const char* name) { return glGetUniformLocation(shader, name); };
    glUseProgram(shader);
    glBindTexture(GL_TEXTURE_2D, texture);
    glBindSampler(0, sampler_);
    glUniform1i(location("picture"), 0);
    glUniform2i(location("extent"), w, h);
    uint32_t header[kHeader]{};
    if (player) {
      static const low_latency::Transfer transfer;
      const low_latency::Mapper m(transfer, target, frame, prepared.trim);
      glUniform4f(location("limits"), m.black, m.peak, m.knee, m.roll);
      glUniform2f(location("saturation"), m.saturation_gain, m.chroma_weight);
      glUniform3fv(location("opponent[0]"), 3, m.nonlinear);
      glUniform3fv(location("gamut[0]"), 3, m.linear);
      glUniform3fv(location("sink[0]"), 3, target.gamut.data());
      glUniform3fv(location("positive[0]"), 3, m.add[0]);
      glUniform3fv(location("negative[0]"), 3, m.subtract[0]);
      // Refresh the adjusted table on each trimmed frame and once on
      // return to neutral. A previous scene must not grade the next one.
      if (!player_tables_) {
        glGenBuffers(1, &player_tables_);
        if (!player_tables_) return Disable();
        glBindBuffer(GL_SHADER_STORAGE_BUFFER, player_tables_);
        glBufferData(GL_SHADER_STORAGE_BUFFER, sizeof(transfer.nits) + sizeof(transfer.pq), nullptr, GL_DYNAMIC_DRAW);
        glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, sizeof(transfer.nits), transfer.nits);
      }
      glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 1, player_tables_);
      if (m.tone || refresh_curve_)
        glBufferSubData(GL_SHADER_STORAGE_BUFFER, sizeof(transfer.nits), sizeof(transfer.pq), m.Codes());
      refresh_curve_ = m.tone;
    } else {
      static_assert(StandardDvPacketBatch::kMaxPackets * StandardDvPacketBatch::kPacketBytes < kHeader);
      glUniform1ui(location("prefixPixels"), batch.count * StandardDvPacketBatch::kPixelsPerPacket);
      for (size_t i = 0; i < batch.count; ++i)
        std::copy(batch.packets[i].begin(), batch.packets[i].end(), header + i * StandardDvPacketBatch::kPacketBytes);
    }
    auto* data = Run(w, h, 32, 8, header);
    if (!data) return Disable();
    return Read(data, !data[kHeader - 1], dst, w, h, stride);
  }

 private:
  GLuint player_ = 0, standard_ = 0, player_tables_ = 0;
  bool refresh_curve_ = true;
  static constexpr size_t kHeader = 1282;
  GLuint program_ = 0, sampler_ = 0, output_ = 0, tables_ = 0;
  GLint source_ = -1, black_ = -1, meter_ = -1, area_ = -1, size_ = -1, opponent_ = -1, gamut_ = -1;
  size_t allocated_ = 0;
  bool disabled_ = false;

  bool Supported() {
    if (output_) return true;
    GLint major = 0, minor = 0;
    glGetIntegerv(GL_MAJOR_VERSION, &major);
    glGetIntegerv(GL_MINOR_VERSION, &minor);
    return major > 3 || (major == 3 && minor >= 1) || Disable();
  }

  const uint32_t* Run(size_t w, size_t h, size_t group_w, size_t group_h, const uint32_t (&header)[kHeader]) {
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, output_);
    const size_t bytes = (kHeader + w * h) * sizeof(uint32_t);
    if (bytes != allocated_) {
      glBufferData(GL_SHADER_STORAGE_BUFFER, bytes, nullptr, GL_STREAM_READ);
      allocated_ = bytes;
    }
    glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, sizeof(header), header);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, output_);
    if (glGetError() != GL_NO_ERROR) return nullptr;
    glDispatchCompute((w + group_w - 1) / group_w, (h + group_h - 1) / group_h, 1);
    glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);
    if (glGetError() != GL_NO_ERROR) return nullptr;
    return static_cast<const uint32_t*>(glMapBufferRange(GL_SHADER_STORAGE_BUFFER, 0, bytes, GL_MAP_READ_BIT));
  }

  bool Read(const uint32_t* data, bool ok, uint32_t* dst, size_t w, size_t h, size_t stride) {
    if (ok) {
      for (size_t row = 0; row < h; ++row)
        std::memcpy(dst + row * stride, data + kHeader + row * w, w * sizeof(uint32_t));
    }
    if (!glUnmapBuffer(GL_SHADER_STORAGE_BUFFER) || glGetError() != GL_NO_ERROR) return Disable();
    return ok;
  }

  bool Disable() {
    disabled_ = true;
    // Discard errors from this optional path before the synchronous fallback.
    for (int i = 0; i < 8 && glGetError() != GL_NO_ERROR; ++i) {}
    return false;
  }

  // libmpv can retain state between renders. Preserve indexed ranges as well
  // as generic bindings. No FBO, pixel-store or raster state changes here.
  struct State {
    GLint program{}, unit{}, texture{}, sampler{}, buffer{}, bindings[2]{};
    GLint64 start[2]{}, length[2]{};
    State() {
      glGetIntegerv(GL_CURRENT_PROGRAM, &program);
      glGetIntegerv(GL_ACTIVE_TEXTURE, &unit);
      glActiveTexture(GL_TEXTURE0);
      glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
      glGetIntegerv(GL_SAMPLER_BINDING, &sampler);
      glGetIntegerv(GL_SHADER_STORAGE_BUFFER_BINDING, &buffer);
      for (GLuint i = 0; i < 2; ++i) {
        glGetIntegeri_v(GL_SHADER_STORAGE_BUFFER_BINDING, i, &bindings[i]);
        glGetInteger64i_v(GL_SHADER_STORAGE_BUFFER_START, i, &start[i]);
        glGetInteger64i_v(GL_SHADER_STORAGE_BUFFER_SIZE, i, &length[i]);
      }
    }
    ~State() {
      for (GLuint i = 0; i < 2; ++i) {
        if (bindings[i] && length[i] > 0)
          glBindBufferRange(GL_SHADER_STORAGE_BUFFER, i, bindings[i], start[i], length[i]);
        else
          glBindBufferBase(GL_SHADER_STORAGE_BUFFER, i, bindings[i]);
      }
      glBindBuffer(GL_SHADER_STORAGE_BUFFER, buffer);
      glBindTexture(GL_TEXTURE_2D, texture);
      glBindSampler(0, sampler);
      glActiveTexture(unit);
      glUseProgram(program);
    }
  };

  static bool Summarize(const uint32_t* data, unsigned pixels, int version, Hdr10PlusFrame& result) {
    Statistics stats;
    std::copy_n(data, 1024, stats.bins);
    stats.y.above100 = data[1280];
    // The wire quantizer is monotone. Rank in 256 wire bins instead of
    // sorting millions of luminance samples read back from the GPU.
    uint64_t sum = 0;
    for (int code = 255; code >= 0; --code) {
      if (sum <= pixels / 10000) stats.y.top[0] = code * 160;
      sum += data[1024 + code];
    }
    return sum == pixels && stats.Payload(version, pixels, result);
  }

  bool Build(GLuint& program, const char* const* parts, GLsizei count) {
    GLuint shader = glCreateShader(GL_COMPUTE_SHADER);
    if (!shader) return false;
    glShaderSource(shader, count, parts, nullptr);
    glCompileShader(shader);
    GLint success = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &success);
    if (success) {
      program = glCreateProgram();
      glAttachShader(program, shader);
      glLinkProgram(program);
      glGetProgramiv(program, GL_LINK_STATUS, &success);
    }
    glDeleteShader(shader);
    if (!success || !program) return false;
    if (output_) return true;
    glGenSamplers(1, &sampler_);
    glSamplerParameteri(sampler_, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glSamplerParameteri(sampler_, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glGenBuffers(1, &output_);
    return sampler_ && output_;
  }

  bool Init(const low_latency::Transfer& transfer) {
    const char* source = R"glsl(#version 310 es
precision highp float;
precision highp int;
layout(local_size_x=16, local_size_y=8) in;
layout(std430, binding=0) buffer Raster { uint bins[1282]; uint rgb[]; };
layout(std430, binding=1) readonly buffer Tables { float light[4096]; uint codes[16385]; };
uniform highp sampler2D picture;
uniform ivec2 extent;
uniform ivec4 area;
uniform int black;
uniform bool meter;
uniform vec3 opponent[3];
uniform vec3 gamut[3];
shared uint counts[1281];
void convertPixel(ivec2 p) {
  if (any(greaterThanEqual(p, extent))) return;
  vec3 raw = floor(texelFetch(picture, p, 0).rgb * 65535.0 + 0.5);
  if (any(greaterThan(raw, vec3(4095.0)))) { atomicOr(bins[1281], 1u); return; }
  vec3 v = raw - vec3(float(black), 2048.0, 2048.0);
  vec3 source;
  for (int c = 0; c < 3; ++c)
    source[c] = light[int(clamp(dot(v, opponent[c]) + 0.5, 0.0, 4095.0))];
  uvec3 q;
  for (int c = 0; c < 3; ++c) {
    float relative = clamp(dot(source, gamut[c]) * 0.0001, 0.0, 1.0);
    q[c] = codes[int(sqrt(sqrt(relative)) * 16384.0 + 0.5)];
  }
  uvec3 code = q >> 17u;
  rgb[p.y * extent.x + p.x] = (code.r << 20u) | (code.g << 10u) | code.b;
  if (meter && all(greaterThanEqual(p, area.xy)) && all(lessThan(p, area.zw))) {
    atomicAdd(counts[max(code.r, max(code.g, code.b))], 1u);
    uvec3 n = q & 131071u;
    uint y = n.r * 2627u + n.g * 6780u + n.b * 593u;
    if (y > 10000000u) atomicAdd(counts[1280], 1u);
    uint wire = min(255u, ((y + 5000u) / 10000u + 80u) / 160u);
    atomicAdd(counts[1024u + wire], 1u);
  }
}
void main() {
  uint id = gl_LocalInvocationIndex;
  if (meter) {
    for (uint i = id; i < 1281u; i += 128u) counts[i] = 0u;
    barrier();
  }
  ivec2 p = ivec2(gl_WorkGroupID.xy) * ivec2(64,16) + ivec2(gl_LocalInvocationID.xy);
  for (int y = 0; y < 16; y += 8)
    for (int x = 0; x < 64; x += 16) convertPixel(p + ivec2(x,y));
  if (meter) {
    barrier();
    for (uint i = id; i < 1281u; i += 128u)
      if (counts[i] != 0u) atomicAdd(bins[i], counts[i]);
  }
}
)glsl";
    if (!Build(program_, &source, 1)) return false;
    source_ = glGetUniformLocation(program_, "picture");
    black_ = glGetUniformLocation(program_, "black");
    meter_ = glGetUniformLocation(program_, "meter");
    area_ = glGetUniformLocation(program_, "area");
    size_ = glGetUniformLocation(program_, "extent");
    opponent_ = glGetUniformLocation(program_, "opponent[0]");
    gamut_ = glGetUniformLocation(program_, "gamut[0]");
    glGenBuffers(1, &tables_);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER, tables_);
    constexpr size_t size = 16385 * sizeof(uint32_t);
    glBufferData(GL_SHADER_STORAGE_BUFFER, sizeof(transfer.nits) + size, nullptr, GL_STATIC_DRAW);
    glBufferSubData(GL_SHADER_STORAGE_BUFFER, 0, sizeof(transfer.nits), transfer.nits);
    glBufferSubData(GL_SHADER_STORAGE_BUFFER, sizeof(transfer.nits), size, Quantized(transfer));
    return source_ >= 0 && black_ >= 0 && meter_ >= 0 && area_ >= 0 && size_ >= 0 && opponent_ >= 0 && gamut_ >= 0 &&
           output_ && tables_ && sampler_ && glGetError() == GL_NO_ERROR;
  }
};

}  // namespace mpv::hdr10plus
