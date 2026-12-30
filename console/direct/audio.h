// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <mutex>

// 200 ms at 48 kHz. All queue operations are in whole speaker frames.
class DirectAudio {
    static constexpr size_t capacity=9600;
    int16_t pcm[capacity*8]{};
    size_t head=0,available=0;
    unsigned input=0;
    std::mutex guard;
public:
    unsigned output=2; // Set once, before launching either worker.
    bool start(int count,int rate) {
        std::lock_guard lock(guard);
        head=available=input=0;
        if(rate!=48000||(output!=2&&output!=4&&output!=6&&output!=8)||
           (count!=2&&unsigned(count)!=output))return false;
        input=unsigned(count);
        return true;
    }
    void push(const int16_t *src,size_t count) {
        std::lock_guard lock(guard);
        if(!src||!input||!count||count>5760*input||count%input)return;
        size_t frames=count/input;
        if(frames+available>capacity) {
            head=(head+frames+available-capacity)%capacity;
            available=capacity-frames;
        }
        size_t offset=(head+available)%capacity;
        while(frames) {
            const size_t n=std::min(frames,capacity-offset);
            auto dst=pcm+offset*output;
            if(input==output)std::copy_n(src,n*input,dst);
            else for(size_t i=0;i<n;++i) {
                dst[0]=src[2*i];dst[1]=src[2*i+1];
                std::fill(dst+2,dst+output,0);
                dst+=output;
            }
            frames-=n;available+=n;src+=n*input;offset=0;
        }
    }
    bool read(void *buffer,size_t bytes) {
        std::lock_guard lock(guard);
        if(!buffer||!input||!bytes||bytes%(2*output)||bytes>available*2*output)return false;
        auto out=static_cast<uint8_t*>(buffer);
        size_t frames=bytes/(2*output);
        while(frames) {
            const size_t n=std::min(frames,capacity-head);
            auto src=pcm+head*output;
            for(size_t i=0;i<n*output;++i) {
                const auto sample=uint16_t(src[i]);
                *out++=uint8_t(sample);*out++=uint8_t(sample>>8);
            }
            available-=n;frames-=n;head=(head+n)%capacity;
        }
        return true;
    }
};
