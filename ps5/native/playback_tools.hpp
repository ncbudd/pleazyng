// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <string>

namespace plztv {
struct PlaybackTools {
    enum Row { Jump, Sleep, AutoNext, Aspect, Subtitle, Sound, Gain, Save, Recall, LoopStart, LoopEnd, Count };
    enum Key { Toggle, Back, Previous, Next, Decrease, Increase, Select, Reset };
    const char* label(int i)const{
        static const char* titles[]={"Go to","Sleep timer","Play next episode automatically","Aspect ratio",
                                     "Subtitle timing","Audio timing","Volume boost","Set bookmark",
                                     "Go to bookmark","Loop start","Loop end"};
        return titles[i];
    }
    std::array<std::string,Count> value;
    std::string key,hint,title;
    bool opened=false,canSeek=false,inRoom=false;
    int selection=0;
    double duration=0,target=0,mark=-1,a=-1,b=-1;
    uint64_t sleepAt=0,repeatAfter=0;
    static std::string stamp(double seconds){
        if(!(seconds>=0 && seconds<=31536000))return "Off";
        int s=int(seconds);char text[40];
        std::snprintf(text,sizeof text,"%d:%02d:%02d",s/3600,s/60%60,s%60);
        return text;
    }
    template<class Engine> void update(Engine& e,uint64_t now){
        if(!e.active()){*this={};return;}
        if(key!=e.key()){
            *this={};key=e.key();title=e.title();mark=e.bookmark();
        }
        duration=e.duration();
        inRoom=e.inRoom();
        canSeek=!inRoom && !e.live() && duration>0 && duration<=31536000;
        if(!canSeek){a=b=-1;repeatAfter=0;}
        if(inRoom)sleepAt=0;
        if(sleepAt && now>=sleepAt){sleepAt=0;e.pause();}
        if(b>a && a>=0 && !e.busy() && now>=repeatAfter && e.position()>=b){
            e.seek(a);repeatAfter=now+1000;
        }
        if(!opened)return;
        auto time=[this](double seconds)->std::string{
            if(inRoom)return "Watch Together";
            if(!canSeek)return "Unavailable";
            return stamp(seconds);
        };
        value[Jump]=time(target);value[Save]=time(e.position());value[Recall]=time(mark);
        value[LoopStart]=time(a);value[LoopEnd]=time(b);
        value[Sleep]=inRoom?"Watch Together":sleepAt?std::to_string((sleepAt-now+59999)/60000)+" min":"Off";
        value[AutoNext]=e.autoNext()?"On":"Off";
        value[Aspect]=e.aspect();
        value[Sound]=std::to_string(e.sound())+" ms";
        value[Subtitle]=std::to_string(e.subtitle())+" ms";
        value[Gain]=e.passthrough()?"Bitstream":"+"+std::to_string(e.gain())+"%";
    }
    template<class Engine> bool input(Engine& e,Key action,uint64_t now){
        if(action==Toggle){
            if(!e.active() || e.busy())return false;
            opened=!opened;target=e.position();hint.clear();return true;
        }
        if(!opened)return false;
        hint.clear();
        if(action==Back){opened=false;return true;}
        if(action==Next || action==Previous){
            selection=(selection+(action==Next?1:Count-1))%Count;return true;
        }
        bool reset=action==Reset,select=action==Select;
        int sign=action==Decrease?-1:1;
        if(((selection==Jump || selection>=Save) && !canSeek) || ((selection==Sleep || selection==AutoNext) && inRoom)){
            hint=inRoom?"Controlled by Watch Together":"This stream has no timeline";return true;
        }
        if(e.busy()){hint="Wait for the current seek";return true;}
        switch(selection){
        case Jump:
            if(select){e.seek(std::clamp(target,0.,duration));opened=false;}
            else target=reset?0:std::clamp(target+sign*10.,0.,duration);
            break;
        case Save:
            if(select || reset){
                double point=reset?-1:e.position();
                if(e.store(point)){mark=point;hint=reset?"Bookmark removed":"Bookmark saved";}
                else hint="Cannot write bookmark";
            }
            break;
        case Recall:
            if(select && mark>=0 && mark<duration){e.seek(mark);opened=false;}
            else if(select)hint="Set a bookmark first";
            break;
        case LoopStart:
            if(reset || select){a=reset?-1:e.position();b=-1;repeatAfter=0;}
            break;
        case LoopEnd:
            if(reset)b=-1;
            else if(select){
                if(a<0 || e.position()<a+1){hint="Choose a start at least one second earlier";break;}
                b=e.position();e.seek(a);repeatAfter=now+1000;
            }
            break;
        case Sleep:{
            int minutes=sleepAt>now?int((sleepAt-now+59999)/60000):0;
            minutes=reset?0:std::clamp(minutes+sign*15,0,180);
            sleepAt=minutes?now+uint64_t(minutes)*60000:0;break;
        }
        case AutoNext:
            if(!e.setAutoNext(reset || !e.autoNext()))hint="Cannot save this preference";
            break;
        case Aspect:e.view(reset);break;
        case Sound:e.setSound(reset?0:std::clamp(e.sound()+sign*50,-500,500));break;
        case Subtitle:e.nudge(reset?-e.subtitle():sign*100);break;
        case Gain:
            if(e.passthrough())hint="Volume boost requires decoded audio";
            else e.setGain(reset?0:std::clamp(e.gain()+sign*10,0,300));
            break;
        }
        return true;
    }
};
inline PlaybackTools playbackTools;
}
