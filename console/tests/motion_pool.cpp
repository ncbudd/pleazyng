// SPDX-License-Identifier: GPL-3.0-or-later
#include "motion_pool.h"
#include <cassert>
#include <cstdio>
#include <vector>
#include <algorithm>
#include <chrono>
#include <string>

static void trial(int width,int height,int rounds) {
    size_t n=size_t(width)*height;
    std::vector<uint8_t> a(n),b(n),au(n/2),bu(n/2),reference(n*3/2),out(n*3/2);
#ifdef PLZ_POSIX_MOTION
    auto *pool=plzMotionCreate();
    assert(pool);
#else
    PlzMotionPool pool;
#endif
    for(int k=0;k<rounds;++k) {
        for(size_t i=0;i<n;++i) {
            a[i]=(uint8_t)(i*7+i/13+k);
            // Alternate complete cuts, static/translated footage and
            // mixed votes around the centre of the picture.
            b[i]=k%4==0 ? 0 : k%4==1 ? a[i] : k%4==2 && i<n/2 ? 0 :
                (uint8_t)((i+6)*7+(i+6)/13+k);
        }
        for(size_t i=0;i<n/2;++i) {
            au[i]=(uint8_t)(i*3+k);
            bu[i]=(uint8_t)(i*17-k);
        }
        int expected=plz_midpoint_planes(a.data(),au.data(),b.data(),bu.data(),reference.data(),width,height,0);
#ifdef PLZ_POSIX_MOTION
        int result=plzMotionFrame(pool,a.data(),au.data(),b.data(),bu.data(),out.data(),width,height);
#else
        int result=pool.compose(a.data(),au.data(),b.data(),bu.data(),out.data(),width,height);
#endif
        assert(expected==result && reference==out);
        if(k%4==0)assert(!result);
        if(k%4==1)assert(result);
    }
#ifdef PLZ_POSIX_MOTION
    plzMotionFree(pool);
#endif
}

// Optional reproducible stress case. This clock excludes decode and display.
static void profile() {
    using Clock=std::chrono::steady_clock;
    PlzMotionPool pool;
    constexpr int w=3840,h=2160,n=w*h;
    std::vector<uint8_t> a(n*3/2),b(a.size()),reference(a.size()),out(a.size());
    std::vector<int64_t> serial,parallel;
    for(size_t i=0;i<a.size();++i) {
        auto x=i%w,y=i/w;
        a[i]=(uint8_t)(17*x+23*y+x*y);
    }
    for(int i=0;i<60;++i) {
        std::rotate_copy(a.begin(),a.begin()+4,a.end(),b.begin());
        int accepted[2]={};
        for(int k=0;k<2;++k) {
            int usePool=(i+k)&1;
            auto start=Clock::now();
            accepted[k]=usePool ? pool.compose(a.data(),a.data()+n,b.data(),b.data()+n,out.data(),w,h) :
                                  plz_midpoint(a.data(),b.data(),reference.data(),w,h,0);
            auto elapsed=std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count();
            (usePool?parallel:serial).push_back(elapsed);
        }
        assert(accepted[0] && accepted[1] && reference==out);
        a.swap(b);
    }
    for(auto *values:{&serial,&parallel}) {
        std::sort(values->begin(),values->end());
        auto late=std::count_if(values->begin(),values->end(),[](int64_t us){return us>41666;});
        printf("UHD24 %s 60 frames, median %.2f ms, p95 %.2f ms, peak %.2f ms, %d over budget\n",
               values==&serial?"serial":"parallel",((*values)[29]+(*values)[30])/2000.,
               (*values)[56]/1000.,values->back()/1000.,int(late));
    }
}
int main(int argc,char **argv) {
    if(argc==2 && std::string(argv[1])=="--benchmark")profile();
    trial(320,180,4);
    trial(1920,1080,12);
    trial(2162,1086,7);
    trial(3840,2160,4);
    puts("Parallel motion, scene votes, partial bands, separate chroma and worker shutdown passed");
}
