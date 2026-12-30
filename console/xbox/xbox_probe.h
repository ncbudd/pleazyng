// SPDX-License-Identifier: GPL-3.0-or-later
// Xbox probe plan and host-verifiable expectations. The UWP app shell in
// xbox_probe.cpp calls these; the tests share them without the console.
#pragma once
#include "console_caps.hpp"
#include <cstdint>
#include <string>
#include <vector>

namespace plz::console::xboxprobe {

struct XboxQuery {
    Codec codec;
    Dimensions dims;
    bool hdr, display;
    uint32_t displayBpc;
};

inline const std::vector<XboxQuery>& probePlan(){
    static const std::vector<XboxQuery> plan={
        {Codec::Hevc,{3840,2160,30},false,false,0},
        {Codec::Hevc,{3840,2160,60},false,false,0},
        {Codec::Hevc,{3840,2160,60},true,true,10},
        {Codec::Vp9,{3840,2160,60},true,true,10},
        {Codec::H264,{1920,1080,60},false,false,0},
    };
    return plan;
}

inline uint32_t memoryBudget(bool hevcPlaybackDeclared){
    return hevcPlaybackDeclared?XboxMedia::kMemoryWithHevcPlaybackMb
                               :XboxMedia::kMemoryWithoutMb;
}

// Host-verifiable expected result for each query: true exactly when the
// measured table says the platform fits.
inline bool expected(const XboxQuery& q){
    return XboxMedia::fits(q.codec,q.dims);
}

} // namespace plz::console::xboxprobe
