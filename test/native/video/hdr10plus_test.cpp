// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../../native/video/hdr10plus_parallel.h"
#include <cassert>
#include <cstdio>
#include <random>
using namespace pleazyng::hdr;

// Reference the three channels independently so the block maximum and
// histogram shortcuts cannot silently change the encoded picture statistics.
static void checkBlocks() {
    std::mt19937 rng(73);
    uint16_t y[16], u[4], v[4];
    const uint8_t* planes[]={reinterpret_cast<uint8_t*>(y),reinterpret_cast<uint8_t*>(u),
                             reinterpret_cast<uint8_t*>(v)};
    const int pitch[]={8,4,4};
    for(int test=0;test<128;++test) {
        for(auto& level:y) level=rng()%1024;
        for(auto& sample:u) sample=rng()%1024;
        for(auto& sample:v) sample=rng()%1024;
        Statistics result;
        assert(measure(planes,pitch,4,4,result));
        unsigned peaks[3]{}, distribution[16]{}, sum=0, y99=0, under=0;
        for(int i=0;i<16;++i) {
            int block=i/8*2+i%4/2, cb=u[block]-512, cr=v[block]-512;
            int delta[]={27595*cr,-3069*cb-10692*cr,35220*cb};
            unsigned luminance=0;
            for(int channel=0;channel<3;++channel) {
                int code=std::clamp(((y[i]-64)*19147+delta[channel]+2048)>>12,0,4095);
                unsigned light=unsigned(std::lround(pqToNits(code/4095.)*10.));
                luminance+=light*std::array<unsigned,3>{2627,6780,593}[channel];
                peaks[channel]=std::max(peaks[channel],light);
                distribution[i]=std::max(distribution[i],light);
            }
            y99=std::max(y99,(luminance+5000)/10000);
            under+=luminance<=10000000;
            sum+=distribution[i];
        }
        std::sort(distribution,distribution+16);
        assert(std::equal(peaks,peaks+3,result.maxScl));
        assert(result.average==(sum+8)/16);
        assert(result.percentile[1]==y99 && result.percentile[2]==(100*under+8)/16);
        for(int i=0;i<9;++i)
            if (i!=1 && i!=2) assert(result.percentile[i]==distribution[(16*Statistics::percentages[i]-1)/100]);
    }
    v[3]=1024;
    Statistics invalid;
    assert(!measure(planes,pitch,4,4,invalid));
}

// Force the scalar tail for each chroma pair, then compare all bins with
// the grouped paths, including a one-pixel change anywhere in a flat band.
static void checkGroups() {
    constexpr int w=78;
    std::mt19937 rng(145);
    for (int n=-1;n<360;n++) {
        uint16_t y[2*w], u[w/2], v[w/2], packed[w];
        for(int i=0;i<2*w;++i) y[i]=n>=3*w?rng()%1024:512+(n==i);
        for(int i=0;i<w/2;++i) {
            u[i]=n>=3*w?rng()%1024:511+(n==2*w+i);
            v[i]=n>=3*w?rng()%1024:513+(n==2*w+w/2+i);
            packed[2*i]=uint16_t(u[i]<<6);
            packed[2*i+1]=uint16_t(v[i]<<6);
        }
        const uint8_t* planes[]={reinterpret_cast<uint8_t*>(y),reinterpret_cast<uint8_t*>(u),
                                 reinterpret_cast<uint8_t*>(v)};
        int strides[]={2*w,w,w};
        Histogram reference{};
        for (int x=0;x<w;x+=2) {
            const uint8_t* block[]={planes[0]+2*x,planes[1]+x,planes[2]+x};
            assert(measureRows<false>(block,strides,2,0,2,reference));
        }
        for (bool p010:{false,true}) {
            if (p010) {
                for(auto& a:y) a=uint16_t(a<<6);
                planes[1]=reinterpret_cast<uint8_t*>(packed);
                planes[2]=planes[1]+2;
                strides[1]=strides[2]=2*w;
            }
            Histogram actual{};
            actual.light.count=1;
            assert(pz_hdr_rows(p010,planes,strides,w,0,2,actual.peak,actual.bins,&actual.light,linearLight()));
            assert(actual.light.top[0]==reference.light.top[0] && actual.light.above100==reference.light.above100);
            assert(std::equal(reference.peak,reference.peak+3,actual.peak));
            assert(std::equal(reference.bins,reference.bins+4096,actual.bins));
        }
    }
}

// Decoders may give us separate views, each ending at its last
// accessible word. Poison the unused component between each pair.
static void checkSplitP010() {
    constexpr int w=32;
    std::mt19937 rng(211);
    uint16_t y[2*w], u[w/2], v[w/2];
    std::vector<uint16_t> cb(w-1,0xffff), cr(w-1,0);
    const uint8_t* planar[]={reinterpret_cast<uint8_t*>(y),reinterpret_cast<uint8_t*>(u),
                             reinterpret_cast<uint8_t*>(v)};
    const uint8_t* split[]={planar[0],reinterpret_cast<uint8_t*>(cb.data()),
                            reinterpret_cast<uint8_t*>(cr.data())};
    int stride[]={2*w,w,w}, pitch[]={2*w,2*w,2*w};
    for (int n=0;n<64;++n) {
        for (auto& sample:y) sample=rng()%1024;
        for (int i=0;i<w/2;++i) {
            u[i]=rng()%1024;
            v[i]=rng()%1024;
            cb[2*i]=uint16_t(u[i]<<6);
            cr[2*i]=uint16_t(v[i]<<6);
        }
        Statistics a,b;
        assert(measure(planar,stride,w,2,a));
        for (auto& sample:y) sample=uint16_t(sample<<6);
        assert(measure<true>(split,pitch,w,2,b));
        assert(prefixSei(a)==prefixSei(b));
    }
}

// Exercise the MaxRGB-only path with a prefilled heap. An initially
// empty heap must still retain dim highlights. A single bright sample
// anywhere in the group must count toward the 100 nit distribution.
static void checkLightBounds() {
    constexpr int w=8;
    const unsigned *lut=linearLight();
#ifdef PZ_HDR_AVX2
    // The last unrounded value the fast path accepts must be safe even
    // when several LUT entries round to the same tenth of a nit.
    for (unsigned floor=0;floor<=1000;++floor) {
        int last=pz_hdr_safe_cutoff(floor,lut);
        assert(lut[pz_hdr_bin(last)]<=floor);
        assert(lut[pz_hdr_bin(last+1)]>floor);
    }
#endif
    for (unsigned head : {0u, 50u, 999u, 1000u, 100000u}) {
        for(int changed=-1; changed<16; ++changed) {
            uint16_t y[16], u[4], v[4], uv[8];
            for(int i=0;i<16;++i) y[i]=i==changed ? 700 : 180+i;
            for(int i=0;i<4;++i) {
                u[i]=510+i;
                v[i]=515-i;
                uv[2*i]=uint16_t(u[i]<<6);
                uv[2*i+1]=uint16_t(v[i]<<6);
            }
            const uint8_t *planes[]={reinterpret_cast<uint8_t*>(y),reinterpret_cast<uint8_t*>(u),
                                     reinterpret_cast<uint8_t*>(v)};
            int strides[]={2*w,w,w};
            Histogram expected{};
            expected.light.top[0]=head;
            expected.light.count=1;
            for(int x=0;x<w;x+=2) {
                const uint8_t* pair[]={planes[0]+2*x,planes[1]+x,planes[2]+x};
                assert(pz_hdr_rows(false,pair,strides,2,0,2,expected.peak,expected.bins,&expected.light,lut));
            }
            assert(expected.light.above100==(changed>=0 ? 1u : 0u));
            for(bool packed : {false,true}) {
                if(packed) {
                    for(auto& value : y) value=uint16_t(value<<6);
                    planes[1]=reinterpret_cast<uint8_t*>(uv);
                    planes[2]=planes[1]+2;
                    strides[1]=strides[2]=2*w;
                }
                Histogram actual{};
                actual.light.top[0]=head;
                actual.light.count=1;
                assert(pz_hdr_rows(packed,planes,strides,w,0,2,actual.peak,actual.bins,&actual.light,lut));
                assert(actual.light.top[0]==expected.light.top[0] && actual.light.above100==expected.light.above100);
                assert(std::equal(expected.peak,expected.peak+3,actual.peak));
                assert(std::equal(expected.bins,expected.bins+4096,actual.bins));
            }
        }
    }
}

// Odd number of chroma rows exercises the band boundaries and merging.
// Compare the final SEI bit for bit with the single-threaded implementation.
static void checkWorkers() {
    constexpr int w=1920, h=1082;
    std::vector<uint16_t> y(w*h), u(w*h/4), v(w*h/4), uv(w*h/2);
    std::mt19937 rng(17);
    for (auto& a:y) a=rng()%1024;
    for (unsigned i=0;i<u.size();++i) {
        u[i]=rng()%1024;
        v[i]=rng()%1024;
        uv[2*i]=uint16_t(u[i]<<6);
        uv[2*i+1]=uint16_t(v[i]<<6);
    }
    const uint8_t* planes[]={reinterpret_cast<uint8_t*>(y.data()),reinterpret_cast<uint8_t*>(u.data()),
                             reinterpret_cast<uint8_t*>(v.data())};
    int pitch[]={w*2,w,w};
    PictureAnalyzer analyzer;
    Statistics single, bands;
    assert(measure(planes,pitch,w,h,single));
    for (int index:{0,w*h/2,w*h-1}) {
        y[index]+=1024;
        assert(!analyzer.process(planes,pitch,w,h,bands));
        y[index]-=1024;
        assert(analyzer.process(planes,pitch,w,h,bands));
        assert(prefixSei(single)==prefixSei(bands));
    }
    // A bad last chroma pair must invalidate its worker, even if another
    // thread already finished. The next picture starts with clean counters.
    const auto last=v.back();
    v.back()=1024;
    assert(!analyzer.process(planes,pitch,w,h,bands));
    v.back()=last;
    assert(analyzer.process(planes,pitch,w,h,bands));
    assert(prefixSei(single)==prefixSei(bands));
    for (auto& a:y) a=uint16_t(a<<6);
    planes[1]=reinterpret_cast<uint8_t*>(uv.data());
    planes[2]=planes[1]+2;
    pitch[1]=pitch[2]=w*2;
    assert(analyzer.process<true>(planes,pitch,w,h,bands));
    assert(prefixSei(single)==prefixSei(bands));

    // A worker may sleep across pictures. Alternate dark and bright flat
    // fields to expose stale histogram merges and missed or duplicate strips.
    std::fill(uv.begin(),uv.end(),uint16_t(512<<6));
    Statistics flat[2];
    for (int i=0;i<32;++i) {
        std::fill(y.begin(),y.end(),uint16_t((i%2 ? 940 : 64)<<6));
        if (i<2) assert(measure<true>(planes,pitch,w,h,flat[i]));
        assert(analyzer.process<true>(planes,pitch,w,h,bands));
        assert(prefixSei(flat[i%2])==prefixSei(bands));
    }
}

int main() {
    // One in 10000 pixels is brighter than the luminance percentile.
    // Two are brighter than the last MaxRGB percentile, whose wire label is 99.
    std::vector<uint16_t> gray(10000,64), neutral(2500,512);
    gray[0]=940;
    gray[1]=700;
    const auto* nc=reinterpret_cast<uint8_t*>(neutral.data());
    const uint8_t* data[]={reinterpret_cast<uint8_t*>(gray.data()),nc,nc};
    int stride[]={200,100,100};
    Statistics tail;
    assert(measure(data,stride,100,100,tail));
    assert(tail.percentile[1]==linearLight()[pz_hdr_bin(636*19147)] && tail.percentile[2]==100);
    assert(tail.percentile[8]==0);
    checkWorkers();
    checkGroups();
    checkSplitP010();
    checkLightBounds();
    checkBlocks();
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
    uint16_t packed[]={64<<6,64<<6,0,0,940<<6,940<<6,0,0},uv[]={512<<6,512<<6};
    const uint8_t* interleaved[]={reinterpret_cast<uint8_t*>(packed),reinterpret_cast<uint8_t*>(uv),
                                  reinterpret_cast<uint8_t*>(uv+1)};
    int padded[]={8,4,4};
    Statistics p010;
    assert(measure<true>(interleaved,padded,2,2,p010));
    assert(prefixSei(p010)==nal);
    assert(nal[0]==78 && nal[1]==1 && nal[2]==4 && nal.back()==128);
    for(size_t i=2;i<nal.size();++i) assert(nal[i-2] || nal[i-1] || nal[i]>2);
    assert(prefixSei(result,0).empty());
    assert(!measure(planes,pitch,3,2,result));
    y[0]=1024;
    assert(!measure(planes,pitch,2,2,result));
    puts("PQ transfer, measured MaxSCL, distribution, escaping and invalid samples passed");
}
