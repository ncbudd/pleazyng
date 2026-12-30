// SPDX-License-Identifier: GPL-3.0-or-later
#include "client.h"
#include "audio.h"
#include <vector>
#include <cstdio>
#include <initializer_list>
#include <cstring>
static bool audioTest() {
    DirectAudio sound;
    for(unsigned channels:{2u,4u,6u,8u}) {
        sound.output=channels;
        int16_t frame[]={10,-12,14,-16,18,-20,22,-24};
        uint8_t bytes[16]={};
        if(sound.start(2,44100)||sound.start(3,48000)||!sound.start(2,48000))return false;
        sound.push(frame,2);
        if(sound.read(bytes,1)||!sound.read(bytes,2*channels)||bytes[0]!=10||bytes[2]!=244||bytes[3]!=255)return false;
        for(unsigned i=4;i<channels*2;++i)if(bytes[i])return false;
        if(!sound.start(int(channels),48000))return false;
        std::vector<int16_t> data(4800*channels,42);
        sound.push(data.data(),data.size());
        sound.push(data.data(),data.size());
        sound.push(frame,channels);
        std::vector<uint8_t> tmp(2*9599*channels);
        if(!sound.read(tmp.data(),tmp.size())||!sound.read(bytes,2*channels))return false;
        for(unsigned i=0;i<channels;++i)if(bytes[2*i]!=uint8_t(frame[i]))return false;
        sound.push(frame,channels);
        if(sound.start(0,0)||sound.read(bytes,2*channels))return false;
    }
    return true;
}
int main() {
    if(!audioTest())return 9;
    puts("Stereo fallback, quad, 5.1 and 7.1 PCM, overflow alignment and reset passed");
    for(const char* bad : {"","localhost","http://192.168.1.2","127.0.0.1","224.0.0.1","192.0.02.1","192.168.1.12:90","10.4.3.999"})
        if(plz_direct_address(bad)||plz_direct_new(bad,0))return 1;
    if(!plz_direct_address("192.0.2.13"))return 6;
    for(int moon=0;moon<2;moon++) {
        auto s=plz_direct_new("192.0.2.13",moon);
        if(!s||strlen(plz_direct_pin(s))!=4||strspn(plz_direct_pin(s),"0123456789")!=4)return 2;
        uint8_t pcm[1920];const uint8_t *data;uint32_t id;
        if(plz_direct_audio(s,pcm,sizeof pcm)||plz_direct_video(s,&data,&id))return 3;
        if(plz_direct_run(s,0,1920,1080,60)>=0)return 4;
        if(plz_direct_configure(s,1,4,8,1)||plz_direct_codec(s)!=-1)return 7;
        int16_t axes[6]={};int64_t effect[8]={};
        plz_direct_seat(s,3,0,axes);
        plz_direct_detach(s,3);
        if(plz_direct_feedback(s,3,effect))return 8;
        plz_direct_cancel(s);plz_direct_cancel(s);
        PlzApp app;
        if(plz_direct_pair(s,&app,1)>=0)return 5;
        plz_direct_free(s);
    }
    puts("Direct Moonlight and Steam runtime initialization, PIN, cancellation and pre-pair guards passed");
}
