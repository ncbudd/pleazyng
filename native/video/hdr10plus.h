// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace pleazyng::hdr {
// Scene-independent one-window ST 2094-40 analysis for *final* limited-range
// BT.2020 non-constant luminance PQ images. Never feed IPT or HLG codes here.
// No authored trims or display-specific tone curve are inferred.
struct Statistics {
    uint32_t maxScl[3]{}, average{}, percentile[9]{}, fraction{};
    static constexpr unsigned percentages[9] = {1,5,10,25,50,75,90,95,99};
};
inline double pqToNits(double code) {
    const double p = std::pow(std::clamp(code, 0., 1.), 32. / 2523.);
    return 10000. * std::pow(std::max(p - 3424./4096., 0.) / (2413./128. - 2392./128.*p), 16384./2610.);
}
inline double nitsToPq(double nits) {
    const double v = std::pow(std::clamp(nits / 10000., 0., 1.), 2610./16384.);
    return std::pow((3424./4096. + 2413./128.*v)/(1. + 2392./128.*v), 2523./32.);
}
// Android P010 has the ten most significant bits of each word and
// interleaved U/V. The planar FFmpeg format uses the low ten bits.
template<bool p010=false>
inline bool measure(const uint8_t *const planes[], const int pitch[], int w, int h, Statistics &out) {
    if (!planes || !pitch || w < 2 || h < 2 || w > 8192 || h > 4320 || (w | h) & 1) return false;
    for (int i=0; i<3; ++i)
        if (!planes[i] || pitch[i] < (i && !p010 ? w : 2*w) || pitch[i] > 65536) return false;
    static const auto linear = [] {
        std::array<unsigned,4096> v{};
        for (unsigned i=0; i<v.size(); ++i) v[i]=unsigned(std::lround(pqToNits(i/4095.) * 10.));
        return v;
    }();
    auto sample = [](const uint8_t *p) { return (int(p[0]) + (int(p[1]) << 8)) >> (p010 ? 6 : 0); };
    // Fixed-point conversion to 12-bit PQ with a 4:2:0 chroma pair per block.
    auto code = [](int value) { return std::clamp((value + 2048) >> 12, 0, 4095); };
    // A 2x2 block shares chroma. The brightest channel is the same at
    // all four sites, and each channel peaks at the highest luma site.
    // Rounding, saturation and PQ decoding are all monotonic.
    int peak[3]{};
    unsigned histogram[4096]{};
    for (int y=0; y<h; y+=2) {
        auto u=planes[1]+(y/2)*pitch[1], v=planes[2]+(y/2)*pitch[2];
        auto top=planes[0]+y*pitch[0], bottom=top+pitch[0];
        for (int x=0; x<w; x+=2) {
            const int chroma=p010?2*x:x;
            int cb=sample(u+chroma), cr=sample(v+chroma);
            int a=sample(top+2*x), b=sample(top+2*x+2);
            int c=sample(bottom+2*x), d=sample(bottom+2*x+2);
            if ((cb|cr|a|b|c|d)>1023) return false;
            cb-=512;
            cr-=512;
            int red=27595*cr, green=-3069*cb-10692*cr, blue=35220*cb;
            int luma=(std::max({a,b,c,d})-64)*19147;
            peak[0]=std::max(peak[0],luma+red);
            peak[1]=std::max(peak[1],luma+green);
            peak[2]=std::max(peak[2],luma+blue);
            int offset=std::max({red,green,blue})-64*19147;
            ++histogram[code(a*19147+offset)];
            ++histogram[code(b*19147+offset)];
            ++histogram[code(c*19147+offset)];
            ++histogram[code(d*19147+offset)];
        }
    }
    const unsigned pixels=unsigned(w*h);
    for (unsigned i=0;i<3;++i) out.maxScl[i]=linear[code(peak[i])];
    uint64_t sum=0;
    unsigned total=0, bright=0, index=0;
    const auto high=std::max({out.maxScl[0],out.maxScl[1],out.maxScl[2]});
    for (unsigned i=0;i<4096;++i) {
        total+=histogram[i];
        sum+=uint64_t(histogram[i])*linear[i];
        if (high && linear[i]*10 >= high*9) bright+=histogram[i];
        while (index<9 && uint64_t(total)*100>=uint64_t(pixels)*Statistics::percentages[index]) {
            out.percentile[index++]=linear[i];
        }
    }
    out.average=unsigned((sum+pixels/2)/pixels);
    out.fraction=unsigned((uint64_t(bright)*1000+pixels/2)/pixels);
    return index==9;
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
