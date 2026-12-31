// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <string>

namespace plztv {
struct DialogueCue {
    double start=0,end=0;
    std::string text;
    bool valid()const{return start>=0 && end>start && end<=31536000 && !text.empty();}
};

struct Dialogue {
    enum Action { Browse, Jump, Align, First, Second, Reset, Export, Actions };
    int index=0,firstIndex=-1;
    double firstTime=0,firstStart=0;
    std::string firstText;
    static const char* label(int i){
        static const char* names[]={"Dialogue","Go to line","Align to current position",
            "Set first sync point","Apply second sync point","Reset timing","Export corrected SRT to USB"};
        return names[i];
    }
    static double time(double raw,double scale,int delay){
        return std::max(0.,(raw+delay/1000.)/scale);
    }
    static std::string stamp(double t){
        long long ms=std::llround(t*1000.);
        char value[40];
        std::snprintf(value,sizeof value,"%02lld:%02lld:%02lld,%03lld",ms/3600000,
                      ms/60000%60,ms/1000%60,ms%1000);
        return value;
    }
    template<class Engine> void nearest(Engine& e){
        *this={};
        int n=e.cues();
        double best=1e20;
        for(int i=0;i<n;i++){
            auto c=e.cue(i);
            if(!c.valid())continue;
            double diff=std::abs(time(c.start,e.scale(),e.subtitle())-e.position());
            if(diff<best){best=diff;index=i;}
        }
    }
    // Only a complete external track can be exported. The decoder's rolling
    // embedded cue cache is useful for navigation but never a complete SRT.
    template<class Engine> std::string serialize(Engine& e,std::string& output)const{
        output.clear();
        int n=e.cues();
        if(!e.external() || n<=0 || n>100000)return "Choose an external subtitle file";
        int lines=0;
        for(int i=0;i<n;i++){
            auto cue=e.cue(i);
            if(!cue.valid())return "Invalid line "+std::to_string(i+1);
            double from=time(cue.start,e.scale(),e.subtitle()),to=time(cue.end,e.scale(),e.subtitle());
            if(!(from>=0 && to<=31536000))return "Check subtitle timing";
            if(std::llround(to*1000)<=std::llround(from*1000))continue;
            output+=std::to_string(++lines)+"\n"+stamp(from)+" --> "+stamp(to)+"\n"+cue.text+"\n\n";
            if(output.size()>(8u<<20))return "Subtitles exceed 8 MiB";
        }
        if(output.empty())return "No lines after timing changes";
        return {};
    }
    template<class Engine> std::string exportSrt(Engine& e)const{
        std::string output;
        auto error=serialize(e,output);
        return error.empty()?e.saveSrt(output):error;
    }
    template<class Engine> std::string apply(Engine& e,int action,bool seekable){
        if(action==Reset){e.sync(1,0);firstIndex=-1;return "Timing reset";}
        if(action==Export)return exportSrt(e);
        auto c=e.cue(index);
        if(!c.valid())return "Choose a dialogue line";
        double scale=e.scale(),at=e.position();
        if(action==Jump || action==Browse){
            double target=time(c.start,scale,e.subtitle());
            if(!seekable || !(target<e.duration()))return "Cannot seek to this line";
            e.seek(target);return {};
        }
        if(!std::isfinite(at))return "No playback position";
        if(action==First || action==Second){
            if(!e.external())return "Drift correction requires an external track";
            if(action==First){
                firstIndex=index;firstTime=at;firstStart=c.start;firstText=c.text;
                return "Choose another line at least 10 seconds later";
            }
            auto saved=e.cue(firstIndex);
            if(firstIndex<0 || saved.start!=firstStart || saved.text!=firstText)
                return "Set the first point on this track";
            if(at-firstTime<10 || c.start<=firstStart)return "Use a later line and position";
            scale=(c.start-firstStart)/(at-firstTime);
            if(!(scale>=.8 && scale<=1.25))return "Check both sync points";
        }
        // EVO looks up a cue at clock * scale - delay.
        double offset=(at*scale-c.start)*1000;
        if(!(std::abs(offset)<=60000))return "Offset exceeds 60 seconds";
        e.sync(scale,int(std::lround(offset)));firstIndex=-1;
        return "Timing adjusted";
    }
};
}
