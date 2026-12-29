// SPDX-License-Identifier: GPL-3.0-or-later
#include <cassert>
#include <cstdio>
#include <cstring>

#include "../../linux/runner/mpv/hdr10plus_rgb.h"

#include "../native/dv_onboard.hpp"

template <typename T>
void packet(const T& data) {
  for (auto byte : data) std::printf("%02x", byte);
  for (auto word : plzdv::encodeIsland(data)) std::printf(" %u", unsigned(word));
}
int main(int argc, char** argv) {
  if (argc == 2 && !std::strcmp(argv[1], "--onboard")) {
    for (auto chip : {plzdv::Converter::Flava3, plzdv::Converter::Verde}) {
      for (unsigned vic = 1; vic < 128; ++vic) {
        if (!plzdv::nominalHz(vic)) continue;
        for (bool enable : {true, false}) {
          auto cmd = plzdv::HdmiCommand::make(chip, vic, enable);
          assert(cmd);
          for (size_t i=0; i<cmd->size(); ++i) std::printf("%02x", cmd->bytes()[i]);
          std::puts("");
        }
      }
    }
    return 0;
  }
  if (argc == 2 && !std::strcmp(argv[1], "--hdr10plus")) {
    const auto* linear = mpv::hdr10plus::Light().data();
    for (int version : {0, 1}) {
      for (unsigned frame = 0; frame < 24; ++frame) {
        mpv::hdr10plus::Statistics stats;
        stats.y.count = 1;
        for (unsigned x = 0; x < 256; ++x) {
          unsigned level = 256 + frame * 22 + (x * 3 / 4);
          stats.Record(level * 0x100401u, linear);
        }
        mpv::Hdr10PlusFrame f;
        assert(stats.Payload(version, 256, f) && f.Valid(version));
        assert(std::fwrite(f.payload.data(), 1, 27, stdout) == 27);
      }
    }
    return 0;
  }
  for (unsigned vic = 1; vic < 128; ++vic) {
    if (!plzdv::nominalHz(vic)) continue;
    plzdv::HdmiFrames frames(vic);
    std::printf("%u ", vic);
    packet(frames.avi);
    std::printf(" ");
    packet(frames.vendor);
    std::puts("");
  }
}
