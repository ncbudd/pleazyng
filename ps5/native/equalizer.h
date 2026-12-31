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
// Controller values use tenths of a dB and hundredths of Q so repeated
// button presses and profile round trips do not accumulate floating error.
enum { PLZ_PARAM_MAX=32 };
typedef struct { int type,hz,db10,q100; } PlzParamBand;
typedef struct {
    int enabled,db10,count;
    PlzParamBand bands[PLZ_PARAM_MAX];
} PlzParametric;
static inline int plz_valid_param(const PlzParametric *p){
    if(!p || (p->enabled!=0 && p->enabled!=1) || p->db10< -240 || p->db10>240 ||
       p->count<0 || p->count>PLZ_PARAM_MAX)return 0;
    for(int i=0;i<p->count;i++){
        const PlzParamBand *b=&p->bands[i];
        if(b->type<0 || b->type>2 || b->hz<10 || b->hz>22000 ||
           b->db10< -240 || b->db10>240 || b->q100<10 || b->q100>2000)return 0;
    }
    return 1;
}
#ifdef __cplusplus
extern "C" {
#endif
void pleazyng_set_night(int enabled);
void pleazyng_set_curve(const int *v);
void pleazyng_set_parametric(const PlzParametric *p);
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
    PlzEqBand filters[PLZ_EQ_BANDS+PLZ_PARAM_MAX];
} PlzEqualizer;

// Normalized peaking, low shelf and high shelf biquads, 48 kHz AudioOut.
static void plz_eq_band(PlzEqualizer *eq,int type,double hz,double db,double q){
    if(!db)return;
    PlzEqBand *f=&eq->filters[eq->count++];
    const double w=6.283185307179586*hz/48000.,c=cos(w),alpha=sin(w)/(2.*q);
    const double a=pow(10.,db/40.);
    if(!type){
        double d=1.+alpha/a;
        f->b0=(1.+alpha*a)/d;
        f->b1=f->a1=-2.*c/d;
        f->b2=(1.-alpha*a)/d;
        f->a2=(1.-alpha/a)/d;
    }else{
        double sign=type==1?-1.:1.,beta=2.*sqrt(a)*alpha;
        double plus=a+1.,minus=a-1.;
        double num=plus+sign*minus*c,den=plus-sign*minus*c,d=den+beta;
        f->b0=a*(num+beta)/d;
        f->b1=-2.*a*(sign*minus+plus*c)/d;
        f->b2=a*(num-beta)/d;
        f->a1=2.*(sign*minus-plus*c)/d;
        f->a2=(den-beta)/d;
    }
}
static void plz_eq_configure(PlzEqualizer *eq,const int *v,const PlzParametric *param){
    if(!plz_valid_curve(v) || !plz_valid_param(param))return;
    // v may refer to eq->controls when editing the parametric section.
    int graphic[PLZ_EQ_VALUES];
    memcpy(graphic,v,sizeof graphic);
    memset(eq,0,sizeof *eq);
    memcpy(eq->controls,graphic,sizeof graphic);
    double db=graphic[0];
    for(int i=0;i<PLZ_EQ_BANDS;i++){
        if(graphic[i+1]>0)db-=graphic[i+1];
        plz_eq_band(eq,0,31.25*(1<<i),graphic[i+1],1.414213562373095);
    }
    if(param->enabled){
        db+=param->db10/10.;
        for(int i=0;i<param->count;i++){
            const PlzParamBand *b=&param->bands[i];
            plz_eq_band(eq,b->type,b->hz,b->db10/10.,b->q100/100.);
        }
    }
    eq->gain=pow(10.,db/20.);
}
static void plz_eq_process(PlzEqualizer *eq,int16_t *samples,int frames,int channels){
    if((!eq->count && (eq->gain==1. || eq->gain==0.)) || channels<1 || channels>8)return;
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
