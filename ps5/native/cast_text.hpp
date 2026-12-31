// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "dialogue.hpp"
namespace plztv {
// Export only the currently selected text track. Respect the same delay and
// drift correction as the player. Text cannot introduce WebVTT markup.
template<class Engine> std::string castText(Engine& e){
    const int count=e.cues();
    const double scale=e.scale();
    const int delay=e.subtitle();
    if(count<1 || count>50000 || !std::isfinite(scale) || scale<=0)return {};
    auto stamp=[](double value){auto s=Dialogue::stamp(value);s[s.size()-4]='.';return s;};
    std::string out="WEBVTT\n\n";
    for(int i=0;i<count;i++){
        auto cue=e.cue(i);
        if(!cue.valid())continue;
        auto from=Dialogue::time(cue.start,scale,delay),to=Dialogue::time(cue.end,scale,delay);
        if(to<=from || to>31536000)continue;
        out+=stamp(from)+" --> "+stamp(to)+"\n";
        for(char ch:cue.text){
            if(ch=='&')out+="&amp;";
            else if(ch=='<')out+="&lt;";
            else if(ch=='>')out+="&gt;";
            else if(ch=='\n'){if(out.back()!='\n')out+='\n';}
            else if(static_cast<unsigned char>(ch)>=32)out+=ch;
        }
        if(out.back()!='\n')out+='\n';
        out+='\n';
        if(out.size()>4u<<20)return {};
    }
    return out.size()>8?out:std::string{};
}
}
