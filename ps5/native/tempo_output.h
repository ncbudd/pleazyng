// SPDX-License-Identifier: GPL-3.0-or-later
// Included by evo_audio_out.c after the audio ring declarations.
#pragma once
#include <pthread.h>
#include <math.h>
#define PLZ_TEMPO_IMPLEMENTATION
#include "tempo.h"
#define PLZ_EQ_IMPLEMENTATION
#include "equalizer.h"
_Static_assert(PLZ_GRAIN==AUDIO_BLOCK_SAMPLES && PLZ_CHANNELS==EVO_AUDIO_MAX_CH,"audio format changed");

static PlzTempo plz_pcm;
static PlzEqualizer plz_eq;
static PlzParametric plz_param;
static int plz_rate=100;
static int plz_volume=100;
int pleazyng_volume(void){
    return __atomic_load_n(&plz_volume,__ATOMIC_RELAXED);
}
void pleazyng_set_volume(int percent){
    if(percent>=0 && percent<=100)__atomic_store_n(&plz_volume,percent,__ATOMIC_RELAXED);
}
// The UI polls a single packed sample. No queues, locks or allocations
// are added to the AudioOut callback. With the visualizer closed it is idle.
static unsigned plz_level;
static int plz_observe;
unsigned pleazyng_meter(int enabled){
    __atomic_store_n(&plz_observe,enabled!=0,__ATOMIC_RELAXED);
    if(!enabled)__atomic_store_n(&plz_level,0,__ATOMIC_RELAXED);
    return __atomic_load_n(&plz_level,__ATOMIC_RELAXED);
}
static void plz_measure(const int16_t *samples,int frames,int channels){
    uint64_t energy=0;
    unsigned peak=0,count=(unsigned)(frames*channels);
    for(unsigned i=0;i<count;++i){
        int value=samples[i];
        unsigned magnitude=(unsigned)(value<0?-value:value);
        energy+=(uint64_t)(value*value);
        if(magnitude>peak)peak=magnitude;
    }
    unsigned mean=count?(unsigned)sqrt((double)energy/count):0;
    __atomic_store_n(&plz_level,(peak<<16)|mean,__ATOMIC_RELAXED);
}
static unsigned plz_audio_epoch;
static pthread_mutex_t plz_pcm_lock=PTHREAD_MUTEX_INITIALIZER;

// Linked-channel compression on decoded PCM. Catch peaks immediately and
// release over about 160 ms at 48 kHz. Gain stays equal across the speakers.
static int plz_night;
static float plz_night_gain=1.f;
void pleazyng_set_night(int enabled){
    pthread_mutex_lock(&plz_pcm_lock);
    plz_night=enabled!=0;
    plz_night_gain=1.f;
    pthread_mutex_unlock(&plz_pcm_lock);
}
static void plz_compress(int16_t *pcm,int frames,int channels){
    if(!plz_night || channels<1 || channels>PLZ_CHANNELS)return;
    for(int i=0;i<frames;i++,pcm+=channels){
        int peak=0;
        for(int c=0;c<channels;c++){
            int v=pcm[c];if(v<0)v=-v;
            if(v>peak)peak=v;
        }
        float target=peak<=4096?1.5f:(6144.f+(peak-4096)*.25f)/peak;
        if(target<plz_night_gain)plz_night_gain=target;
        else plz_night_gain+=(target-plz_night_gain)*(1.f/7680.f);
        for(int c=0;c<channels;c++)pcm[c]=(int16_t)(pcm[c]*plz_night_gain);
    }
}
void pleazyng_set_curve(const int *v){
    pthread_mutex_lock(&plz_pcm_lock);
    plz_eq_configure(&plz_eq,v,&plz_param);
    pthread_mutex_unlock(&plz_pcm_lock);
}
void pleazyng_set_parametric(const PlzParametric *p){
    if(!plz_valid_param(p))return;
    pthread_mutex_lock(&plz_pcm_lock);
    plz_param=*p;
    plz_eq_configure(&plz_eq,plz_eq.controls,&plz_param);
    pthread_mutex_unlock(&plz_pcm_lock);
}

int pleazyng_speed(void){
    return __atomic_load_n(&plz_rate,__ATOMIC_RELAXED);
}
void pleazyng_set_speed(int percent){
    for(int i=0;i<PLZ_SPEED_COUNT;i++){
        if(percent==plz_speeds[i]){
            __atomic_store_n(&plz_rate,percent,__ATOMIC_RELAXED);
            return;
        }
    }
}

void pleazyng_audio_reset(void){
    pthread_mutex_lock(&plz_pcm_lock);
    ++plz_audio_epoch;
    __atomic_store_n(&plz_level,0,__ATOMIC_RELAXED);
    plz_eq.channels=0;
    plz_night_gain=1.f;
    plz_pcm.channels=0;
    plz_pcm.history=plz_pcm.cursor=plz_pcm.waiting=0;
    audio_queue_read=audio_queue_write=0;
    __atomic_store_n(&audio_queue_count,0,__ATOMIC_RELEASE);
    pthread_mutex_unlock(&plz_pcm_lock);
}

static int plz_audio_pull(unsigned *epoch){
    pthread_mutex_lock(&plz_pcm_lock);
    *epoch=plz_audio_epoch;
    int speed=pleazyng_speed(),count=__atomic_load_n(&audio_queue_count,__ATOMIC_ACQUIRE);
    int used=0,released=0;
    if(speed==100 && !plz_pcm.cursor && !plz_pcm.history && count>0){
        memcpy(plz_pcm.output,audio_queue[audio_queue_read],sizeof(plz_pcm.output));
        used=PLZ_GRAIN;
        released=1;
    }else{
        used=plz_render_audio(&plz_pcm,audio_queue,AUDIO_QUEUE_BLOCKS,audio_queue_read,
                              count,evo_audio_channels,speed,&released);
    }
    if(used){
        plz_eq_process(&plz_eq,plz_pcm.output,PLZ_GRAIN,evo_audio_channels);
        plz_compress(plz_pcm.output,PLZ_GRAIN,evo_audio_channels);
        // Attenuate decoded PCM only. The bitstream path never enters this ring.
        int level=pleazyng_volume();
        if(level!=100)for(int i=0;i<PLZ_GRAIN*evo_audio_channels && i<PLZ_GRAIN*PLZ_CHANNELS;++i)
            plz_pcm.output[i]=(int16_t)((int)plz_pcm.output[i]*level/100);
    }
    if(__atomic_load_n(&plz_observe,__ATOMIC_RELAXED)){
        if(used && evo_audio_channels>0 && evo_audio_channels<=PLZ_CHANNELS)
            plz_measure(plz_pcm.output,PLZ_GRAIN,evo_audio_channels);
        else __atomic_store_n(&plz_level,0,__ATOMIC_RELAXED);
    }
    audio_queue_read=(audio_queue_read+released)%AUDIO_QUEUE_BLOCKS;
    if(released)__atomic_fetch_sub(&audio_queue_count,released,__ATOMIC_RELEASE);
    pthread_mutex_unlock(&plz_pcm_lock);
    return used;
}

// A seek can complete while AudioOut is blocked. Never apply a stale grain
// to the new clock or hold the queue lock across a device call.
static void plz_audio_complete(unsigned epoch,int used){
    pthread_mutex_lock(&plz_pcm_lock);
    if(epoch==plz_audio_epoch){
        audio_samples_played+=used;
        audio_clock_seconds=(double)audio_samples_played/48000.0;
    }
    pthread_mutex_unlock(&plz_pcm_lock);
}
