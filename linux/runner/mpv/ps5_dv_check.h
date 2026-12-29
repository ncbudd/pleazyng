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

inline bool Eligible(const DrmLeaseOffer& offer) {
  const auto& d = offer.driver;
  return d.can_request_standard_dv_lease() && d.ps5_edid_blob && d.standard_dv_property &&
         d.device == offer.target.device && d.connector == offer.target.connector;
}

// A preferred name can disambiguate connectors but is not a device identity.
// A second selectable output, even a non-PS5 one, needs an explicit choice.
inline std::optional<DrmLeaseTarget> Select(const std::vector<DrmLeaseOffer>& offers, const char* preferred) {
  const DrmLeaseOffer* selected = nullptr;
  for (const auto& offer : offers) {
    if ((preferred && offer.name != preferred) || !offer.driver.can_request_video_lease()) continue;
    if (selected) return std::nullopt;
    selected = &offer;
  }
  if (!selected || !Eligible(*selected)) return std::nullopt;
  return selected->target;
}

template <typename Ready>
bool Wait(WaylandDrmLease& lease, int timeout_ms, Ready ready) {
  const auto end = Clock::now() + std::chrono::milliseconds(timeout_ms);
  while (!interrupted && lease.Pump()) {
    if (ready()) return true;
    const auto left = std::chrono::duration_cast<std::chrono::milliseconds>(end - Clock::now()).count();
    if (left <= 0) return false;
    pollfd fds[] = {{lease.event_fd(), short(POLLIN | (lease.wants_write() ? POLLOUT : 0)), 0},
                    {lease.leased_fd(), POLLIN, 0}};
    if (poll(fds, 2, static_cast<int>(left)) < 0 && errno != EINTR) return false;
  }
  return false;
}

constexpr int kWidth = 3840, kHeight = 2160;

// Eight stationary neutral bars. Limited-range 12-bit Y'CbCr inside the
// full-range RGB8 tunnel. No clip, decoder, textures or audio are needed.
inline std::optional<PreparedStandardDvFrame> PackBars(const StandardDvFrameAdapter& adapter,
    uint32_t* pixels, size_t stride, size_t length, bool initial) {
  if (adapter.pq_rgb() || adapter.target().peak_pq) return std::nullopt;
  pleazyng_standard_dv_frame frame{};
  frame.version = PLEAZYNG_STANDARD_DV_FRAME_VERSION;
  frame.size = sizeof(frame);
  frame.width = kWidth;
  frame.height = kHeight;
  frame.sequence = initial ? 1 : 2;
  frame.pts_ns = initial ? 0 : 41708333;
  constexpr int16_t opponent[] = {9574, 0, 13802, 9574, -1540, -5348, 9574, 17610, 0};
  constexpr int16_t lms[] = {7222, 8771, 390, 2654, 12430, 1300, 0, 422, 15962};
  std::copy_n(opponent, 9, frame.opponent_to_rgb_q13);
  std::copy_n(lms, 9, frame.rgb_to_lms_q14);
  frame.source_max_pq = 3079;
  frame.source_diagonal = 42;
  frame.level1[1] = 1792;
  frame.level1[2] = 896;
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
        !output.Submit(*lease.presenter(), buffer, std::move(*frame))) return false;
    if (!Wait(lease, 3000, [&] { return !lease.presenter() || !lease.presenter()->pending(); }) ||
        !lease.presenter() || !lease.presenter()->standard_dv_signaled() ||
        !output.Acknowledge(*lease.presenter())) return false;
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

inline int Run(bool transmit) {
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
    const char* status = Eligible(offer) ? (d.ps5_pro_bridge ? kBridgeStandardDv : kPs5StandardDv)
                                         : d.error.empty() ? "no-ps5-dv-path" : d.error.c_str();
    std::string name = offer.name.substr(0, 80);
    for (char& c : name)
      if (c < 32 || c > 126) c = '?';
    std::printf("Connector %u (%s) %s\n", offer.target.connector, name.c_str(), status);
  }
  const auto target = Select(offers, std::getenv("PLEAZYNG_STANDARD_DV_CONNECTOR"));
  const char* policy = std::getenv("PLEAZYNG_HDR_OUTPUT");
  if (policy && !std::strcmp(policy, "sdr")) {
    std::fputs("Forced SDR is active. Check PLEAZYNG_HDR_OUTPUT.\n", stderr);
    return 2;
  }
  if (!target) {
    std::fputs("Need one PS5 DV lease offer. Check the kernel, the TV and compositor lease settings. "
               "For multiple outputs set PLEAZYNG_STANDARD_DV_CONNECTOR.\n", stderr);
    return 2;
  }
  if (!transmit) {
    std::puts("PS5 Standard DV candidate available. No lease requested or display changed.");
    return 0;
  }
  bool ok = !interrupted && lease.Request(*target) &&
            Wait(lease, 3000, [&] { return lease.presenter() != nullptr; }) && ShowBars(lease, target->connector);
  if (!ok) std::fprintf(stderr, "Signal test incomplete. %s %s\n", lease.Diagnostics().c_str(),
                        lease.presenter() ? lease.presenter()->error().c_str() : "");
  if (lease.presenter() && !lease.presenter()->Stop()) {
    std::fprintf(stderr, "Output cleanup failed. %s\n", lease.presenter()->error().c_str());
    ok = false;
  }
  lease.Release();
  return ok ? 0 : 3;
}
}  // namespace mpv::ps5_check
