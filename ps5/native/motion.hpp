// SPDX-License-Identifier: GPL-3.0-or-later
// CPU midpoint interpolation. Both predictions use the same coordinates for
// all planes. Only the confidence estimator needs the trained network.
#pragma once
#include <libavutil/frame.h>
#include <libavutil/pixfmt.h>
#include <stdlib.h>
#include "motion_weights.hpp"

typedef struct {
    int enabled, queued;
    AVFrame *previous,*middle;
    int64_t last;
} plz_motion;

static void plz_motion_reset(plz_motion *s){
    av_frame_free(&s->previous);av_frame_free(&s->middle);
    s->queued=0;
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
done:
    av_frame_free(&a);return ok;
}
