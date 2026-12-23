// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/multiview.hpp"
#include <cassert>
int main(int argc, char** argv){
    assert(argc==5);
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
    auto sample=[](plz::Mosaic& panes,int x,int y){
        uint32_t result=0;
        assert(panes.visit([&](int,const uint32_t* data,int w,int h,int l,int t,int fw,int fh,auto...){
            if(data && x>=l && y>=t && x<l+fw && y<t+fh)result=data[w*(h/2)+w/2];
        }));
        return result;
    };
    auto red=sample(grid,480,540),blue=sample(grid,1440,540);
    assert((red&255)>220 && ((red>>16)&255)<32);
    assert((blue&255)<32 && ((blue>>16)&255)>220);
    grid.lockAudio();grid.move(1);
    assert(grid.focus==0 && grid.audible==1 && plz::previewAudio.token(1));
    tone(88);
    grid.cycle();assert(grid.floating);
    assert((sample(grid,720,540)&255)>220 && ((sample(grid,1600,840)>>16)&255)>220);
    grid.shift();assert(((sample(grid,270,840)>>16)&255)>220);
    grid.mute();assert(!plz::previewAudio.token(1));
    grid.mute();grid.lockAudio();assert(plz::previewAudio.token(0));
    grid.close();
    assert(!grid.active && !grid.visit([](auto...){}));
    assert(!plz::previewAudio.take(stale,512));
    plz::Mosaic hybrid;
    assert(hybrid.open({argv[1]}, {}, true));
    std::vector<uint32_t> tile(3840*2160);
    for(size_t i=0;i<tile.size();++i)tile[i]=0xff000000u|i;
    hybrid.gameFrame(tile.data(),3840,2160);
    assert(hybrid.focus==1 && hybrid.ready(1));
    for(int layout=0;layout<2;layout++){
        assert(hybrid.visit([&](int i,const uint32_t* px,int w,int h,int,int,int width,int height,auto...){
            if(i!=1)return;
            assert(px && w==3840 && h==2160 && width==(layout?1920:960) && height==(layout?1080:540));
            assert(std::equal(tile.begin(),tile.end(),px));
        }));
        if(layout){
            auto output=hybrid.compose(3840,2160);
            assert(output && output[1080*3840+1920]==tile[1080*3840+1920]);
            assert(output[1080*3840+1921]==tile[1080*3840+1921]);
        }
        hybrid.cycle();
    }
    hybrid.move(-1);assert(hybrid.focus==0);tone(44);
    hybrid.close();
    plz::Mosaic audio;
    assert(audio.open({argv[3],argv[2]}));
    tone(66);assert(audio.ready(0));
    audio.move(1);tone(88);audio.close();
    plz::Mosaic reader;
    assert(reader.open({argv[4]}, {}, false, {}, true));
    for(int i=0;i<200 && !reader.ready(0);i++)
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(reader.ready(0));
    unsigned changes=0,last=0;
    const auto start=std::chrono::steady_clock::now();
    while(std::chrono::steady_clock::now()-start<std::chrono::milliseconds(1100)){
        auto pixel=sample(reader,960,540);
        if(last!=pixel){++changes;last=pixel;}
        std::this_thread::sleep_for(std::chrono::milliseconds(4));
    }
    assert(changes>=18); // a 24 Hz picture should advance faster than the old 12 Hz cap
    reader.close();
}
