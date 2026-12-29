// SPDX-License-Identifier: GPL-3.0-or-later
#include <cstdio>
#include <cstring>
#include "ps5_dv_check.h"
int main(int argc, char** argv) {
  if (argc == 2 && !std::strcmp(argv[1], "--check-dolby-vision")) return mpv::ps5_check::Run(false);
  if (argc == 2 && !std::strcmp(argv[1], "--test-dolby-vision")) {
    std::puts("Testing TV-led Dolby Vision on the offered PS5 display for 12 seconds. Press Ctrl+C to stop.");
    return mpv::ps5_check::Run(true);
  }
  std::fputs("Run with --check-dolby-vision for discovery or --test-dolby-vision to display bars.\n",stderr);
  return 2;
}
