// SPDX-License-Identifier: GPL-3.0-or-later
// Host tests for the two console probes. Compiles the shared probe logic
// that the console builds wrap, so CI verifies the probe decisions without
// the SDKs.
#include "../common/console_caps.hpp"
#include "../xbox/xbox_probe.h"
#include "../switch2/switch2_probe.h"
#include <cassert>

int main(){
    using namespace plz::console;
    // Xbox probe: the plan matches the measured table and the capability
    // strings carry the right features.
    const auto& plan=xboxprobe::probePlan();
    assert(plan.size()==5);
    for(const auto& q:plan)assert(xboxprobe::expected(q));
    assert(xboxprobe::memoryBudget(true)==XboxMedia::kMemoryWithHevcPlaybackMb);
    assert(xboxprobe::memoryBudget(false)==XboxMedia::kMemoryWithoutMb);
    auto hdr=XboxMedia::playreadyFeature(Codec::Hevc,{3840,2160,60},true,true,10);
    assert(hdr.find("decode-res-x=3840")!=std::string::npos);
    assert(hdr.find("display-res-x=3840")!=std::string::npos);
    assert(hdr.find("display-bpc=10")!=std::string::npos);
    assert(hdr.find(",hdr=1")!=std::string::npos);
    auto sdr=XboxMedia::playreadyFeature(Codec::Hevc,{3840,2160,60},false,false,0);
    assert(sdr.find("display-")==std::string::npos && sdr.find("hdr=1")==std::string::npos);

    // Switch 2 probe: the expected matrix is stable and the 4K60 cap is real.
    auto s2=switch2probe::probeSwitch2(false);
    assert(s2.hasHw(Codec::H264) && s2.hasHw(Codec::Vp9) && s2.hasHw(Codec::Av1));
    assert(s2.hasHw(Codec::Vp8) && !s2.hasHw(Codec::Hevc));
    assert(s2.hasHdr(Codec::Vp9) && s2.hasHdr(Codec::Av1));
    assert(!s2.hasHdr(Codec::H264) && !s2.hasHdr(Codec::Hevc));
    assert(s2.pixelRateFits4k30 && !s2.pixelRateFits4k60);
    assert(s2.memoryMb==Switch2Viddec::kWorkMemory4kPitchLinear);
    // Cross-platform consistency with the measured tables.
    auto xb=expectedXbox();
    assert(!s2.hasHw(Codec::Hevc) && xb.hasHw(Codec::Hevc));
    assert(!xb.hasHw(Codec::Av1) && s2.hasHw(Codec::Av1));
    assert(xb.hasHdr(Codec::Hevc) && xb.hasHdr(Codec::Vp9));
    puts("console probes passed measured platform expectations");
    return 0;
}
