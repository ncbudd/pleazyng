// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/multiview.hpp"
#include <cassert>
int main(int argc, char** argv){
    assert(argc==3);
    plz::Mosaic grid;
    assert(!grid.open({argv[1]}));
    assert(grid.open({argv[1],argv[2]}));
    assert(!grid.open({argv[1],argv[2]}));
    for(int i=0;i<200 && (!grid.ready(0)||!grid.ready(1));i++)
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(grid.ready(0) && grid.ready(1));
    // 4,800 frames at 48 kHz span 100 ms. Count positive crossings
    // to distinguish the two inputs after stereo conversion and switching.
    auto tone=[](int expected){
        int16_t samples[9600]{};
        bool received=false;
        for(int i=0;i<200 && !received;++i){
            received=plz::previewAudio.take(samples,9600);
            if(!received)std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        assert(received);
        int crossings=0;
        for(int i=2;i<9600;i+=2)if(samples[i-2]<=0 && samples[i]>0)++crossings;
        assert(std::abs(crossings-expected)<6);
    };
    tone(44);
    auto old=plz::previewAudio.token(0);
    grid.move(-1);
    assert(old && !plz::previewAudio.token(0));
    int16_t stale[512]{};
    plz::previewAudio.put(old,stale,512);
    tone(88);
    assert(grid.focus==1);
    auto pixels=grid.draw();
    auto red=pixels[135*960+240],blue=pixels[135*960+720];
    assert((red&255)>220 && ((red>>16)&255)<32);
    assert((blue&255)<32 && ((blue>>16)&255)>220);
    grid.close();
    assert(!grid.active && !grid.draw());
    assert(!plz::previewAudio.take(stale,512));
    plz::Mosaic hybrid;
    assert(hybrid.open({argv[1]}, {}, true));
    uint32_t tile[]={0xff005522,0xff335577,0xff557711,0xff882211};
    hybrid.gameFrame(tile,2,2);
    assert(hybrid.focus==1 && hybrid.ready(1) && hybrid.draw()[40*960+520]==tile[0]);
    hybrid.move(-1);assert(hybrid.focus==0);tone(44);
    hybrid.close();
}
