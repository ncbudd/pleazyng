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

static void verify_equalizer(void){
    int curve[PLZ_EQ_VALUES]={0};
    int16_t pcm[PLZ_GRAIN*8]={0};
    pcm[0]=20000;
    pleazyng_set_curve(curve);
    plz_eq_process(&plz_eq,pcm,PLZ_GRAIN,8);
    assert(pcm[0]==20000 && !pcm[8]);
    curve[0]=-6;pleazyng_set_curve(curve);
    plz_eq_process(&plz_eq,pcm,PLZ_GRAIN,8);
    assert(pcm[0]==10024);
    curve[0]=1;assert(!plz_valid_curve(curve));
    curve[0]=0;curve[6]=-12;pleazyng_set_curve(curve);
    // At the centre frequency a -12 dB cut should leave 25.12% amplitude.
    for(int i=0;i<PLZ_GRAIN;i++)pcm[i*8]=(int16_t)(20000*sin(6.283185307179586*i/48.));
    plz_eq_process(&plz_eq,pcm,PLZ_GRAIN,8);
    for(int i=1024;i<PLZ_GRAIN;i++){
        assert(fabs(pcm[i*8]-5023.77*sin(6.283185307179586*i/48.))<3);
        for(int c=1;c<8;c++)assert(!pcm[i*8+c]);
    }
    curve[6]=13;pleazyng_set_curve(curve);assert(plz_eq.controls[6]==-12);
    curve[6]=12;curve[8]=6;pleazyng_set_curve(curve);
    assert(fabs(plz_eq.gain-pow(10.,-.9))<.00001);
    pleazyng_audio_reset();
    memset(pcm,0,sizeof pcm);plz_eq_process(&plz_eq,pcm,PLZ_GRAIN,8);
    for(int i=0;i<PLZ_GRAIN*8;i++)assert(!pcm[i]);
    memset(curve,0,sizeof curve);pleazyng_set_curve(curve);
}

static double response(int type,double hz){
    PlzParametric p={1,0,1,{{type,1000,-120,71}}};
    pleazyng_set_parametric(&p);
    int16_t pcm[PLZ_GRAIN*2]={0};
    double input=0,output=0;
    for(int i=0;i<PLZ_GRAIN;i++){
        pcm[2*i]=(int16_t)(12000*sin(6.283185307179586*hz*i/48000.));
        if(i>=1024)input+=(double)pcm[2*i]*pcm[2*i];
    }
    plz_eq_process(&plz_eq,pcm,PLZ_GRAIN,2);
    for(int i=1024;i<PLZ_GRAIN;i++){
        assert(pcm[2*i+1]==0);
        output+=(double)pcm[2*i]*pcm[2*i];
    }
    return sqrt(output/input);
}
static void verify_parametric(void){
    assert(fabs(response(0,1000)-.25119)<.001);
    assert(fabs(response(1,50)-.25119)<.005 && fabs(response(1,15000)-1)<.005);
    assert(fabs(response(2,50)-1)<.005 && fabs(response(2,15000)-.25119)<.005);
    int v[PLZ_EQ_VALUES]={0};v[6]=-12;pleazyng_set_curve(v);
    assert(plz_eq.count==2);
    PlzParametric p={1,-60,0,{{0}}};
    pleazyng_set_parametric(&p);assert(plz_eq.count==1 && plz_eq.controls[6]==-12);
    v[6]=0;pleazyng_set_curve(v);
    int16_t pcm[2]={20000,0};plz_eq_process(&plz_eq,pcm,1,2);assert(pcm[0]==10024);
    p.count=1;p.bands[0]=(PlzParamBand){0,22001,60,100};
    assert(!plz_valid_param(&p));pleazyng_set_parametric(&p);assert(!plz_eq.count);
    p.count=33;assert(!plz_valid_param(&p));
    memset(&p,0,sizeof p);pleazyng_set_parametric(&p);
}
static void verify_meter(void){
    evo_audio_channels=2;
    pleazyng_audio_reset();
    assert(!pleazyng_meter(1));
    pleazyng_set_volume(50);
    for(int i=0;i<PLZ_GRAIN*2;i++)audio_queue[0][i]=i%2?-16000:16000;
    unsigned epoch;
    audio_queue_count=1;
    assert(plz_audio_pull(&epoch)==PLZ_GRAIN);
    assert(pleazyng_meter(1)==((8000u<<16)|8000u));
    assert(plz_pcm.output[0]==8000 && plz_pcm.output[1]==-8000);
    pleazyng_set_volume(0);pleazyng_audio_reset();audio_queue_count=1;
    assert(plz_audio_pull(&epoch)==PLZ_GRAIN && !pleazyng_meter(1));
    pleazyng_set_volume(100);
    int16_t full[2]={INT16_MIN,INT16_MIN};
    plz_measure(full,1,2);
    assert(pleazyng_meter(1)==0x80008000u);
    assert(!pleazyng_meter(0));pleazyng_audio_reset();
}
int main(void){
    verify_meter();
    int16_t sample[8]={INT16_MIN,16384,-8192,2048,0,0,0,0};
    plz_compress(sample,1,8);assert(sample[0]==INT16_MIN);
    pleazyng_set_night(1);plz_compress(sample,1,8);
    assert(sample[0]==-13312 && sample[1]==6656 && sample[2]==-3328 && sample[3]==832);
    int16_t quiet[2]={2048,-2048};
    plz_compress(quiet,1,2);assert(quiet[0]<1024 && quiet[0]==-quiet[1]);
    pleazyng_audio_reset();assert(plz_night_gain==1.f);
    for(int i=0;i<24000;i++){quiet[0]=2000;plz_compress(quiet,1,1);}
    assert(quiet[0]>2900 && quiet[0]<=3000);
    pleazyng_set_night(0);
    verify_parametric();
    verify_equalizer();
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
