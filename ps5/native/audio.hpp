// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <mutex>

namespace plz {
// The UI audio port is already open. Feed it a bounded 48 kHz stereo queue
// instead of opening another main port for every preview. Replace queued audio
// immediately on focus changes, including when switching back to the same feed.
class PreviewAudio {
    std::array<int16_t,24000> samples{};
    std::mutex guard;
    size_t start=0,used=0;
    std::atomic<unsigned> selection{0};
public:
    void select(int index){
        std::lock_guard<std::mutex> lock(guard);
        start=used=0;
        unsigned next=(selection.load()&~7u)+8u;
        selection=next+unsigned(index+1);
    }
    unsigned token(int index)const{
        unsigned current=selection.load();
        return (current&7u)==unsigned(index+1)?current:0;
    }
    void put(unsigned key,const int16_t* pcm,size_t count){
        if(!key || !count || count>samples.size())return;
        std::lock_guard<std::mutex> lock(guard);
        if(selection.load()!=key)return;
        if(used+count>samples.size()){
            size_t drop=used+count-samples.size();
            start=(start+drop)%samples.size();used-=drop;
        }
        size_t pos=(start+used)%samples.size(),first=std::min(count,samples.size()-pos);
        std::copy_n(pcm,first,samples.begin()+pos);
        std::copy_n(pcm+first,count-first,samples.begin());
        used+=count;
    }
    bool take(int16_t* out,size_t count){
        if(!(selection.load()&7u))return false;
        std::lock_guard<std::mutex> lock(guard);
        if(used<count)return false;
        size_t first=std::min(count,samples.size()-start);
        std::copy_n(samples.begin()+start,first,out);
        std::copy_n(samples.begin(),count-first,out+first);
        start=(start+count)%samples.size();used-=count;
        return true;
    }
};
inline PreviewAudio previewAudio;
}
