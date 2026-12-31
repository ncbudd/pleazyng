// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <string>

namespace plztv {
struct Visualizer {
    enum Scene { Aurora, Bloom, Orbitals, Prism, Tunnel, TrackMap, Count };
    enum Option { Choose, Lock, Shuffle, Interval, Details, Return, Options };
    static constexpr int intervals[]={15,30,60,120};
    static constexpr const char* names[]={"Aurora","Bloom","Orbitals","Prism","Tunnel","Track map"};
    int scene=0,interval=1,option=0;
    bool visible=false,locked=true,shuffle=false,menu=false,details=false,still=false;
    std::array<float,160> history{};
    uint64_t last=0,elapsed=0,recorded=0;
    unsigned seed=1;
    float level=0,peak=0,transient=0,phase=0;
    std::string setting()const{
        std::string data="10000";
        data[1]+=scene;data[2]+=interval;data[3]+=locked;data[4]+=shuffle;
        return data;
    }
    void restore(const std::string& data){
        if(data.size()!=5 || data[0]!='1' || data.find_first_not_of("012345")!=std::string::npos ||
           data[1]>='0'+Count || data[2]>'3' || data[3]>'1' || data[4]>'1')return;
        scene=data[1]-'0';interval=data[2]-'0';locked=data[3]=='1';shuffle=data[4]=='1';
    }
    void step(int delta){
        scene=(scene+delta+Count)%Count;elapsed=0;
    }
    void change(int direction){
        switch(option){
        case Choose:step(direction);break;
        case Lock:locked=!locked;elapsed=0;break;
        case Shuffle:shuffle=!shuffle;break;
        case Interval:interval=(interval+4+direction)%4;elapsed=0;break;
        case Details:details=!details;break;
        case Return:visible=menu=false;break;
        }
    }
    void open(uint64_t now){
        visible=true;last=recorded=now;elapsed=0;option=0;menu=false;
        seed=unsigned(now)|1u;history.fill(0);level=peak=transient=phase=0;
    }
    void tick(uint64_t now,unsigned meter,bool paused,bool reduced){
        uint64_t delta=now>last?std::min<uint64_t>(now-last,200):0;
        last=now;still=reduced;
        if(paused || still || !visible)return;
        if(!menu && !locked){
            elapsed+=delta;
            if(elapsed>=uint64_t(intervals[interval])*1000){
                seed=seed*1664525u+1013904223u;
                step(shuffle?1+int((seed>>8)%(Count-1)):1);
            }
        }
        phase=std::fmod(phase+delta*.001f,628.31853f);
        float input=float(meter&65535)/32768.f;
        float next=std::min(1.f,std::sqrt(input)*1.65f);
        float mix=1.f-std::exp(-float(delta)/(next>level?65.f:240.f));
        transient=std::max(std::max(0.f,next-level),transient*std::exp(-float(delta)/130));
        level+=(next-level)*mix;peak=float(meter>>16)/32768.f;
        if(now>=recorded+75){
            std::move(history.begin()+1,history.end(),history.begin());
            history.back()=level;recorded=now;
        }
    }
};
} // namespace plztv
