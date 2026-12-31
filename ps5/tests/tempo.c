// SPDX-License-Identifier: GPL-3.0-or-later
#include <assert.h>
#include <math.h>
#include <stdint.h>
#define AUDIO_QUEUE_BLOCKS 12
#define AUDIO_BLOCK_SAMPLES 2048
#define EVO_AUDIO_MAX_CH 8
static int16_t audio_queue[AUDIO_QUEUE_BLOCKS][AUDIO_BLOCK_SAMPLES*EVO_AUDIO_MAX_CH];
static int audio_queue_count,audio_queue_read,audio_queue_write,evo_audio_channels;
static long long audio_samples_played;
static double audio_clock_seconds;
#include "../native/tempo_output.h"

static void verify(int rate,int ch){
    pleazyng_audio_reset();
    audio_samples_played=0;
    evo_audio_channels=ch;
    pleazyng_set_speed(rate);
    pleazyng_set_speed(0);
    assert(pleazyng_speed()==rate);
    // A periodic test signal with a period that does not divide the hop.
    int sample=0,prev=0,crossings=0;
    for(int i=0;i<12;i++){
        while(audio_queue_count<AUDIO_QUEUE_BLOCKS){
            for(int j=0;j<PLZ_GRAIN;j++,sample++){
                int16_t value=(int16_t)(16000*sin(6.283185307179586*sample/100.0));
                for(int c=0;c<ch;c++)audio_queue[audio_queue_write][j*ch+c]=c%2?-value:value;
            }
            audio_queue_write=(audio_queue_write+1)%AUDIO_QUEUE_BLOCKS;
            audio_queue_count++;
        }
        unsigned epoch;
        int frames=plz_audio_pull(&epoch);
        assert(frames==PLZ_GRAIN*rate/100);
        for(int j=0;j<PLZ_GRAIN;j++){
            int value=plz_pcm.output[j*ch];
            for(int c=0;c<ch;c++)assert(plz_pcm.output[j*ch+c]==(c%2?-value:value));
            if(prev<=0 && value>0)crossings++;
            prev=value;
        }
        plz_audio_complete(epoch,frames);
        assert(sample-audio_queue_count*PLZ_GRAIN+plz_pcm.cursor==audio_samples_played);
        assert(audio_clock_seconds==(double)((i+1)*PLZ_GRAIN*rate/100)/48000.);
    }
    assert(crossings>=245 && crossings<=247);
}

int main(void){
    for(int i=0;i<PLZ_SPEED_COUNT;i++){
        verify(plz_speeds[i],2);
        verify(plz_speeds[i],6);
        verify(plz_speeds[i],8);
    }
    pleazyng_audio_reset();
    unsigned epoch;
    audio_queue_count=1;
    assert(!plz_audio_pull(&epoch) && !plz_audio_pull(&epoch));
    assert(plz_audio_pull(&epoch)==PLZ_GRAIN && audio_queue_count==0);
    pleazyng_audio_reset();
    audio_samples_played=0;
    plz_audio_complete(epoch,PLZ_GRAIN);
    assert(!audio_samples_played);
    pleazyng_set_speed(75);
    audio_queue_count=3;
    assert(plz_audio_pull(&epoch)==1536 && plz_pcm.cursor==1536);
    pleazyng_set_speed(100);
    assert(plz_audio_pull(&epoch)==2048 && audio_queue_count==2);
    pleazyng_audio_reset();
    assert(!plz_pcm.cursor && !plz_pcm.history && !audio_queue_count);
    return 0;
}
