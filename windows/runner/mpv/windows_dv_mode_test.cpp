// SPDX-License-Identifier: GPL-3.0-or-later
#include "windows_dv_mode.h"
#include "windows_dv_queue.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>

using namespace mpv::windv;

static void Check(bool ok) {
  if (!ok) std::abort();
}
#ifdef _WIN32
#include "windows_dv_pq.h"

static void TestPq() {
  using Microsoft::WRL::ComPtr;
  DXGI_OUTPUT_DESC1 d{};
  d.AttachedToDesktop = TRUE;
  d.ColorSpace = DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020;
  d.BitsPerColor = 10;
  d.MaxLuminance = 600;
  d.RedPrimary[0] = .68f;
  d.RedPrimary[1] = .32f;
  d.GreenPrimary[0] = .265f;
  d.GreenPrimary[1] = .69f;
  d.BluePrimary[0] = .15f;
  d.BluePrimary[1] = .06f;
  auto target = PqTarget(d);
  Check(target && PqTable().nits[target->peak_pq] <= 600 && PqTable().nits[target->peak_pq + 1] > 600);
  for (int fault = 0; fault < 6; ++fault) {
    auto broken = d;
    if (fault == 0) broken.BitsPerColor = 8;
    if (fault == 1) broken.AttachedToDesktop = FALSE;
    if (fault == 2) broken.MaxLuminance = 0;
    if (fault == 3) broken.ColorSpace = DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709;
    if (fault == 4) broken.GreenPrimary[1] = NAN;
    if (fault == 5) broken.RedPrimary[0] = 1;
    Check(!PqTarget(broken));
  }
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> ctx;
  Check(SUCCEEDED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, 0, nullptr, 0, D3D11_SDK_VERSION,
                                    &device, nullptr, &ctx)));
  constexpr UINT w = 3840, h = 2160;
  PqRenderer renderer;
  Check(renderer.Init(device.Get(), w, h));
  D3D11_TEXTURE2D_DESC desc{};
  desc.Width = w;
  desc.Height = h;
  desc.MipLevels = desc.SampleDesc.Count = desc.ArraySize = 1;
  desc.Format = DXGI_FORMAT_R10G10B10A2_UNORM;
  desc.BindFlags = D3D11_BIND_RENDER_TARGET;
  ComPtr<ID3D11Texture2D> surface, readback;
  Check(SUCCEEDED(device->CreateTexture2D(&desc, nullptr, &surface)));
  desc.Usage = D3D11_USAGE_STAGING;
  desc.BindFlags = 0;
  desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
  Check(SUCCEEDED(device->CreateTexture2D(&desc, nullptr, &readback)));
  pleazyng_standard_dv_frame f{};
  f.width = w;
  f.height = h;
  f.source_max_pq = 3600;
  f.level1[1] = 3300;
  const int16_t opponent[] = {9574, 0, 13802, 9574, -1540, -5348, 9574, 17610, 0};
  const int16_t lms[] = {7222, 8771, 390, 2654, 12430, 1300, 0, 422, 15962};
  std::copy_n(opponent, 9, f.opponent_to_rgb_q13);
  std::copy_n(lms, 9, f.rgb_to_lms_q14);
  std::vector<uint16_t> rgba(w * h * 4, UINT16_MAX);
  for (UINT i = 0; i < w * h; ++i) {
    rgba[i * 4] = (i * 23) & 4095;
    rgba[i * 4 + 1] = 1536 + ((i * 73 + i / w) & 1023);
    rgba[i * 4 + 2] = 1536 + ((i * 7 + i / w) & 1023);
  }
  int worst = 0;
  // Compare the Windows runtime-selected RGB8 tunnel against a planar
  // reference, including the metadata prefix and the final vector.
  {
    mpv::StandardDvPacketBatch batch;
    batch.count = 5;
    for (auto& packet : batch.packets) packet.fill(0xa5);
    std::vector<uint16_t> channels[3];
    std::array<mpv::StandardDvPlane, 3> interleaved, planar;
    for (int c = 0; c < 3; ++c) {
      channels[c].resize(w * h);
      for (UINT i = 0; i < w * h; ++i) channels[c][i] = rgba[4 * i + c];
      planar[c] = {channels[c].data(), w, channels[c].size()};
      interleaved[c] = {rgba.data() + c, 4 * w, rgba.size() - c, 4};
    }
    std::vector<uint32_t> expected(w * h), actual(w * h);
    Check(mpv::PackStandardDvCarrier(planar, w, h, batch, expected.data(), w, expected.size()));
    Check(mpv::PackStandardDvCarrier(interleaved, w, h, batch, actual.data(), w, actual.size()));
    Check(expected == actual);
    rgba[rgba.size() - 2] |= 4096;
    Check(!mpv::PackStandardDvCarrier(interleaved, w, h, batch, actual.data(), w, actual.size()));
    rgba[rgba.size() - 2] &= 4095;
    std::puts("4K Windows RGB8 carrier matched planar reference and rejected invalid last channel");
  }
  for (int pass = 0; pass < 3; ++pass) {
    mpv::low_latency::Trim trim;
    if (pass == 1) {
      trim.slope = -.2f;
      trim.saturation = .15f;
      trim.hue[1] = .12f;
      trim.sat[4] = -.2f;
    }
    Check(renderer.Draw(device.Get(), ctx.Get(), surface.Get(), *target, f, trim, rgba));
    ctx->CopyResource(readback.Get(), surface.Get());
    D3D11_MAPPED_SUBRESOURCE map{};
    Check(SUCCEEDED(ctx->Map(readback.Get(), 0, D3D11_MAP_READ, 0, &map)));
    mpv::low_latency::Mapper cpu(PqTable(), *target, f, trim);
    for (UINT y = 0; y < h; ++y) {
      auto* row = reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(map.pData) + y * map.RowPitch);
      for (UINT x = 0; x < w; ++x) {
        float rgb[3];
        cpu.Rgb(&rgba[(y * w + x) * 4], rgb);
        Check(row[x] >> 30 == 3);
        for (int c = 0; c < 3; ++c) {
          int code = (row[x] >> (c * 10)) & 1023;
          worst = std::max(worst, std::abs(code - int(1023 * rgb[c] + .5f)));
        }
      }
    }
    ctx->Unmap(readback.Get(), 0);
  }
  std::printf("DXGI PQ10 WARP vs CPU, 3 x 3840x2160, largest channel difference %d\n", worst);
  Check(worst <= 1);
  rgba[rgba.size() - 2] = 4096;
  Check(!renderer.Draw(device.Get(), ctx.Get(), surface.Get(), *target, f, {}, rgba));
}
#endif

struct Fake {
  Color live;
  bool fail_read = false, refuse_set = false, wrong_format = false, refuse_restore = false;
  int sets = 0;
  bool partial = false;
  bool Control(Color& request) {
    if (request.command == 0) {
      if (fail_read) return false;
      request = live;
      request.command = 0;
      return true;
    }
    ++sets;
    if (request.mode != kDolby && refuse_restore) return false;
    live = request;
    if (request.mode != kDolby) {
      if (partial) live.mastering[8]++;
      return true;
    }
    if (wrong_format) live.format = 1;
    return !refuse_set;
  }
};
int main() {
#ifdef _WIN32
  TestPq();
#endif
  Caps caps;
  Check(!Standard(caps, false));
  caps.flags = 32;
  for (unsigned link = 0; link < 4; ++link) {
    caps.vendor = 2 | (link << 19);
    Check(Standard(caps, false) == (link >= 2));
    Check(!Standard(caps, true));
    caps.vendor |= 1 << 11;
    Check(Standard(caps, true) == (link >= 2));
    caps.vendor = 1 | (link << 19);
    Check(Standard(caps, false) == (link == 1));
  }
  for (unsigned previous : {0u, 2u}) {
    Fake driver;
    driver.live.mode = previous;
    driver.live.mastering[8] = 1800;
    driver.live.bpc = 3;
    const Color before = driver.live;
    {
      Mode<Fake> mode(driver);
      Check(mode.Enter() && mode.Confirm() && !mode.Enter());
      Check(Tunnel(driver.live));
      driver.live.range = 1;
      Check(!mode.Confirm());
    }
    driver.live.command = 0;
    Check(driver.sets == 2 && std::memcmp(&driver.live, &before, sizeof(before)) == 0);
  }
  for (int failure = 0; failure < 4; ++failure) {
    Fake driver;
    driver.fail_read = failure == 0;
    driver.live.mode = failure == 1 ? 7 : 0;
    driver.refuse_set = failure == 2;
    driver.wrong_format = failure == 3;
    Mode<Fake> mode(driver);
    Check(!mode.Enter());
    Check(driver.sets == (failure < 2 ? 0 : 2));
    Check(driver.live.mode == (failure == 1 ? 7u : 0u));
  }
  Fake driver;
  {
    Mode<Fake> mode(driver);
    Check(mode.Enter());
    driver.refuse_restore = true;
    Check(!mode.Restore());
    driver.refuse_restore = false;
  }
  Check(driver.live.mode == 0);
  {
    Mode<Fake> mode(driver);
    Check(mode.Enter());
    driver.live.mode = 2;
  }
  Check(driver.live.mode == 2);
  {
    Fake hdr;
    hdr.live.mode = 2;
    Mode<Fake> mode(hdr);
    Check(mode.Enter());
    hdr.live.mode = 2;
    hdr.live.mastering[8] = 700;
    Check(mode.Restore() && hdr.sets == 1 && hdr.live.mastering[8] == 700);
  }
  {
    Fake hdr;
    hdr.live.mode = 2;
    Mode<Fake> mode(hdr);
    Check(mode.Enter());
    hdr.partial = true;
    Check(!mode.Restore());
    hdr.partial = false;
    Check(mode.Restore() && hdr.live.mastering[8] == 0 && hdr.sets == 3);
  }
  {
    Fake hdr;
    Mode<Fake> mode(hdr);
    Check(mode.Enter());
    hdr.fail_read = true;
    Check(!mode.Restore() && hdr.sets == 1);
    hdr.live.mode = 2;
    hdr.fail_read = false;
    Check(mode.Restore() && hdr.sets == 1 && hdr.live.mode == 2);
  }
  using Result = PictureQueue::Result;
  PictureQueue queue;
  pleazyng_standard_dv_frame_v2 meta{}, taken{};
  std::vector<uint16_t> samples;
  uint16_t input[8]{};
  meta.frame.size = sizeof(meta);
  meta.frame.version = PLEAZYNG_STANDARD_DV_FRAME_VERSION_2;
  meta.frame.width = 2;
  meta.frame.height = 1;
  meta.frame.sequence = 1;
  meta.block_count = 1;
  meta.blocks[0] = {254, 33, {0, 2}};
  Check(queue.Offer(meta, input, 8) == Result::kInvalid && !queue.pending());
  meta.blocks[0].length = 2;
  Check(queue.Offer(meta, input, 7) == Result::kInvalid && !queue.pending());
  Check(queue.Offer(meta, input, 8) == Result::kAccepted);
  for (int i = 0; i < 8; ++i) Check(queue.Offer(meta, input, 8) == Result::kRepeat);
  meta.blocks[0].data[2] = 12;
  meta.frame.trims[0][0] = 88;
  meta.frame.active_area[0] = 1;
  Check(queue.Offer(meta, input, 8) == Result::kRepeat);
  meta.blocks[0].data[1]++;
  Check(queue.Offer(meta, input, 8) == Result::kInvalid);
  meta.blocks[0].data[1]--;
  ++meta.frame.pts_ns;
  Check(queue.Offer(meta, input, 8) == Result::kInvalid);
  ++meta.frame.sequence;
  input[0] = 900;
  Check(queue.Offer(meta, input, 8) == Result::kAccepted);
  input[0] = 400;
  Check(queue.Take(taken, samples) && taken.frame.sequence == 2 && samples.at(0) == 900);
  Check(queue.replaced() == 1 && !queue.Take(taken, samples));
  for (int i = 0; i < 3; ++i) {
    ++meta.frame.sequence;
    Check(queue.Offer(meta, input, 8) == Result::kAccepted);
  }
  ++meta.frame.sequence;
  Check(queue.Offer(meta, input, 8) == Result::kOverloaded && queue.replaced() == 3);
  queue.NewSource();
  Check(!queue.Take(taken, samples) && queue.replaced() == 0);
  std::puts("Windows DV queue, capability, ownership, refusal and HDR restore checks passed");
}
