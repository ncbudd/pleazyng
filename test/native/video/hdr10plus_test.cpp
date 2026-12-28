// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../../native/video/hdr10plus.h"
#include <cassert>
#include <cstdio>
using namespace pleazyng::hdr;

int main() {
    for (int i=1;i<=1023;++i) {
        double code=i/1023.;
        assert(std::abs(nitsToPq(pqToNits(code))-code)<1e-8);
    }
    uint16_t y[8]={64,64,0,0,940,940,0,0}, cb=512, cr=512;
    const uint8_t* planes[]={reinterpret_cast<uint8_t*>(y),reinterpret_cast<uint8_t*>(&cb),
                             reinterpret_cast<uint8_t*>(&cr)};
    int pitch[]={8,2,2};
    Statistics result;
    assert(measure(planes,pitch,2,2,result));
    assert(result.average==50000 && result.fraction==500);
    assert(result.percentile[4]==0 && result.percentile[5]==100000);
    for(auto peak:result.maxScl) assert(peak==100000);
    auto nal=prefixSei(result);
    assert(nal[0]==78 && nal[1]==1 && nal[2]==4 && nal.back()==128);
    for(size_t i=2;i<nal.size();++i) assert(nal[i-2] || nal[i-1] || nal[i]>2);
    assert(prefixSei(result,0).empty());
    assert(!measure(planes,pitch,3,2,result));
    y[0]=1024;
    assert(!measure(planes,pitch,2,2,result));
    puts("PQ transfer, measured MaxSCL, distribution, escaping and invalid samples passed");
}
