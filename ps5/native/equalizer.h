// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

// Pleazyng MusicAudioPolicy. The first control is preamp, followed by
// ten octave-spaced peaking filters. One curve applies to every channel,
// with independent filter history per channel.
enum { PLZ_EQ_BANDS=10, PLZ_EQ_VALUES=11 };
static inline int plz_valid_curve(const int *v){
    if(!v || v[0]>0 || v[0]<-24)return 0;
    for(int i=1;i<PLZ_EQ_VALUES;i++)if(v[i]>12 || v[i]<-12)return 0;
    return 1;
}
#ifdef __cplusplus
extern "C" {
#endif
void pleazyng_set_curve(const int *v);
#ifdef __cplusplus
}
#endif

#ifdef PLZ_EQ_IMPLEMENTATION
#include <math.h>
#include <string.h>

typedef struct {
    double b0,b1,b2,a1,a2,x[8],y[8];
} PlzEqBand;
typedef struct {
    int controls[PLZ_EQ_VALUES],count,channels;
    double gain;
    PlzEqBand filters[PLZ_EQ_BANDS];
} PlzEqualizer;

static void plz_eq_configure(PlzEqualizer *eq,const int *v){
    if(!plz_valid_curve(v))return;
    memset(eq,0,sizeof *eq);
    memcpy(eq->controls,v,sizeof eq->controls);
    int db=v[0];
    for(int i=0;i<PLZ_EQ_BANDS;i++){
        if(!v[i+1])continue;
        if(v[i+1]>0)db-=v[i+1];
        PlzEqBand *f=&eq->filters[eq->count++];
        double omega=6.283185307179586*31.25*(1<<i)/48000.;
        double alpha=sin(omega)/(2.*1.414213562373095);
        double a=pow(10.,v[i+1]/40.),denominator=1.+alpha/a;
        f->b0=(1.+alpha*a)/denominator;
        f->b1=f->a1=-2.*cos(omega)/denominator;
        f->b2=(1.-alpha*a)/denominator;
        f->a2=(1.-alpha/a)/denominator;
    }
    eq->gain=pow(10.,db/20.);
}
static void plz_eq_process(PlzEqualizer *eq,int16_t *samples,int frames,int channels){
    if((!eq->count && !eq->controls[0]) || channels<1 || channels>8)return;
    if(eq->channels!=channels){
        for(int i=0;i<eq->count;i++){
            memset(eq->filters[i].x,0,sizeof eq->filters[i].x);
            memset(eq->filters[i].y,0,sizeof eq->filters[i].y);
        }
        eq->channels=channels;
    }
    for(int n=0;n<frames;n++){
        for(int c=0;c<channels;c++){
            double x=(*samples)*eq->gain;
            for(int i=0;i<eq->count;i++){
                PlzEqBand *f=&eq->filters[i];
                double y=f->b0*x+f->x[c];
                f->x[c]=f->b1*x-f->a1*y+f->y[c];
                f->y[c]=f->b2*x-f->a2*y;
                x=y;
            }
            *samples++=(int16_t)(x>32767?32767:x< -32768?-32768:lrint(x));
        }
    }
    // Discard inaudible tails before denormals slow the audio thread.
    for(int i=0;i<eq->count;i++)for(int c=0;c<channels;c++){
        PlzEqBand *f=&eq->filters[i];
        if(fabs(f->x[c])+fabs(f->y[c])<1e-16)f->x[c]=f->y[c]=0;
    }
}
#endif
