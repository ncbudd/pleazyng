// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <poll.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <optional>
#include <thread>
#include <utility>
#include <vector>

#include "drm_standard_dv_output.h"
#include "ps5_drm_link.h"
#include "wayland_drm_lease.h"

// Standalone, explicit PS5 Linux diagnostics before starting GTK. Use the
// player's compositor, driver checks, packer, scanout pool and cleanup path.
namespace mpv::ps5_check {
using Clock = std::chrono::steady_clock;
inline volatile std::sig_atomic_t interrupted = 0;
inline void Cancel(int) { interrupted = 1; }

inline bool Eligible(const DrmLeaseOffer& offer, bool pq = false) {
  const auto& d = offer.driver;
  if (!d.ps5_edid_blob || d.device != offer.target.device || d.connector != offer.target.connector) return false;
  if (pq) return d.can_request_video_lease() && d.hdr10_property && !d.ps5_pro_bridge;
  return d.can_request_standard_dv_lease() && d.standard_dv_property;
}

// A preferred name can disambiguate connectors but is not a device identity.
// A second selectable output, even a non-PS5 one, needs an explicit choice.
inline std::optional<DrmLeaseTarget> Select(
    const std::vector<DrmLeaseOffer>& offers, const char* preferred, bool pq = false) {
  const DrmLeaseOffer* selected = nullptr;
  for (const auto& offer : offers) {
    if ((preferred && offer.name != preferred) || !offer.driver.can_request_video_lease()) continue;
    if (selected) return std::nullopt;
    selected = &offer;
  }
  if (!selected || !Eligible(*selected, pq)) return std::nullopt;
  return selected->target;
}

template <typename Ready>
bool Wait(WaylandDrmLease& lease, int timeout_ms, Ready ready) {
  const auto end = Clock::now() + std::chrono::milliseconds(timeout_ms);
  while (!interrupted && lease.Pump()) {
    if (ready()) return true;
    const auto left = std::chrono::duration_cast<std::chrono::milliseconds>(end - Clock::now()).count();
    if (left <= 0) return false;
    pollfd fds[] = {
        {lease.event_fd(), short(POLLIN | (lease.wants_write() ? POLLOUT : 0)), 0}, {lease.leased_fd(), POLLIN, 0}};
    if (poll(fds, 2, static_cast<int>(left)) < 0 && errno != EINTR) return false;
  }
  return false;
}

constexpr int kWidth = 3840, kHeight = 2160;

inline pleazyng_standard_dv_frame BarMetadata(unsigned sequence) {
  pleazyng_standard_dv_frame frame{};
  frame.version = PLEAZYNG_STANDARD_DV_FRAME_VERSION;
  frame.size = sizeof(frame);
  frame.width = kWidth;
  frame.height = kHeight;
  frame.sequence = sequence;
  frame.pts_ns = (sequence - 1) * 1001000000LL / 24;
  constexpr int16_t opponent[] = {9574, 0, 13802, 9574, -1540, -5348, 9574, 17610, 0};
  constexpr int16_t lms[] = {7222, 8771, 390, 2654, 12430, 1300, 0, 422, 15962};
  std::copy_n(opponent, 9, frame.opponent_to_rgb_q13);
  std::copy_n(lms, 9, frame.rgb_to_lms_q14);
  frame.source_max_pq = 3079;
  frame.source_diagonal = 42;
  frame.level1[1] = 1792;
  frame.level1[2] = 896;
  return frame;
}

// Eight stationary neutral bars. Limited-range 12-bit Y'CbCr inside the
// full-range RGB8 tunnel. No clip, decoder, textures or audio are needed.
inline std::optional<PreparedStandardDvFrame> PackBars(
    const StandardDvFrameAdapter& adapter, uint32_t* pixels, size_t stride, size_t length, bool initial) {
  if (adapter.pq_rgb() || adapter.target().peak_pq) return std::nullopt;
  auto frame = BarMetadata(initial ? 1 : 2);
  auto prepared = adapter.Prepare(frame, false);
  if (!prepared) return std::nullopt;
  std::vector<uint16_t> y(kWidth * kHeight), neutral(y.size(), 2048);
  for (int col = 0; col < kWidth; ++col) {
    const unsigned pq = 256 * (col / (kWidth / 8));
    y[col] = 256 + (pq * 3504 + 2047) / 4095;
  }
  for (int row = 1; row < kHeight; ++row) std::copy_n(y.data(), kWidth, y.data() + row * kWidth);
  const StandardDvPlane luma{y.data(), kWidth, y.size()}, chroma{neutral.data(), kWidth, neutral.size()};
  if (!PackStandardDvCarrier({luma, chroma, chroma}, kWidth, kHeight, prepared->packets, pixels, stride, length))
    return std::nullopt;
  return prepared;
}

inline bool ShowBars(WaylandDrmLease& lease, uint32_t connector) {
  DrmStandardDvOutput output;
  if (!lease.presenter() || !output.Configure(*lease.presenter(), connector, kWidth, kHeight, 24000.0 / 1001))
    return false;
  std::printf("3840x2160 at %.3f Hz. Check the TV mode and eight grey bars.\n", lease.presenter()->refresh_rate());
  std::fflush(stdout);
  // Clear scene refresh on the second flip. Hold the steady picture for
  // twelve seconds, then require fresh kernel readback on the final flip.
  for (int step = 0; step < 3; ++step) {
    auto buffer = output.Acquire();
    if (!buffer) return false;
    auto frame = PackBars(output.adapter(), buffer->pixels(), buffer->stride(), buffer->length(), step == 0);
    if (!frame || interrupted || !lease.Pump() || !lease.presenter() ||
        !output.Submit(*lease.presenter(), buffer, std::move(*frame)))
      return false;
    if (!Wait(lease, 3000, [&] { return !lease.presenter() || !lease.presenter()->pending(); }) || !lease.presenter() ||
        !lease.presenter()->standard_dv_signaled() || !output.Acknowledge(*lease.presenter()))
      return false;
    std::printf("Kernel confirmed flip %d. TV reception unverified.\n", step + 1);
    std::fflush(stdout);
    if (step == 1) {
      const auto start = Clock::now();
      Wait(lease, 12001, [&] { return !lease.presenter(); });
      if (interrupted || !lease.presenter() || Clock::now() - start < std::chrono::seconds(12)) return false;
    }
  }
  return true;
}

// Use the actual PQ converter and the same two scanout buffers as movie
// playback. Ramp only the last neutral bar, then present the identical
// final picture through static HDR10. The transfer is always PQ.
inline std::optional<PreparedStandardDvFrame> PackPqBars(
    const StandardDvFrameAdapter& adapter, uint32_t* pixels, size_t stride, size_t length, unsigned sequence,
    std::vector<uint16_t>& input) {
  if (!adapter.pq_rgb() || !sequence || sequence > 26) return std::nullopt;
  auto frame = BarMetadata(sequence);
  frame.level1[1] = 1792 + 48 * (std::min(sequence, 24u) - 1);
  auto prepared = adapter.Prepare(frame, false);
  if (!prepared) return std::nullopt;
  input.resize(4 * kWidth * kHeight);
  for (int x = 0; x < kWidth; ++x) {
    const unsigned bar = x / (kWidth / 8);
    const unsigned pq = bar == 7 ? frame.level1[1] : bar * 256;
    input[4 * x] = 256 + (pq * 3504 + 2047) / 4095;
    input[4 * x + 1] = input[4 * x + 2] = 2048;
    input[4 * x + 3] = 4095;
  }
  for (int row = 1; row < kHeight; ++row) std::copy_n(input.data(), 4 * kWidth, input.data() + row * 4 * kWidth);
  if (!adapter.Pack(frame, *prepared, input.data(), 4 * kWidth, input.size(), pixels, stride, length))
    return std::nullopt;
  return prepared;
}

inline bool ShowPq(WaylandDrmLease& lease, uint32_t connector) {
  DrmStandardDvOutput output;
  if (!lease.presenter() || !output.Configure(*lease.presenter(), connector, kWidth, kHeight, 24000.0 / 1001, true))
    return false;
  const int version = output.adapter().hdr10plus_version();
  std::printf(
      "3840x2160 at %.3f Hz. HDR10+ version %d (-1 means HDR10 only). TV reception unverified.\n",
      lease.presenter()->refresh_rate(), version);
  std::vector<uint16_t> input;
  unsigned dynamic = 0;
  for (unsigned step = 1; step <= 26; ++step) {
    const auto start = Clock::now();
    auto buffer = output.Acquire();
    if (!buffer || interrupted) return false;
    auto frame = PackPqBars(output.adapter(), buffer->pixels(), buffer->stride(), buffer->length(), step, input);
    if (!frame || interrupted || !lease.Pump() || !lease.presenter()) return false;
    const auto metadata = frame->hdr10plus;
    const bool clear = step == 25 && !metadata.static_pq;
    if (!output.Submit(*lease.presenter(), buffer, std::move(*frame), clear) ||
        !Wait(lease, 3000, [&] { return !lease.presenter() || !lease.presenter()->pending(); }) || !lease.presenter() ||
        !output.Acknowledge(*lease.presenter()))
      return false;
    const auto us = std::chrono::duration_cast<std::chrono::microseconds>(Clock::now() - start).count();
    std::printf("Frame %u, %lld us to flip, ", step, static_cast<long long>(us));
    if (lease.presenter()->hdr10plus_signaled()) {
      if (step > 24 || !metadata.Valid(version)) return false;
      ++dynamic;
      std::printf("HDR10+ ");
      for (auto byte : metadata.payload) std::printf("%02x", unsigned(byte));
    } else if (lease.presenter()->hdr10_signaled()) {
      std::printf("HDR10");
    } else {
      return false;
    }
    std::puts("");
    std::fflush(stdout);
    // Allow TV acquisition and inspection on both sides of the transition.
    if (step == 1 || step == 25) {
      const auto hold = Clock::now();
      Wait(lease, 5001, [&] { return !lease.presenter(); });
      if (interrupted || !lease.presenter() || Clock::now() - hold < std::chrono::seconds(5)) return false;
    } else {
      std::this_thread::sleep_until(start + std::chrono::nanoseconds(41708333));
    }
  }
  std::printf("Confirmed %u dynamic and %u static PQ flips.\n", dynamic, 26 - dynamic);
  return version < 0 || dynamic == 24;
}

inline int Run(bool transmit, bool pq = false) {
  std::signal(SIGINT, Cancel);
  std::signal(SIGTERM, Cancel);
  WaylandDrmLease lease;
  if (!lease.Start(nullptr) || !Wait(lease, 3000, [&] { return lease.discovery_complete(); })) {
    std::fprintf(stderr, "Wayland discovery failed. %s\n", lease.Diagnostics().c_str());
    return 2;
  }
  const auto offers = lease.Offers();
  std::puts(lease.Diagnostics().c_str());
  for (const auto& offer : offers) {
    const auto& d = offer.driver;
    const char* status = d.error.empty() ? "no-matching-ps5-path" : d.error.c_str();
    if (Eligible(offer, pq))
      status = pq ? (d.hdr10plus_property ? "HDR10+ candidate" : "HDR10 candidate")
                  : (d.ps5_pro_bridge ? kBridgeStandardDv : kPs5StandardDv);
    std::string name = offer.name.substr(0, 80);
    for (char& c : name)
      if (c < 32 || c > 126) c = '?';
    std::printf("Connector %u (%s) %s\n", offer.target.connector, name.c_str(), status);
  }
  const auto target = Select(offers, std::getenv("PLEAZYNG_STANDARD_DV_CONNECTOR"), pq);
  const char* policy = std::getenv("PLEAZYNG_HDR_OUTPUT");
  if (policy && !std::strcmp(policy, "sdr")) {
    std::fputs("Forced SDR is active. Check PLEAZYNG_HDR_OUTPUT.\n", stderr);
    return 2;
  }
  if (!target) {
    std::fputs(
        "Need one compatible PS5 lease offer. Check the kernel, the TV and compositor lease settings. "
        "For multiple outputs set PLEAZYNG_STANDARD_DV_CONNECTOR.\n",
        stderr);
    return 2;
  }
  if (!transmit) {
    std::puts(
        pq ? "PS5 PQ candidate available. No lease requested or display changed."
           : "PS5 Standard DV candidate available. No lease requested or display changed.");
    return 0;
  }
  bool ok = !interrupted && lease.Request(*target) && Wait(lease, 3000, [&] { return lease.presenter() != nullptr; }) &&
            (pq ? ShowPq(lease, target->connector) : ShowBars(lease, target->connector));
  if (!ok)
    std::fprintf(
        stderr, "Signal test incomplete. %s %s\n", lease.Diagnostics().c_str(),
        lease.presenter() ? lease.presenter()->error().c_str() : "");
  if (lease.presenter() && !lease.presenter()->Stop()) {
    std::fprintf(stderr, "Output cleanup failed. %s\n", lease.presenter()->error().c_str());
    ok = false;
  }
  lease.Release();
  return ok ? 0 : 3;
}
}  // namespace mpv::ps5_check
