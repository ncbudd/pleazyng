// SPDX-License-Identifier: GPL-3.0-or-later
#include <cstdio>

#include "../native/dv_hdmi.hpp"

template <typename T>
void packet(const T& data) {
  for (auto byte : data) std::printf("%02x", byte);
  for (auto word : plzdv::encodeIsland(data)) std::printf(" %u", unsigned(word));
}
int main() {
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
