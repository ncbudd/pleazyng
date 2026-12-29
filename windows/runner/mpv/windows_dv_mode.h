// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <cstdint>
#include <cstring>

namespace mpv::windv {

// Layout of the public NVIDIA NV_HDR_COLOR_DATA_V2 and NV_HDR_CAPABILITIES_V2.
// The driver API is optional. Only full-range RGB8 can carry the Standard tunnel.
// https://github.com/NVIDIA/nvapi/blob/main/nvapi.h
struct Color {
  uint32_t version = 52u | (2u << 16);
  uint32_t command = 0, mode = 0, descriptor = 0;
  uint16_t mastering[12]{};
  uint32_t format = 0, range = 0, bpc = 0;
};
struct Caps {
  uint32_t version = 60u | (2u << 16);
  uint32_t flags = 0, descriptor = 0;
  uint16_t mastering[11]{};
  uint16_t padding = 0;
  uint32_t vendor = 0;
  uint16_t target[10]{};
};
static_assert(sizeof(Color) == 52 && sizeof(Caps) == 60);
constexpr uint32_t kDolby = 7, kEightBits = 2;
inline bool Standard(const Caps& caps, bool uhd60) {
  const unsigned version = caps.vendor & 7u;
  const unsigned link = (caps.vendor >> 19) & 3u;
  if (!(caps.flags & 32u) || (uhd60 && !(caps.vendor & (1u << 11)))) return false;
  return (version == 2 && link >= 2) || (version == 1 && link == 1);
}
inline bool Tunnel(const Color& c) { return c.mode == kDolby && !c.format && !c.range && c.bpc == kEightBits; }

inline bool SameOutput(const Color& a, const Color& b) {
  return a.mode == b.mode && a.format == b.format && a.range == b.range && a.bpc == b.bpc &&
         a.descriptor == b.descriptor && std::memcmp(a.mastering, b.mastering, sizeof(a.mastering)) == 0;
}

// Control returns true only on NVAPI_OK. Restore even if SET reports failure
// after partially applying a change. Do not overwrite another owner's new mode.
template <class Driver>
class Mode {
 public:
  explicit Mode(Driver& driver) : driver_(driver) {}
  Mode(const Mode&) = delete;
  ~Mode() { Restore(); }

  bool Enter() {
    if (claimed_ || !driver_.Control(saved_) || (saved_.mode != 0 && saved_.mode != 2)) return false;
    Color requested;
    requested.command = 1;
    requested.mode = kDolby;
    requested.bpc = kEightBits;
    claimed_ = true;
    if (driver_.Control(requested) && Confirm()) {
      entered_ = true;
      return true;
    }
    Restore();
    return false;
  }
  bool Confirm() {
    Color current;
    return claimed_ && driver_.Control(current) && Tunnel(current);
  }
  bool Restore() {
    if (!claimed_) return true;
    Color current;
    // A disconnected or unavailable display may have changed owners.
    // Retain the claim for a retry without writing to an unknown mode.
    if (!driver_.Control(current)) return false;
    if (current.mode != kDolby && (entered_ || current.mode != saved_.mode)) {
      // A third party can select our previous mode with different mastering,
      // quantization or bit depth. That state belongs to the new owner.
      claimed_ = false;
      return true;
    }
    // Until verified, a failed restore can leave our own partial state.
    entered_ = false;
    Color restore = saved_;
    restore.command = 1;
    Color readback;
    if (!driver_.Control(restore) || !driver_.Control(readback) || !SameOutput(readback, saved_)) return false;
    claimed_ = false;
    return true;
  }

 private:
  Driver& driver_;
  Color saved_;
  bool claimed_ = false, entered_ = false;
};
}  // namespace mpv::windv
