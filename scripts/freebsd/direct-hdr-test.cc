// Exercise the exact policy used by the plugin, including non-global
// connector names on multi-GPU machines. No live connector is required.
#include "../../linux/runner/mpv/direct_hdr_target.h"

#include <cassert>

int main() {
  using namespace mpv;
  const auto automatic = OutputHdrPolicy::kAuto;
  DrmLeaseOffer first{{3, 100, 17, 1}, "HDMI-A-1", {}};
  auto& driver = first.driver;
  driver.queried = driver.connected_hdmi = true;
  driver.standard_dv_property = 80;
  assert(!DirectHdrTarget({first}, automatic, nullptr, false));
  driver.atomic_client = true;
  assert(DirectHdrTarget({first}, automatic, nullptr, false)->connector == 17);
  assert(!DirectHdrTarget({first}, OutputHdrPolicy::kSdr, "HDMI-A-1", false));
  assert(!DirectHdrTarget({first}, automatic, "HDMI-A-2", false));
  auto second = first;
  second.target = {4, 200, 17, 2};
  assert(!DirectHdrTarget({first, second}, automatic, "HDMI-A-1", false));
  second.name = "HDMI-A-2";
  assert(!DirectHdrTarget({first, second}, automatic, nullptr, false));
  assert(DirectHdrTarget({first, second}, automatic, "HDMI-A-2", false)->device == 200);
  driver.standard_dv_property = 0;
  driver.hdr10_property = 22;
  assert(!DirectHdrTarget({first}, automatic, nullptr, false));
  driver.hdmi_edid_blob = 9;
  assert(DirectHdrTarget({first}, automatic, nullptr, false));
  assert(!DirectHdrTarget({first}, automatic, nullptr, true));
  assert(DirectHdrTarget({first}, automatic, "HDMI-A-1", true));
  driver.hdr10plus_property = 23;
  assert(DirectHdrTarget({first}, automatic, nullptr, true));
  driver.connected_hdmi = false;
  assert(!DirectHdrTarget({first}, OutputHdrPolicy::kHdr, nullptr, false));
}
