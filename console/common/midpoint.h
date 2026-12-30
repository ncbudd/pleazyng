// SPDX-License-Identifier: GPL-3.0-or-later
// Same learned confidence model and half-displacement features as PS5 motion.hpp.
// Call on the presentation path only for matching SDR frames. Outputs one midpoint.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include "motion_weights.hpp"

static unsigned plz_confidence(int zero,int best,int runner,int distance) {
    const float x[4]={zero/1024.f,best/1024.f,runner/1024.f,distance/8.f};
    float sum=plz_offset[0];
    for(int i=0;i<12;i++) {
        float z=plz_bias[i];
        for(int j=0;j<4;j++)z+=x[j]*plz_inputs[4*i+j];
        if(z>0)sum+=plz_outputs[i]*z;
    }
    return sum<0?0:sum>=1?256:(unsigned)(sum*256+.5f);
}
static int plz_score(const uint8_t *a,const uint8_t *b,int pitch,int step,int delta) {
    int sad=0;
    for(int y=2;y<16;y+=4)for(int x=2;x<16;x+=4) {
        int i=y*pitch+x*step;
        sad+=abs((int)a[i-delta]-b[i+delta]);
    }
    return sad;
}
static int plz_midpoint_planes(const uint8_t *a,const uint8_t *au,
                        const uint8_t *b,const uint8_t *bu,uint8_t *out,
                        int w,int h,int bgra) {
    if(!a||!b||!out||(!bgra&&(!au||!bu))||w<32||h<32||w>3840||h>2160||(w|h)&1)return 0;
    int step=bgra?4:1,pitch=w*step,poor=0,tiles=0;
    for(int y=0;y<h;y+=16)for(int x=0;x<w;x+=16) {
        int dx=0,dy=0;
        unsigned weight=0;
        if(x>=4&&y>=4&&x+20<=w&&y+20<=h) {
            int pos=y*pitch+x*step+(bgra?1:0);
            int zero=plz_score(a+pos,b+pos,pitch,step,0),best=zero,second=4096;
            if(zero>48) {
                for(int v=-4;v<=4;v++)for(int u=-4;u<=4;u++) {
                    if(!u&&!v)continue;
                    int score=plz_score(a+pos,b+pos,pitch,step,v*pitch+u*step);
                    if(score<best){second=best;best=score;dx=u;dy=v;}
                    else if(score<second)second=score;
                }
                weight=plz_confidence(zero,best,second,abs(dx)+abs(dy));
            }
            ++tiles;
            if(best>448)++poor;
        }
        for(int plane=0;plane<(bgra?1:2);plane++) {
            const uint8_t *lhs=plane?au:a,*rhs=plane?bu:b;
            uint8_t *dst=out+(plane?w*h:0);
            int shift=plane?(dy/2)*w+(dx/2)*2:dy*pitch+dx*step;
            int bottom=(y+16<h?y+16:h)>>plane;
            int right=(x+16<w?x+16:w)*step;
            for(int row=y>>plane;row<bottom;row++) {
                int start=row*pitch;
                if(!weight || !shift) {
                    for(int i=start+x*step;i<start+right;i++)
                        dst[i]=(uint8_t)((lhs[i]+rhs[i]+1)>>1);
                    continue;
                }
                for(int i=start+x*step;i<start+right;i++) {
                    unsigned still=lhs[i]+rhs[i], warped=lhs[i-shift]+rhs[i+shift];
                    dst[i]=(uint8_t)((still*(256-weight)+warped*weight+256)>>9);
                }
            }
        }
    }
    return tiles && poor*2<tiles;
}
static inline int plz_midpoint(const uint8_t *a,const uint8_t *b,uint8_t *out,
                               int w,int h,int bgra) {
    if(!a||!b||w<32||h<32||w>3840||h>2160)return 0;
    return plz_midpoint_planes(a,a+w*h,b,b+w*h,out,w,h,bgra);
}
