// SPDX-License-Identifier: GPL-3.0-or-later
#include "client.h"
#include <cstdio>
#include <initializer_list>
#include <cstring>
int main() {
    for(const char* bad : {"","localhost","http://192.168.1.2","127.0.0.1","224.0.0.1","192.0.02.1","192.168.1.12:90","10.4.3.999"})
        if(plz_direct_address(bad)||plz_direct_new(bad,0))return 1;
    if(!plz_direct_address("192.0.2.13"))return 6;
    for(int moon=0;moon<2;moon++) {
        auto s=plz_direct_new("192.0.2.13",moon);
        if(!s||strlen(plz_direct_pin(s))!=4||strspn(plz_direct_pin(s),"0123456789")!=4)return 2;
        uint8_t pcm[1920];const uint8_t *data;uint32_t id;
        if(plz_direct_audio(s,pcm,sizeof pcm)||plz_direct_video(s,&data,&id))return 3;
        if(plz_direct_run(s,0,1920,1080,60)>=0)return 4;
        plz_direct_cancel(s);plz_direct_cancel(s);
        PlzApp app;
        if(plz_direct_pair(s,&app,1)>=0)return 5;
        plz_direct_free(s);
    }
    puts("Direct Moonlight and Steam runtime initialization, PIN, cancellation and pre-pair guards passed");
}
