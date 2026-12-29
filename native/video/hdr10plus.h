// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>
#include "hdr10plus_meter.h"

namespace pleazyng::hdr {
// Scene-independent one-window ST 2094-40 analysis for *final* limited-range
// BT.2020 non-constant luminance PQ images. Never feed IPT or HLG codes here.
// No authored trims or display-specific tone curve are inferred.
struct Statistics : pz_hdr_statistics {
    Statistics() : pz_hdr_statistics{} {}
    static constexpr auto &percentages=pz_hdr_percentages;
};
inline double pqToNits(double code) { return pz_hdr_nits(code); }
inline double nitsToPq(double nits) {
    const double v = std::pow(std::clamp(nits / 10000., 0., 1.), 2610./16384.);
    return std::pow((3424./4096. + 2413./128.*v)/(1. + 2392./128.*v), 2523./32.);
}
// Android P010 has the ten most significant bits of each word and
// interleaved U/V. The planar FFmpeg format uses the low ten bits.
struct alignas(64) Histogram {
    int peak[3]{};
    unsigned bins[4096]{};
    pz_hdr_luminance light{};

    void merge(const Histogram& other) {
        pz_hdr_merge_y(&light,&other.light);
        for (int i=0; i<3; ++i) peak[i]=std::max(peak[i],other.peak[i]);
        for (int i=0; i<4096; ++i) bins[i]+=other.bins[i];
    }
};

template<bool p010>
inline bool validImage(const uint8_t *const planes[], const int pitch[], int w, int h) {
    return pz_hdr_valid(p010,planes,pitch,w,h);
}
inline const unsigned *linearLight() {
    static const auto linear = [] {
        std::array<unsigned,4096> v{};
        pz_hdr_lut(v.data());
        return v;
    }();
    return linear.data();
}

template<bool p010>
inline bool measureRows(const uint8_t *const planes[], const int pitch[], int w,
                        int start, int end, Histogram& result, int fullHeight=0) {
    if (!fullHeight) fullHeight=end;
    if (w<2 || w>8192 || fullHeight<end || fullHeight>4320 || start<0 || end<=start || (start|end)&1) return false;
    result.light.count=w*fullHeight/10000+1;
    return pz_hdr_rows(p010,planes,pitch,w,start,end,result.peak,result.bins,&result.light,linearLight());
}

inline bool summarize(const Histogram& result, int w, int h, Statistics& out) {
    return pz_hdr_summary(result.peak,result.bins,linearLight(),w,h,&result.light,&out);
}

template<bool p010=false>
inline bool measure(const uint8_t *const planes[], const int pitch[], int w, int h, Statistics &out) {
    Histogram hist{};
    return validImage<p010>(planes,pitch,w,h) &&
           measureRows<p010>(planes,pitch,w,0,h,hist) && summarize(hist,w,h,out);
}

// Prefix SEI, layer 0. Caller supplies the sample's Annex B or length prefix.
inline std::vector<uint8_t> prefixSei(const Statistics &s, uint8_t temporalIdPlusOne=1) {
    if (!temporalIdPlusOne || temporalIdPlusOne>7) return {};
    std::vector<uint8_t> payload{0xb5,0,0x3c,0,1,4,1};
    unsigned bit=0;
    auto put=[&](uint32_t v,int width) {
        while (width--) {
            if (!bit) payload.push_back(0);
            payload.back() |= uint8_t(((v>>width)&1u) << (7-bit));
            bit=(bit+1)&7;
        }
    };
    put(1,2); put(0,27); put(0,1); // profile A, no display peak grid
    for (auto value:s.maxScl) put(value,17);
    put(s.average,17); put(9,4);
    for (int i=0;i<9;++i) { put(Statistics::percentages[i],7); put(s.percentile[i],17); }
    put(s.fraction,10); put(0,1); put(0,1); put(0,1); // no mastering grid, curve or saturation adjustment
    std::vector<uint8_t> nal{78,temporalIdPlusOne,4,uint8_t(payload.size())};
    unsigned zeros=0;
    for (auto byte:payload) {
        if (zeros==2 && byte<=3) { nal.push_back(3); zeros=0; }
        nal.push_back(byte);
        zeros=byte ? 0 : zeros+1;
    }
    nal.push_back(0x80);
    return nal;
}
}
