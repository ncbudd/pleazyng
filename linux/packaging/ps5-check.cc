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
  if (argc == 2 && !std::strcmp(argv[1], "--check-hdr-fallback")) return mpv::ps5_check::Run(false, true);
  if (argc == 2 && !std::strcmp(argv[1], "--test-hdr-fallback")) return mpv::ps5_check::Run(true, true);
  std::fputs(
      "Use --check-dolby-vision or --check-hdr-fallback for discovery. "
      "Use --test-dolby-vision or --test-hdr-fallback to display bars.\n",
      stderr);
  return 2;
}
