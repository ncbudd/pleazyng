// SPDX-License-Identifier: GPL-3.0-or-later
// CPU midpoint interpolation with prealigned ANVIL-S residuals.
#pragma once
#include <libavutil/frame.h>
#include <libavutil/pixfmt.h>
#include <stdlib.h>
#include "motion_weights.hpp"
#include "anvil.hpp"
#include <libswscale/swscale.h>

#ifndef PLZ_ANVIL_PATH
#define PLZ_ANVIL_PATH "/app0/assets/pleazyng/anvil-s.bin"
#endif

// D-nomv is a residual model. Use the same motion field for the midpoint
// and the two prealigned inputs. Area sample 4x4 subcells per model pixel,
// including the fractional blend with the stationary hypothesis.
typedef struct { int8_t dx,dy; uint16_t confidence; } plz_flow;
typedef struct {
    plz_anvil net;
    plz_flow field[120*68];
    uint8_t correction[3][ANVIL_H*ANVIL_W+64];
    struct SwsContext *up[2];
    uint8_t *plane;
    unsigned capacity;
    int64_t elapsed;
    unsigned samples;
} plz_refinement;

static float plz_unit(float x){return x<0?0:x>1?1:x;}

static void plz_align(const plz_refinement *r,const AVFrame *f,int side,float kr,float kb,
                      float yscale,float cscale,float black,float *input){
    int pitch=(f->width+15)/16;
    for(int row=0;row<ANVIL_H;row++)for(int col=0;col<ANVIL_W;col++){
        int value[3]={0};
        for(int i=0;i<4;i++){
            int y=((row*8+i*2+1)*f->height)/(8*ANVIL_H);
            for(int j=0;j<4;j++){
                int x=((col*8+j*2+1)*f->width)/(8*ANVIL_W);
                plz_flow v=r->field[(y/16)*pitch+x/16];
                for(int c=0;c<3;c++){
                    int sub=!!c, step=f->linesize[c];
                    int dx=side*(v.dx/(1<<sub)),dy=side*(v.dy/(1<<sub));
                    const uint8_t *p=f->data[c]+(y>>sub)*step+(x>>sub);
                    value[c]+=p[0]*256+v.confidence*(p[dy*step+dx]-p[0]);
                }
            }
        }
        float y=(value[0]/4096.f-black)/yscale;
        float u=(value[1]/4096.f-128)/cscale,v=(value[2]/4096.f-128)/cscale;
        float red=y+2*(1-kr)*v,blue=y+2*(1-kb)*u;
        float *pixel=input+((row+1)*(ANVIL_W+2)+col+1)*6;
        pixel[0]=plz_unit(red);
        pixel[1]=plz_unit((y-kr*red-kb*blue)/(1-kr-kb));
        pixel[2]=plz_unit(blue);
    }
}

// Expand signed, bounded residuals independently on each plane. Keep the
// original full-resolution high frequencies and never modify either source.
static int plz_refine(plz_refinement *r,const AVFrame *a,const AVFrame *b,AVFrame *m){
    const int w=m->width,h=m->height,pitch=(w+31)&~31;
    av_fast_malloc(&r->plane,&r->capacity,pitch*h+64);
    if(!r->plane)return 0;
    for(int s=0;s<=1;s++){
        r->up[s]=sws_getCachedContext(r->up[s],ANVIL_W,ANVIL_H,AV_PIX_FMT_GRAY8,
            w>>s,h>>s,AV_PIX_FMT_GRAY8,SWS_BILINEAR,NULL,NULL,NULL);
        if(!r->up[s])return 0;
    }
    int full=b->color_range==AVCOL_RANGE_JPEG;
    int hd=b->colorspace==AVCOL_SPC_BT709 || (b->colorspace==AVCOL_SPC_UNSPECIFIED && h>=720);
    float kr=hd?.2126f:.299f,kb=hd?.0722f:.114f,yscale=full?255:219,cscale=full?255:224;
    plz_align(r,a,-1,kr,kb,yscale,cscale,full?0:16,r->net.arena);
    plz_align(r,b, 1,kr,kb,yscale,cscale,full?0:16,r->net.arena+3);
    plz_anvil_run(&r->net);
    for(int y=0;y<ANVIL_H;y++)for(int x=0;x<ANVIL_W;x++){
        const float *raw=r->net.arena+ANVIL_OUTPUT+((y+1)*(ANVIL_W+2)+x+1)*3;
        float l=kr*raw[0]+(1-kr-kb)*raw[1]+kb*raw[2];
        float delta[]={l*yscale,(raw[2]-l)*cscale/(2*(1-kb)),(raw[0]-l)*cscale/(2*(1-kr))};
        for(int c=0;c<3;c++){
            float v=delta[c];
            if(!isfinite(v))return 0;
            r->correction[c][y*ANVIL_W+x]=(uint8_t)(128.5f+(v>16?16:v< -16?-16:v));
        }
    }
    const __m128i zero=_mm_set1_epi8(-128);
    for(int c=0;c<3;c++){
        int s=!!c;
        const uint8_t *src[]={r->correction[c],NULL,NULL,NULL};
        uint8_t *dest[]={r->plane,NULL,NULL,NULL};
        int lines[]={ANVIL_W,0,0,0},strides[]={pitch,0,0,0};
        if(sws_scale(r->up[s],src,lines,0,ANVIL_H,dest,strides)!=(h>>s))return 0;
        for(int y=0;y<(h>>s);y++){
            uint8_t *p=m->data[c]+y*m->linesize[c],*q=r->plane+y*pitch;
            int i=0;
            for(;i+16<=(w>>s);i+=16){
                __m128i value=_mm_loadu_si128((const __m128i*)(p+i));
                __m128i d=_mm_loadu_si128((const __m128i*)(q+i));
                value=_mm_adds_epu8(value,_mm_subs_epu8(d,zero));
                _mm_storeu_si128((__m128i*)(p+i),_mm_subs_epu8(value,_mm_subs_epu8(zero,d)));
            }
            for(;i<(w>>s);i++){
                int z=p[i]+q[i]-128;
                p[i]=z<0?0:z>255?255:z;
            }
        }
    }
    return 1;
}


typedef struct {
    int enabled, queued, anvil_used;
    plz_refinement *refine;
    AVFrame *previous,*middle;
    int64_t last;
} plz_motion;

static void plz_motion_reset(plz_motion *s){
    av_frame_free(&s->previous);av_frame_free(&s->middle);
    if(s->refine){
        plz_anvil_free(&s->refine->net);
        for(int i=0;i<2;i++)sws_freeContext(s->refine->up[i]);
        av_free(s->refine->plane);
        av_freep(&s->refine);
    }
    s->queued=s->anvil_used=0;
}

static unsigned plz_weight(int zero,int best,int second,int motion){
    const float x[]={zero/1024.f,best/1024.f,second/1024.f,motion/8.f};
    float sum=plz_offset[0];
    for(int i=0;i<12;i++){
        float z=plz_bias[i];
        for(int j=0;j<4;j++)z+=x[j]*plz_inputs[4*i+j];
        if(z>0)sum+=plz_outputs[i]*z;
    }
    return sum<0?0:sum>=1?256:(unsigned)(sum*256+.5f);
}

static inline int plz_sad(const AVFrame *a,const AVFrame *b,int x,int y,int dx,int dy){
    int sad=0;
    for(int j=2;j<16;j+=4){
        const uint8_t *p=a->data[0]+(y+j-dy)*a->linesize[0]+x-dx;
        const uint8_t *q=b->data[0]+(y+j+dy)*b->linesize[0]+x+dx;
        for(int i=2;i<16;i+=4)sad+=abs(p[i]-q[i]);
    }
    return sad;
}

static int plz_interpolate(plz_motion *s,const AVFrame *b,int64_t pts){
    s->anvil_used=0;
    if(!s->enabled)return 0;
    if(pts==AV_NOPTS_VALUE || b->format!=AV_PIX_FMT_YUV420P ||
       b->width>1920 || b->height>1088 || b->width<32 || b->height<32 ||
       ((b->width|b->height)&1) || b->decode_error_flags || (b->flags&AV_FRAME_FLAG_CORRUPT)){
        plz_motion_reset(s);return 0;
    }
    AVFrame *a=s->previous;
    int64_t prev=s->last;
    s->previous=av_frame_clone(b);s->last=pts;
    int ok=0;
    if(!a || a->width!=b->width || a->height!=b->height || pts<=prev ||
       (uint64_t)pts-(uint64_t)prev<32000 || (uint64_t)pts-(uint64_t)prev>51000)goto done;
    AVFrame *m=s->middle;
    if(!m || m->width!=b->width || m->height!=b->height){
        av_frame_free(&s->middle);s->middle=m=av_frame_alloc();
        if(!m)goto done;
        m->format=b->format;m->width=b->width;m->height=b->height;
        if(av_frame_get_buffer(m,32)<0){av_frame_free(&s->middle);goto done;}
    }
    m->color_trc=b->color_trc;m->pts=prev+(pts-prev)/2;
    if(!s->refine)s->refine=av_mallocz(sizeof(*s->refine));
    plz_refinement *r=s->refine;
    int64_t begin=av_gettime_relative();
    if(r && r->net.cooldown){--r->net.cooldown;r=NULL;}
    int tiles=0,poor=0;
    for(int y=0;y<b->height;y+=16)for(int x=0;x<b->width;x+=16){
        int dx=0,dy=0;
        unsigned w=0;
        if(x>=4 && y>=4 && x+20<=b->width && y+20<=b->height){
            int zero=plz_sad(a,b,x,y,0,0),best=zero,second=4096;
            if(zero>32){
                for(int u=-4;u<=4;u++)for(int v=-4;v<=4;v++){
                    if(!u && !v)continue;
                    int err=plz_sad(a,b,x,y,v,u);
                    if(err<best){second=best;best=err;dx=v;dy=u;}
                    else if(err<second)second=err;
                }
                w=plz_weight(zero,best,second,abs(dx)+abs(dy));
            }
            ++tiles;
            if(best>16*28)++poor;
        }
        if(r)r->field[(y/16)*((b->width+15)/16)+x/16]=(plz_flow){dx,dy,w};
        for(int c=0;c<3;c++){
            int sub=!!c;
            int ox=x>>sub,oy=y>>sub,maxx=b->width>>sub,maxy=b->height>>sub;
            int sx=dx/(1<<sub),sy=dy/(1<<sub),side=16>>sub;
            for(int j=oy;j<oy+side && j<maxy;j++){
                const uint8_t *p=a->data[c]+j*a->linesize[c],*q=b->data[c]+j*b->linesize[c];
                const uint8_t *l=p-sy*a->linesize[c],*r=q+sy*b->linesize[c];
                uint8_t *out=m->data[c]+j*m->linesize[c];
                for(int i=ox;i<ox+side && i<maxx;i++){
                    unsigned still=p[i]+q[i],warp=l[i-sx]+r[i+sx];
                    out[i]=(uint8_t)((still*(256-w)+warp*w+256)>>9);
                }
            }
        }
    }
    // Treat a widespread matching failure as an edit, not a pan.
    ok=tiles && poor*3<tiles;
    if(ok && r && plz_anvil_open(&r->net,PLZ_ANVIL_PATH)){
        s->anvil_used=plz_refine(r,a,b,m);
        // Measure the complete interpolation path. Amortize worker startup
        // over eight frames. Leave a quarter interval for decode and display.
        r->elapsed+=av_gettime_relative()-begin;
        ++r->samples;
        if(!s->anvil_used || r->samples==8 || r->elapsed>8*(pts-prev)){
            if(!s->anvil_used || r->elapsed*4>3*r->samples*(pts-prev)){
                r->net.cooldown=1000000/(pts-prev);
            }
            r->elapsed=0;r->samples=0;
        }
    }
done:
    av_frame_free(&a);return ok;
}
