// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <array>
#include <cstdint>
#include <string>

namespace mpv {

// Hades HDR10PLUS_VSIF accepts only the vendor payload. KMS supplies the
// InfoFrame header and checksum. Keep it with the measured frame until flip.
struct Hdr10PlusFrame {
  std::array<uint8_t, 27> payload{};
  uint16_t max_nits = 0;
  uint16_t min_0001_nits = 0;

  bool Valid(int version) const {
    if ((version != 0 && version != 1) || payload[0] != 0x8b || payload[1] != 0x84 || payload[2] != 0x90 ||
        payload[3] != version * 64 || payload[26] != 0x40 || max_nits > 10000 ||
        (max_nits && min_0001_nits > max_nits * 10000))
      return false;
    // Generated Profile A has no authored curve, knee or anchors.
    for (int i = 14; i < 26; ++i)
      if (payload[i]) return false;
    return true;
  }
};

// Lease owned. The render thread copies the frame adapter, never this log.
class Hdr10PlusTrace {
 public:
  void Record(uint64_t sequence, const Hdr10PlusFrame& frame, int version) {
    // Diagnostic opt-in. Retain just the 27 vendor bytes of each unique
    // acknowledged picture, bounded to two minutes at up to 120 fps.
    if (version >= 0 && sequence > last_ && reference_.size() < 14400 * 55 && frame.Valid(version)) {
      last_ = sequence;
      constexpr char hex[] = "0123456789abcdef";
      for (uint8_t byte : frame.payload) {
        reference_ += hex[byte >> 4];
        reference_ += hex[byte & 15];
      }
      reference_ += '\n';
    }
  }
  const std::string& data() const { return reference_; }

 private:
  uint64_t last_ = 0;
  std::string reference_;
};

}  // namespace mpv
