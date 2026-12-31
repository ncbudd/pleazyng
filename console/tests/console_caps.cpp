// SPDX-License-Identifier: GPL-3.0-or-later
#include "../common/console_caps.hpp"
#include <cassert>
#include <cstdio>

int main(){
    using namespace plz::console;
    // Switch 2 hardware decoder surface, from the measured viddec service.
    assert(Switch2Viddec::hasHardware(Codec::H264));
    assert(Switch2Viddec::hasHardware(Codec::Vp9));
    assert(Switch2Viddec::hasHardware(Codec::Av1));
    assert(Switch2Viddec::hasHardware(Codec::Vp8));
    assert(!Switch2Viddec::hasHardware(Codec::Hevc)); // GSV1 rejects HEVC before decode; not exposed by viddec
    assert(Switch2Viddec::hasHdrOutput(Codec::Vp9) && Switch2Viddec::hasHdrOutput(Codec::Av1));
    assert(!Switch2Viddec::hasHdrOutput(Codec::H264));
    assert(Switch2Viddec::requiresBlockLinear(Codec::Av1));
    assert(Switch2Viddec::kPixelRate==248832000ULL); // 3840x2160@30
    assert(Switch2Viddec::fitsRate({3840,2160,30}));
    assert(!Switch2Viddec::fitsRate({3840,2160,60}));
    assert(!Switch2Viddec::fitsRate({1920,1080,61}));
    // 4K work memory measured by the service documentation.
    assert(Switch2Viddec::workMemoryMiB(false,{3840,2160,30})==272);
    assert(Switch2Viddec::workMemoryMiB(true,{3840,2160,30})==308);
    auto s2=expectedSwitch2();
    assert(s2.pixelRateFits4k30 && !s2.pixelRateFits4k60);
    assert(!s2.hasHw(Codec::Hevc) && s2.hasHw(Codec::Av1));
    assert(s2.hasHdr(Codec::Av1) && !s2.hasHdr(Codec::H264));
    assert(s2.memoryMb==272);

    // Xbox Developer Mode: hevcPlayback grant and documented codec table.
    assert(XboxMedia::kMemoryWithHevcPlaybackMb==3250);
    assert(XboxMedia::fits(Codec::Hevc,{3840,2160,60}));
    assert(XboxMedia::fits(Codec::Vp9,{3840,2160,60}));
    assert(XboxMedia::fits(Codec::H264,{1920,1080,60}));
    assert(!XboxMedia::fits(Codec::H264,{3840,2160,30})); // H264 max 1080p
    assert(!XboxMedia::fits(Codec::Av1,{1920,1080,30}));  // no AV1 evidence
    auto xb=expectedXbox();
    assert(xb.hasHw(Codec::Hevc) && xb.hasHw(Codec::Vp9));
    assert(!xb.hasHw(Codec::Av1));
    assert(xb.hasHdr(Codec::Hevc) && xb.hasHdr(Codec::Vp9));
    // ProtectionCapabilities feature string shape.
    auto f=XboxMedia::playreadyFeature(Codec::Hevc,{3840,2160,60},true,true,10);
    assert(f.find("video/mp4;codecs=\"hvc1")!=std::string::npos);
    assert(f.find("decode-res-x=3840,decode-res-y=2160")!=std::string::npos);
    assert(f.find("decode-fps=60,decode-bpc=10")!=std::string::npos);
    assert(f.find("display-bpc=10, hdr=1")==std::string::npos); // no space
    assert(f.find(",hdr=1")!=std::string::npos);
    auto sd=XboxMedia::playreadyFeature(Codec::Hevc,{3840,2160,30},false,false,0);
    assert(sd.find("display-res-x")==std::string::npos);
    assert(sd.find(",hdr=1")==std::string::npos);
    puts("console capability core passed measured Switch 2 and Xbox facts");
    return 0;
}
