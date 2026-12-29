// SPDX-License-Identifier: GPL-3.0-or-later
#include "windows_dv_mode.h"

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
    if (request.mode != kDolby) return true;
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
  std::puts("Windows DV capability, ownership, refusal and HDR restore checks passed");
}
