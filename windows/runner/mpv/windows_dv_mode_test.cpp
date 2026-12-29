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
  Check(queue.Offer(meta, input, 7) == Result::kInvalid && !queue.pending());
  Check(queue.Offer(meta, input, 8) == Result::kAccepted);
  for (int i = 0; i < 8; ++i) Check(queue.Offer(meta, input, 8) == Result::kRepeat);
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
