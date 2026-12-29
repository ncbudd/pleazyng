// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstddef>
#include <cstring>
#include <vector>

#include "../../../shared/mpv/standard_dv_picture.h"

namespace mpv::windv {

// The renderer owns the input only during the callback. Keep exactly one
// waiting picture in addition to the one held by the presentation thread.
// The session lock serializes Offer, Take and Reset.
class PictureQueue {
 public:
  enum class Result { kAccepted, kRepeat, kInvalid, kOverloaded };

  Result Offer(const pleazyng_standard_dv_frame_v2& meta, const uint16_t* pixels, size_t length) {
    const auto& f = meta.frame;
    if (!pixels || f.version != PLEAZYNG_STANDARD_DV_FRAME_VERSION_2 || f.size != sizeof(meta) || !f.sequence ||
        !f.width || !f.height || f.width > 3840 || f.height > 2160 || length != size_t{4} * f.width * f.height ||
        f.trim_count > PLEAZYNG_STANDARD_DV_MAX_TRIMS || meta.block_count > PLEAZYNG_STANDARD_DV_MAX_BLOCKS)
      return Result::kInvalid;
    for (uint32_t i = 0; i < meta.block_count; ++i) {
      if (!meta.blocks[i].length || meta.blocks[i].length > PLEAZYNG_STANDARD_DV_MAX_BLOCK_BYTES)
        return Result::kInvalid;
    }
    if (pending_) {
      if (f.sequence < frame_.frame.sequence) return Result::kInvalid;
      if (f.sequence == frame_.frame.sequence) {
        if (!SameDvPicture(frame_.frame, f) || frame_.block_count != meta.block_count) return Result::kInvalid;
        for (uint32_t i = 0; i < meta.block_count; ++i) {
          const auto& a = frame_.blocks[i];
          const auto& b = meta.blocks[i];
          if (a.level != b.level || a.length != b.length || std::memcmp(a.data, b.data, b.length))
            return Result::kInvalid;
        }
        return Result::kRepeat;
      }
      if (++misses_ >= 3) return Result::kOverloaded;
      ++replaced_;
    }
    // Only the newest picture may wait behind an outstanding DXGI flip.
    // The adapter refreshes the metadata after a gap in presented IDs.
    samples_.assign(pixels, pixels + length);
    frame_ = meta;
    pending_ = true;
    return Result::kAccepted;
  }

  bool Take(pleazyng_standard_dv_frame_v2& meta, std::vector<uint16_t>& samples) {
    if (!pending_) return false;
    samples.swap(samples_);
    meta = frame_;
    Reset();
    return true;
  }
  bool pending() const { return pending_; }
  uint64_t replaced() const { return replaced_; }
  void Reset() {
    pending_ = false;
    misses_ = 0;
  }
  void NewSource() {
    Reset();
    replaced_ = 0;
  }
  void ReleaseStorage() { std::vector<uint16_t>().swap(samples_); }

 private:
  pleazyng_standard_dv_frame_v2 frame_{};
  std::vector<uint16_t> samples_;
  bool pending_ = false;
  unsigned misses_ = 0;
  uint64_t replaced_ = 0;
};
}  // namespace mpv::windv
