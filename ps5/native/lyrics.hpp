// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cmath>
#include <cctype>
#include <iterator>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace plztv {
struct Lyrics {
    using Text=std::string;
    struct Span {int start;size_t end;};
    struct Line {int start;Text text;std::vector<Span> words;};
    static constexpr int maxTime=86400000;
    static constexpr size_t limit=512u<<10;
    std::vector<Line> lines;
    std::vector<std::pair<int,int>> timeline;
    size_t bytes=0;
    Text status="Loading lyrics…";
    int offset=0,active=-1,focus=0,position=0;
    bool follow=true;
    std::function<bool(int)> store;
    static Text trimmed(const Text& text){
        auto first=text.find_first_not_of(" \t\r\n");
        return first==Text::npos?"":text.substr(first,text.find_last_not_of(" \t\r\n")-first+1);
    }
    static int number(const Text& text){
        if(text.empty() || text.size()>8)return -1;
        int value=0;
        for(char c:text){
            if(c<'0' || c>'9')return -1;
            value=value*10+c-'0';
        }
        return value;
    }
    static int timestamp(const Text& stamp){
        size_t colon=stamp.find(':');
        if(colon==Text::npos || colon>3)return -1;
        auto point=stamp.find('.',colon+1);
        auto digits=stamp.substr(colon+1,point-colon-1);
        int minute=number(stamp.substr(0,colon)),second=number(digits);
        if(minute<0 || digits.size()>2 || second<0 || second>59)return -1;
        int ms=0;
        if(point!=Text::npos){
            auto fraction=stamp.substr(point+1);
            if(fraction.empty() || fraction.size()>3)return -1;
            fraction.resize(3,'0');ms=number(fraction);
            if(ms<0)return -1;
        }
        return (minute*60+second)*1000+ms;
    }
    void add(int time,Text text,std::vector<Span> words={}){
        if(lines.size()>=4096 || text.size()>4096 || bytes+text.size()>limit)return;
        if(words.empty())text=trimmed(text);
        if(text.empty())return;
        for(char& c:text)if(static_cast<unsigned char>(c)<32)c=' ';
        bytes+=text.size();
        lines.push_back({time<0 || time>maxTime?-1:time,std::move(text),std::move(words)});
    }
    void finish(){
        timeline.clear();
        for(size_t i=0;i<lines.size();++i)if(lines[i].start>=0)timeline.emplace_back(lines[i].start,int(i));
        std::sort(timeline.begin(),timeline.end());
        status=lines.empty()?"No lyrics available":"";
    }
    void parseText(const Text& raw){
        if(raw.size()>limit || raw.find('\0')!=Text::npos){finish();return;}
        int shift=0;
        size_t pos=raw.compare(0,3,"\xef\xbb\xbf")==0?3:0;
        while(pos<raw.size() && lines.size()<4096){
            auto end=raw.find('\n',pos);
            Text line=trimmed(raw.substr(pos,end-pos));
            pos=end==Text::npos?raw.size():end+1;
            if(line.empty() || line.size()>4096)continue;
            std::vector<int> starts;
            size_t i=0;
            while(i<line.size() && line[i]=='['){
                auto last=line.find(']',i+1);
                if(last==Text::npos)break;
                Text token=line.substr(i+1,last-i-1);
                int ms=timestamp(token);
                if(ms>=0)starts.push_back(ms);
                else if(token.size()>=7 && std::equal(token.begin(),token.begin()+7,"offset:",
                    [](unsigned char a,char b){return std::tolower(a)==b;})){
                    auto value=trimmed(token.substr(7));
                    bool negative=value.size() && value.front()=='-';
                    if(negative || (value.size() && value.front()=='+'))value.erase(0,1);
                    int amount=number(value);
                    if(amount>=0 && amount<=30000)shift=negative?-amount:amount;
                }else if(token.find(':')==Text::npos)break;
                i=last+1;
            }
            auto words=line.substr(i);
            if(starts.empty())add(-1,words);
            else{
                Text plain;
                std::vector<Span> timing;
                for(size_t j=0;j<words.size();){
                    if(words[j]=='<'){
                        auto end=words.find('>',j+1);
                        int t=end==Text::npos?-1:timestamp(words.substr(j+1,end-j-1));
                        if(t>=0){
                            if(!timing.empty())timing.back().end=plain.size();
                            timing.push_back({t,0});j=end+1;continue;
                        }
                    }
                    plain+=words[j++];
                }
                if(!timing.empty())timing.back().end=plain.size();
                for(int when:starts){
                    if(bytes+plain.size()>limit)break;
                    add(when,plain,starts.size()==1?timing:std::vector<Span>{});
                }
            }
        }
        bool timed=false;
        for(auto& line:lines)if(line.start>=0){
            line.start=std::clamp(line.start-shift,0,maxTime);timed=true;
            for(auto& span:line.words)span.start=std::clamp(span.start-shift,0,maxTime);
        }
        if(timed){
            // A repeated LRC line can declare the timestamps of every occurrence.
            lines.erase(std::remove_if(lines.begin(),lines.end(),[](auto& l){return l.start<0;}),lines.end());
            std::stable_sort(lines.begin(),lines.end(),[](auto& a,auto& b){return a.start<b.start;});
        }
        finish();
    }
    void update(double seconds){
        if(!std::isfinite(seconds) || seconds<0 || seconds>86400 || timeline.empty())return;
        position=int(seconds*1000)-offset;
        auto it=std::upper_bound(timeline.begin(),timeline.end(),std::make_pair(position,4096));
        active=it==timeline.begin()?-1:std::prev(it)->second;
        if(follow)focus=std::max(0,active);
    }
    void move(int delta){
        if(lines.empty())return;
        focus=std::clamp(focus+delta,0,int(lines.size())-1);follow=false;
    }
    void adjust(int delta){
        if(timeline.empty())return;
        int value=delta?std::clamp(offset+delta,-30000,30000):0;
        if(value!=offset && store && !store(value)){status="Could not save timing";return;}
        offset=value;status.clear();follow=true;
    }
    double target()const{
        if(size_t(focus)>=lines.size() || lines[focus].start<0)return -1;
        return std::max(0,lines[focus].start+offset)/1000.;
    }
};
using LyricView=std::shared_ptr<Lyrics>;
} // namespace plztv
