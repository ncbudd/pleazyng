// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "tempo.h"
#include "equalizer.h"
#include "parametric_editor.hpp"
#include "subtitle_review.hpp"
#include "cast_text.hpp"
#include "lyrics.hpp"
#include "music_panel.hpp"
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <string>

namespace plztv {
struct PlaybackTools {
    enum Row { Speed, Sleep, AutoNext, LyricPanel, Speakers, Scene, Zoom, Subtitle, Sound, Advanced, Jump, Aspect, Volume, Gain, Equalizer, Parametric, Review, AudioTracks, SubtitleTracks, Chapters, Information, Statistics, Step, Save, Recall, LoopStart, LoopEnd, Count };
    enum Key { Toggle, Back, Previous, Next, Decrease, Increase, Select, Reset };
    const char* label(int i)const{
        static const char* titles[]={"Playback speed","Sleep timer","Play next episode automatically","Lyrics","Speakers","Visualizer","Zoom",
                                     "Subtitle timing","Audio timing","Advanced","Go to","Aspect ratio","Volume","Volume boost","Equalizer","Parametric EQ","Subtitle editor",
                                     "Audio track","Subtitles","Chapters","File information","Playback statistics","Frame step","Set bookmark",
                                     "Go to bookmark","Loop start","Loop end"};
        return i==Speakers && !showLyrics?"Play on":titles[i];
    }
    std::array<std::string,Count> value;
    std::string key,hint,title;
    bool opened=false,canSeek=false,inRoom=false;
    int selection=Speed,choice=-1,chosen=-1,minutes=0,items=0;
    bool endSleep=false,showSpeed=true,showNext=true,showChapters=false;
    LyricView lyrics;
    bool showLyrics=false,videoCast=false;
    int redirect=-1;
    uint64_t openedAt=0;
    float reveal=1;
    // Flutter's NgKit.ease cubic (0.2, 0, 0, 1). Invert its time axis.
    static float transition(uint64_t elapsed){
        if(!elapsed)return 0;
        if(elapsed>=250)return 1;
        float lo=0,hi=1;
        for(int i=0;i<14;++i){
            float t=(lo+hi)/2,u=1-t;
            if(.6f*u*u*t+t*t*t<elapsed/250.f)lo=t;else hi=t;
        }
        return lo*lo*(3-2*lo);
    }
    bool visible(int row)const{
        return ((row!=LyricPanel && row!=Speakers && row!=Scene) || showLyrics || (row==Speakers && videoCast)) && (row!=Speed || showSpeed) && (row!=AutoNext || showNext) && (row!=Chapters || showChapters);
    }
    // Leave space for section headings, the preview and the help footer.
    // The same visibility rules apply to drawing and D-pad traversal.
    struct Window {
        std::array<int,Count> rows{};
        int total=0,start=0,end=0;
    };
    Window window(bool large)const{
        Window view;
        const bool picking=choice>=0,advanced=!picking && selection>Advanced;
        int first=picking?0:advanced?Jump:Speed,limit=picking?items:advanced?Count:Advanced+1;
        int selected=picking?choice:selection,focus=0;
        for(int i=first;i<limit;i++)if(picking || visible(i)){
            if(i==selected)focus=view.total;
            view.rows[view.total++]=i;
        }
        int fit=advanced?(large?12:14):large?13:15;
        view.start=std::clamp(focus-fit+2,0,std::max(0,view.total-fit));
        view.end=std::min(view.total,view.start+fit);
        return view;
    }
    template<class Engine> void availability(Engine& e){
        videoCast=!e.music() && !e.live() && !inRoom && (key.rfind("plex/video:@",0)==0 ||
            key.rfind("jellyfin/i:",0)==0 || key.rfind("emby/i:",0)==0);
        showLyrics=e.music() && !e.live();
        if(!showLyrics)lyrics.reset();
        showSpeed=!e.live() && !inRoom;
        showNext=!e.live() && e.episodeOrQueue();
        showChapters=!e.live() && e.hasChapters();
        if(!visible(selection)){
            choice=-1;selection=selection==Chapters?Information:Sleep;
        }
    }
    std::string choices[PLZ_SPEED_COUNT],preview;
    Dialogue dialogue;
    SubtitleReview review;
    ParametricEditor param;
    std::string owner;
    std::array<int,PLZ_EQ_VALUES> curve{},savedCurve{};
    void eqLabels(){
        static const char* names[]={"Preamp","31.25 Hz","62.5 Hz","125 Hz","250 Hz","500 Hz",
                                    "1 kHz","2 kHz","4 kHz","8 kHz","16 kHz"};
        for(int i=0;i<PLZ_EQ_VALUES;++i)
            choices[i]=std::string(names[i])+"    "+(curve[i]>0?"+":"")+std::to_string(curve[i])+" dB";
        choices[11]="Flat";choices[12]="Restore saved settings";choices[13]="Save for this profile";
    }
    template<class Engine> void adjustEq(Engine& e,bool select,bool reset,int sign){
        if(!e.pcm()){hint="Choose decoded audio to adjust EQ";return;}
        if(choice<PLZ_EQ_VALUES){
            curve[choice]=reset?0:std::clamp(curve[choice]+sign,choice?-12:-24,choice?12:0);
        }else if(!select)return;
        else if(choice==11)curve={};
        else if(choice==12)curve=savedCurve;
        else{
            if(e.saveCurve(curve)){savedCurve=curve;hint="Equalizer saved for this profile";}
            else hint="Could not save the equalizer";
            return;
        }
        e.applyCurve(curve);eqLabels();
    }
    static constexpr int sleeps[]={0,-1,5,10,15,30,45,60,90,120};
    static constexpr int songSleeps[]={0,15,30,60,-1};
    static int sleepCount(bool song){return int(song?std::size(songSleeps):std::size(sleeps));}
    static int sleepValue(bool song,int i){return song?songSleeps[i]:sleeps[i];}
    struct TimedSleep {uint64_t until=0;int minutes=0;};
    TimedSleep carrySleep(const std::string& profile)const{
        return owner==profile && !profile.empty() && sleepAt?TimedSleep{sleepAt,minutes}:TimedSleep{};
    }
    void restoreSleep(TimedSleep& saved,const std::string& profile){
        if(!saved.until || key.empty() || owner!=profile || profile.empty())return;
        if(!inRoom && !endSleep && !sleepAt){sleepAt=saved.until;minutes=saved.minutes;}
        saved={};
    }
    void timedSleep(uint64_t now,uint64_t delay){
        timer(0,0);
        sleepAt=now+delay;
        minutes=delay%60000?0:int(delay/60000);
    }
    static constexpr int zooms[]={50,75,90,100,110,120,130,140,150,175,200};
    static std::string speedText(int v){
        if(v==100)return "Normal";
        char speed[24];std::snprintf(speed,sizeof speed,"%.3gx",v/100.);
        return speed;
    }
    static std::string offset(int ms){
        if(ms>-10000 && ms<10000)return (ms>=0?"+":"")+std::to_string(ms)+" ms";
        char value[32];std::snprintf(value,sizeof value,"%+.1f s",ms/1000.);
        return value;
    }
    static std::string remaining(uint64_t ms){
        const auto seconds=(ms+999)/1000;
        std::string value="Active (";
        if(seconds>=3600)value+=std::to_string(seconds/3600)+"h ";
        if(seconds>=60)value+=std::to_string(seconds/60%60)+"m ";
        return value+std::to_string(seconds%60)+"s)";
    }
    void timer(int v,uint64_t now){
        minutes=v;endSleep=v<0;sleepAt=v>0?now+uint64_t(v)*60000:0;
    }
    template<class Engine> bool atEnd(Engine& e){
        if(!endSleep || e.inRoom())return false;
        timer(0,0);e.pause();return true;
    }
    template<class Engine> void picker(Engine& e){
        chosen=-1;choice=0;preview.clear();
        if(selection==Review){
            static_assert(int(SubtitleReview::Count)<=int(PLZ_SPEED_COUNT));
            review.open(e);items=review.size();review.update(e,choices,preview);return;
        }
        if(selection==Parametric){
            static_assert(int(ParametricEditor::Count)<=int(PLZ_SPEED_COUNT));
            param.open();items=ParametricEditor::Count;param.labels(choices);return;
        }
        if(selection==Equalizer){items=14;eqLabels();return;}
        if(selection==Subtitle){
            dialogue.nearest(e);items=Dialogue::Actions;
            for(int i=0;i<items;i++)choices[i]=Dialogue::label(i);
            return;
        }
        if(selection==Speed){
            items=PLZ_SPEED_COUNT;
            for(int i=0;i<items;i++){
                choices[i]=speedText(plz_speeds[i]);
                if(e.speed()==plz_speeds[i])chosen=i;
            }
        }else if(selection==Sleep){
            items=sleepCount(e.music());
            for(int i=0;i<items;i++){
                int m=sleepValue(e.music(),i);
                choices[i]=!m?"Off":m<0?(e.music()?"End of track":"End of video"):
                    !e.music() && m==60?"1 hour":m==90?"1 hour 30 minutes":
                    m==120?"2 hours":std::to_string(m)+" minutes";
                if(m==minutes && (m || !sleepAt))chosen=i;
            }
        }else{
            items=int(std::size(zooms))+1;choices[0]="Reset";
            for(int i=1;i<items;i++){
                choices[i]=std::to_string(zooms[i-1])+"%";
                if(e.zoom()==zooms[i-1])chosen=i;
            }
        }
        choice=std::max(0,chosen);
    }
    double duration=0,target=0,mark=-1,a=-1,b=-1;
    uint64_t sleepAt=0,repeatAfter=0;
    static std::string stamp(double seconds){
        if(!(seconds>=0 && seconds<=31536000))return "Off";
        int s=int(seconds);char text[40];
        std::snprintf(text,sizeof text,"%d:%02d:%02d",s/3600,s/60%60,s%60);
        return text;
    }
    template<class Engine> void update(Engine& e,uint64_t now){
        if(!e.active()){if(e.speed()!=100)e.setSpeed(100);if(e.zoom()!=100)e.setZoom(100);*this={};return;}
        if(key!=e.key() || owner!=e.profile()){
            e.setSpeed(100);e.setZoom(100);*this={};key=e.key();title=e.title();mark=e.bookmark();
            owner=e.profile();param.current=e.readCorrection();e.applyCorrection(param.current);
            e.readCurve(curve.data());savedCurve=curve;e.applyCurve(curve);
        }
        int stepped=e.pollStep(now);
        if(stepped)hint=stepped>0?"Paused on frame":"Frame unavailable. Try another position.";
        duration=e.duration();
        inRoom=e.inRoom();
        canSeek=!inRoom && !e.live() && duration>0 && duration<=31536000;
        if(!canSeek){a=b=-1;repeatAfter=0;}
        if(inRoom || (endSleep && !canSeek))timer(0,now);
        bool rateAllowed=canSeek && e.pcm();
        if(!rateAllowed && e.speed()!=100)e.setSpeed(100);
        if(sleepAt && now>=sleepAt){timer(0,now);e.pause();}
        if(b>a && a>=0 && !e.busy() && now>=repeatAfter && e.position()>=b){
            e.seek(a);repeatAfter=now+1000;
        }
        if(!opened)return;
        availability(e);
        if(lyrics)lyrics->update(e.position());
        reveal=e.reduceMotion()?1:transition(now-openedAt);
        auto time=[this](double seconds)->std::string{
            if(inRoom)return "Watch Together";
            if(!canSeek)return "Unavailable";
            return stamp(seconds);
        };
        value[Step]=!canSeek?time(target):e.busy()?"Seeking":Dialogue::stamp(e.position());
        value[Jump]=time(target);value[Save]=time(e.position());value[Recall]=time(mark);
        value[LoopStart]=time(a);value[LoopEnd]=time(b);
        value[Sleep]=inRoom?"Watch Together":endSleep?(e.music()?"End of track":"End of video"):sleepAt?remaining(sleepAt-now):"Off";
        value[AutoNext]=e.autoNext()?"On":"Off";
        value[Speed]=inRoom?"Watch Together":!canSeek?"Unavailable":e.pcm()?speedText(e.speed()):"PCM required";
        value[Zoom]=std::to_string(e.zoom())+"%";
        if(choice>=0 && selection==Subtitle){
            int n=e.cues();
            dialogue.index=std::clamp(dialogue.index,0,std::max(0,n-1));
            auto line=e.cue(dialogue.index);
            preview=line.valid()?line.text:"No text subtitles loaded";
            for(char& c:preview)if(c=='\n' || c=='\r')c=' ';
            choices[0]=line.valid()?"Line "+std::to_string(dialogue.index+1)+" of "+std::to_string(n)+
                "    "+stamp(Dialogue::time(line.start,e.scale(),e.subtitle())):"Dialogue";
        }
        if(choice>=0 && selection==Review){
            bool upload=review.sending;
            auto msg=review.update(e,choices,preview);
            items=review.size();
            if(upload!=review.sending)choice=0;
            choice=std::min(choice,items-1);
            if(!msg.empty())hint=msg;
        }
        value[Aspect]=e.aspect();
        value[Sound]=offset(e.sound());
        value[Subtitle]=offset(e.subtitle());
        value[Parametric]=!e.pcm()?"PCM required":param.current.enabled?"On":"Off";
        value[Equalizer]=!e.pcm()?"PCM required":curve!=savedCurve?"Unsaved":
            std::any_of(curve.begin(),curve.end(),[](int value){return value!=0;})?"Custom":"Flat";
        value[Volume]=e.passthrough()?"Bitstream":std::to_string(e.volume())+"%";
        value[Gain]=e.passthrough()?"Bitstream":"+"+std::to_string(e.gain())+"%";
    }
    template<class Engine> bool input(Engine& e,Key action,uint64_t now){
        redirect=-1;
        if(action==Toggle){
            if(!e.active() || e.busy())return false;
            lyrics.reset();opened=!opened;choice=-1;target=e.position();hint.clear();
            if(opened){openedAt=now;update(e,now);}
            return true;
        }
        if(!opened)return false;
        hint.clear();
        if(lyrics){
            if(action==Back)lyrics.reset();
            else if(action==Next || action==Previous)lyrics->move(action==Next?1:-1);
            else if(action==Increase || action==Decrease || action==Reset)
                lyrics->adjust(action==Increase?100:action==Decrease?-100:0);
            else if(action==Select){
                auto seconds=lyrics->target();
                if(!canSeek || e.busy())hint=inRoom?"Controlled by Watch Together":"Seeking unavailable";
                else if(seconds<0)hint="This line has no timing";
                else{e.seek(std::min(duration,seconds));lyrics->follow=true;}
            }
            return true;
        }
        if(action==Back){
            if(choice>=0 && selection==Review && review.sending){
                review.sending=false;review.confirm=-1;items=review.size();
                choice=SubtitleReview::Upload;review.update(e,choices,preview);
            }
            else if(choice>=0)choice=-1;
            else if(selection>Advanced)selection=Advanced;
            else opened=false;
            return true;
        }
        if(action==Next || action==Previous){
            review.confirm=-1;
            int delta=action==Next?1:-1;
            if(choice>=0)choice=(choice+items+delta)%items;
            else{
                int first=selection>Advanced?Jump:Speed;
                int count=(first==Jump?Count:Advanced+1)-first;
                do{selection=first+(selection-first+count+delta)%count;}while(!visible(selection));
            }
            return true;
        }
        bool reset=action==Reset,select=action==Select;
        int sign=action==Decrease?-1:1;
        if(((selection==Jump || selection>=Step) && !canSeek) || ((selection==Sleep || selection==AutoNext) && inRoom)){
            hint=inRoom?"Controlled by Watch Together":"This stream has no timeline";return true;
        }
        if(e.busy()){hint="Wait for the current seek";return true;}
        if(choice>=0){
            if(selection==Review){
                bool upload=review.sending;
                hint=review.input(e,choice,select,reset,sign);
                if(upload!=review.sending){
                    choice=0;items=review.size();review.update(e,choices,preview);
                }
                return true;
            }
            if(selection==Parametric){
                if(!e.pcm())hint="Choose decoded audio to adjust EQ";
                else hint=param.edit(e,owner,choice,select,reset,sign);
                param.labels(choices);return true;
            }
            if(selection==Equalizer){adjustEq(e,select,reset,sign);return true;}
            if(selection==Subtitle){
                if(select || reset){
                    hint=dialogue.apply(e,reset?int(Dialogue::Reset):choice,canSeek);
                    if(hint.empty()){opened=false;choice=-1;}
                }else{
                    dialogue.index=std::clamp(dialogue.index+sign,0,std::max(0,e.cues()-1));
                }
                return true;
            }
            if(!select && !reset){choice=std::clamp(choice+sign,0,items-1);return true;}
            if(selection==Speed){
                if(canSeek && e.pcm())e.setSpeed(reset?100:plz_speeds[choice]);
                else hint="Choose a seekable title with decoded audio";
            }else if(selection==Zoom)e.setZoom(!choice || reset?100:zooms[choice-1]);
            else if(selection==Sleep){
                if(choice>=sleepCount(e.music())){choice=-1;return true;}
                int m=reset?0:sleepValue(e.music(),choice);
                if(m<0 && !canSeek){hint="This stream has no end time";return true;}
                timer(m,now);
            }
            choice=-1;return true;
        }
        if(select && (selection==Sleep || selection==Zoom || selection==Subtitle ||
                       (selection==Speed && canSeek && e.pcm()))){picker(e);return true;}
        switch(selection){
        case Advanced:if(select)selection=Jump;break;
        case AudioTracks:case SubtitleTracks:case Chapters:case Information:case Statistics:
            if(select){opened=false;redirect=selection;}
            break;
        case Zoom:{
            int i=0;
            while(i<int(std::size(zooms))-1 && zooms[i]!=e.zoom())++i;
            e.setZoom(reset?100:zooms[std::clamp(i+sign,0,int(std::size(zooms))-1)]);break;
        }
        case Step:
            if(reset)break;
            if(e.step(sign,now)){a=b=-1;repeatAfter=0;hint="Stepping…";}
            else hint="Choose a video with a seekable timeline";
            break;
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
            int i=0,last=sleepCount(e.music())-1;
            while(i<last && sleepValue(e.music(),i)!=minutes)++i;
            if(sleepValue(e.music(),i)!=minutes)i=0;
            int next=std::clamp(i+sign,0,last);
            if(sleepValue(e.music(),next)<0 && !canSeek)
                next=next+sign<=last && next+sign>=0?next+sign:i;
            timer(reset?0:sleepValue(e.music(),next),now);break;
        }
        case AutoNext:
            if(!e.setAutoNext(reset || !e.autoNext()))hint="Cannot save this preference";
            break;
        case Speed:{
            if(!canSeek || !e.pcm()){hint="Choose a seekable title with decoded audio";break;}
            int i=0;
            while(i<PLZ_SPEED_COUNT-1 && plz_speeds[i]!=e.speed())++i;
            e.setSpeed(reset?100:plz_speeds[std::clamp(i+sign,0,PLZ_SPEED_COUNT-1)]);
            break;
        }
        case LyricPanel:if(select && showLyrics)lyrics=e.lyrics();break;
        case Speakers:case Scene:
            if(select && (showLyrics || (selection==Speakers && videoCast))){opened=false;redirect=selection;}
            break;
        case Aspect:e.view(reset);break;
        case Sound:e.setSound(reset?0:std::clamp(e.sound()+sign*50,-500,500));break;
        case Subtitle:e.nudge(reset?-e.subtitle():sign*100);break;
        case Review:if(select)picker(e);break;
        case Parametric:
            if(!e.pcm())hint="Choose decoded audio to adjust EQ";
            else if(select)picker(e);
            break;
        case Equalizer:
            if(!e.pcm())hint="Choose decoded audio to adjust EQ";
            else if(select)picker(e);
            else if(reset){curve={};e.applyCurve(curve);}
            break;
        case Volume:
            if(e.passthrough())hint="Volume requires decoded audio";
            else e.setVolume(reset?100:std::clamp(e.volume()+sign*5,0,100));
            break;
        case Gain:
            if(e.passthrough())hint="Volume boost requires decoded audio";
            else e.setGain(reset?0:std::clamp(e.gain()+sign*10,0,300));
            break;
        }
        return true;
    }
};
inline PlaybackTools playbackTools;
inline MusicPanel musicPanel;
}
