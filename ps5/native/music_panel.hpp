// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <string>
#include <vector>
#include <random>
#include <memory>
#include <chrono>
#include "visualizer.hpp"

namespace plztv {
// PlayerScreen and the OSD share a small visible window. References, accounts
// and playback URLs stay in the profile's queue on the application thread.
struct MusicPanel {
    enum Button { Shuffle, Previous, Play, Next, Repeat, Words, Queue, More, Count };
    enum Command { Refresh, RestoreScene, SaveScene, CastPicker, ToggleGroup, OpenOutputs, PickOutput, CloseOutputs, ChangeShuffle, CycleRepeat, Jump, Earlier, Later, Remove, Advance, Rewind };
    enum Focus { Controls, Bar, Upcoming, List, Lines, Follow, Transport };
    struct Outputs {
        struct Line {std::string title,description,badge;bool selected=false;};
        std::vector<Line> rows;
        std::string title,hint;
        int first=0,total=0,cursor=0;
        bool visible=false,strongFocus=false;
        float sheetProgress=1;
        int textSize=0;
    } outputs;
    std::string videoRef,videoTitle,videoText;
    bool transcode=false;
    Visualizer visualizer;
    Focus focus=Controls;
    int button=Play,selected=0,index=0,total=0,first=0,repeat=0;
    bool cast=false,active=false,shuffled=false,paused=false,directLyrics=false;
    std::string key,title,artist,album,clock,notice,group;
    double seconds=0,duration=0;
    std::array<std::string,4> rows{},details{};
    std::array<int,4> lengths{};
    struct Thumbnail {
        std::vector<uint32_t> pixels;
        int width=0,height=0;
        unsigned accent=0;
        uint64_t generation=0;
    };
    std::array<std::shared_ptr<Thumbnail>,4> thumbnails{};
    std::shared_ptr<Thumbnail> primary;
    std::string primaryKey;
    std::string metadata,signal,source,albumTitle;
    static constexpr int backdropWidth=64,backdropHeight=36;
    std::array<uint32_t,backdropWidth*backdropHeight> backdrop{};
    int artWidth=0,artHeight=0;
    unsigned artVersion=0;
    void sample(const uint32_t* pixels,int width,int height,unsigned version){
        if(!pixels || width<=0 || height<=0 || width>16384 || height>16384 ||
           (artWidth==width && artHeight==height && artVersion==version))return;
        artWidth=width;artHeight=height;artVersion=version;
        // NgMusicBackdrop uses BoxFit.cover, 1.5x zoom, a 36 logical pixel
        // Gaussian blur and a three-stop diagonal scrim. Bake once per cover.
        constexpr int w=backdropWidth,h=backdropHeight,radius=9;
        constexpr float sigma=36.f*w*1.5f/1200.f;
        std::array<float,radius+1> kernel{};
        float sum=0;
        for(int i=0;i<=radius;i++){
            kernel[i]=std::exp(-.5f*i*i/(sigma*sigma));
            sum+=kernel[i]*(i?2:1);
        }
        for(auto& k:kernel)k/=sum;
        float scale=std::min(float(width)/w,float(height)/h)/1.5f;
        using RGB=std::array<float,3>;
        std::vector<RGB> horizontal(w*(h+2*radius));
        std::array<RGB,w+2*radius> row{};
        for(int y=-radius;y<h+radius;y++){
            for(int x=-radius;x<w+radius;x++){
                RGB color{};
                for(int j=0;j<4;j++)for(int i=0;i<4;i++){
                    int u=std::clamp(int(width*.5f+(x+(i+.5f)/4-w/2)*scale),0,width-1);
                    int v=std::clamp(int(height*.5f+(y+(j+.5f)/4-h/2)*scale),0,height-1);
                    auto pixel=pixels[v*width+u];
                    for(int c=0;c<3;c++)color[c]+=float((pixel>>(8*c))&255)/16;
                }
                row[x+radius]=color;
            }
            for(int x=0;x<w;x++)for(int i=-radius;i<=radius;i++)
                for(int c=0;c<3;c++)horizontal[(y+radius)*w+x][c]+=row[x+i+radius][c]*kernel[std::abs(i)];
        }
        for(int y=0;y<h;y++)for(int x=0;x<w;x++){
            float t=((x+.5f)*w+(y+.5f)*h)/(w*w+h*h);
            float alpha=t<.5f?.22f+.24f*t:.34f-.4f*(t-.5f);
            uint32_t pixel=uint32_t(std::lround(255*alpha))<<24;
            for(int c=0;c<3;c++){
                float value=0;
                for(int i=-radius;i<=radius;i++)
                    value+=horizontal[(y+i+radius)*w+x][c]*kernel[std::abs(i)];
                pixel|=uint32_t(std::lround(value))<<(8*c);
            }
            backdrop[y*w+x]=pixel;
        }
    }
    bool ready(int i)const{
        return i==Play || i==More || i==Words || (total>0 && (i!=Shuffle || total>1));
    }
    void move(int delta){
        if(focus==Controls){
            do button=(button+delta+Count)%Count;while(!ready(button));
        }else if(focus==Transport)button=std::clamp(button+delta,int(Previous),int(Next));
        else if(focus==List || focus==Upcoming)
            selected=std::clamp(selected+delta,focus==List?0:index+1,std::max(focus==List?0:index+1,total-1));
    }
    void list(){
        focus=List;selected=index;
    }
    template<class H> void refresh(const H& h){
        auto& music=h.music;
        total=music.bound && music.index<music.queue.size()?int(music.queue.size()):0;
        index=total?int(music.index):0;
        shuffled=total && !music.original.empty();
        repeat=total?(music.one?1:music.repeat?2:0):0;
        if((focus==List && !total) || (focus==Upcoming && index+1>=total))focus=Controls;
        if(focus==Controls && !ready(button))button=Play;
        if(focus==List)selected=std::clamp(selected,0,total-1);
        if(focus==Upcoming)selected=std::clamp(selected,index+1,total-1);
        first=focus==List?std::clamp(selected-2,0,std::max(0,total-4)):
            focus==Upcoming?std::max(index+1,selected-3):index+1;
        source=total && !music.playlistTitle.empty()?music.playlistTitle:albumTitle;
        metadata=total?music.queue[index].detail:"";
        for(int i=first;i<total && i<first+int(rows.size());++i){
            const auto& song=music.queue[i];
            rows[i-first]=song.title;details[i-first]=song.detail;lengths[i-first]=song.seconds;
        }
    }
    template<class H> bool act(H& h,Command command){
        auto& music=h.music;
        if(command==Refresh){refresh(h);return true;}
        if(command==SaveScene || command==RestoreScene)return false;
        if(!music.bound || music.index>=music.queue.size() || h.party.bound)return false;
        auto& q=music.queue;
        const size_t n=q.size(),current=music.index;
        if(command==Jump)return size_t(selected)<n && h.startSong(size_t(selected));
        if(command==Advance)return current+1<n?h.startSong(current+1):music.repeat && h.startSong(0);
        if(command==Rewind)return current?h.startSong(current-1):music.repeat && h.startSong(n-1);
        if((command==Earlier || command==Later || command==Remove) &&
           (focus!=List || size_t(selected)>=n || (command==Earlier && !selected) ||
            (command==Later && size_t(selected+1)>=n) || (command==Remove && size_t(selected)==current)))return false;
        if(command==ChangeShuffle && n<2)return false;
        auto old=q;
        auto order=music.original;
        const bool one=music.one,repeatAll=music.repeat;
        if(command==ChangeShuffle){
            if(order.empty()){
                // Keep the current occurrence playing, even with duplicate tracks.
                auto& permutation=music.original;
                for(size_t i=0;i<n;++i)permutation.push_back(i);
                std::swap(permutation.front(),permutation[current]);
                std::mt19937 rng(unsigned(std::chrono::steady_clock::now().time_since_epoch().count()));
                std::shuffle(permutation.begin()+1,permutation.end(),rng);
                for(size_t i=0;i<n;++i)q[i]=old[permutation[i]];
                music.index=0;
            }else{
                if(order.size()!=n)return false;
                for(size_t i=0;i<n;++i)q[order[i]]=old[i];
                music.index=order[current];music.original.clear();
            }
        }else if(command==CycleRepeat){
            music.one=music.repeat;music.repeat=!music.one && !one;
        }else{
            music.original.clear();
            size_t at=size_t(selected);
            if(command==Remove){
                q.erase(q.begin()+selected);
                if(at<current)--music.index;
            }else{
                size_t target=command==Earlier?at-1:at+1;
                std::swap(q[at],q[target]);
                if(current==at)music.index=target;
                else if(current==target)music.index=at;
            }
        }
        if(!h.saveMusic()){
            music.index=current;q=std::move(old);music.original=std::move(order);
            music.one=one;music.repeat=repeatAll;
            return false;
        }
        if(command==Earlier)--selected;
        if(command==Later)++selected;
        music.exhausted=false;
        refresh(h);return true;
    }
};
} // namespace plztv
