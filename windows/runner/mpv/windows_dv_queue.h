// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstddef>
#include <cstring>
#include <vector>

#include "../../../shared/mpv/pleazyng_standard_dv_frame.h"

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
    if (pending_) {
      if (f.sequence < frame_.frame.sequence) return Result::kInvalid;
      if (f.sequence == frame_.frame.sequence) {
        // Only byte-identical metadata can be coalesced. Conflicting redraws
        // must never apply a new grade to the previous picture's pixels.
        const size_t header = offsetof(pleazyng_standard_dv_frame, trims) + f.trim_count * sizeof(f.trims[0]);
        const bool same = !std::memcmp(&frame_.frame, &f, header) && frame_.block_count == meta.block_count &&
                          !std::memcmp(frame_.blocks, meta.blocks, meta.block_count * sizeof(meta.blocks[0]));
        return same ? Result::kRepeat : Result::kInvalid;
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
