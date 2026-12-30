// SPDX-License-Identifier: GPL-3.0-or-later
// Same learned confidence model and half-displacement features as PS5 motion.hpp.
// Call on the presentation path only for matching SDR frames. Outputs one midpoint.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include "motion_weights.hpp"
#if !defined(PLZ_MIDPOINT_SCALAR) && defined(__ARM_NEON)
#include <arm_neon.h>
#define PLZ_MID_NEON 1
#elif !defined(PLZ_MIDPOINT_SCALAR) && (defined(__SSE2__) || defined(_M_X64))
#include <emmintrin.h>
#define PLZ_MID_SSE2 1
#endif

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
// Eight horizontal displacements share the same sixteen centre samples.
// Reverse the older image so matching lanes move in opposite directions.
// Use exactly eight bytes per load, including on tightly packed edge rows.
static inline void plz_score_row(const uint8_t *a,const uint8_t *b,int pitch,int step,int v,uint16_t *cost) {
#if defined(PLZ_MID_NEON) || defined(PLZ_MID_SSE2)
    if(step==1) {
#if defined(PLZ_MID_NEON)
        uint16x8_t sum=vdupq_n_u16(0);
#else
        __m128i sum=_mm_setzero_si128();
#endif
        for(int y=2;y<16;y+=4)for(int x=2;x<16;x+=4) {
            const uint8_t *p=a+(y-v)*pitch+x-3,*q=b+(y+v)*pitch+x-4;
#if defined(PLZ_MID_NEON)
            sum=vabal_u8(sum,vrev64_u8(vld1_u8(p)),vld1_u8(q));
#else
            __m128i l=_mm_loadl_epi64((const __m128i*)p);
            __m128i r=_mm_loadl_epi64((const __m128i*)q);
            l=_mm_shufflelo_epi16(l,0x1b);
            l=_mm_or_si128(_mm_slli_epi16(l,8),_mm_srli_epi16(l,8));
            __m128i d=_mm_or_si128(_mm_subs_epu8(l,r),_mm_subs_epu8(r,l));
            sum=_mm_add_epi16(sum,_mm_unpacklo_epi8(d,_mm_setzero_si128()));
#endif
        }
#if defined(PLZ_MID_NEON)
        vst1q_u16(cost,sum);
#else
        _mm_storeu_si128((__m128i*)cost,sum);
#endif
        cost[8]=(uint16_t)plz_score(a,b,pitch,1,v*pitch+4);
        return;
    }
#endif
    for(int u=-4;u<=4;u++)cost[u+4]=(uint16_t)plz_score(a,b,pitch,step,v*pitch+u*step);
}

// Each weighted sum fits in 17 bits. Widen before accumulation and
// round only once, as in the scalar edge loop.
#if defined(PLZ_MID_NEON)
static inline uint8x8_t plz_mid_mix(uint16x8_t s,uint16x8_t t,unsigned w) {
    uint32x4_t a=vmull_n_u16(vget_low_u16(s),(uint16_t)(256-w));
    uint32x4_t b=vmull_n_u16(vget_high_u16(s),(uint16_t)(256-w));
    a=vmlal_n_u16(a,vget_low_u16(t),(uint16_t)w);
    b=vmlal_n_u16(b,vget_high_u16(t),(uint16_t)w);
    return vmovn_u16(vcombine_u16(vrshrn_n_u32(a,9),vrshrn_n_u32(b,9)));
}
#elif defined(PLZ_MID_SSE2)
static inline __m128i plz_mid_mix(__m128i s,__m128i t,unsigned w) {
    __m128i weights=_mm_set1_epi32((int)((w<<16)|(256-w)));
    __m128i a=_mm_madd_epi16(_mm_unpacklo_epi16(s,t),weights);
    __m128i b=_mm_madd_epi16(_mm_unpackhi_epi16(s,t),weights);
    __m128i half=_mm_set1_epi32(256);
    return _mm_packs_epi32(_mm_srli_epi32(_mm_add_epi32(a,half),9),
                           _mm_srli_epi32(_mm_add_epi32(b,half),9));
}
#endif

static inline void plz_mid_row(const uint8_t *a,const uint8_t *b,uint8_t *out,
                               int width,int shift,unsigned weight) {
    int i=0;
    if(!shift)weight=0;
#if defined(PLZ_MID_NEON)
    for(;i+16<=width;i+=16) {
        uint8x16_t l=vld1q_u8(a+i),r=vld1q_u8(b+i);
        if(!weight)vst1q_u8(out+i,vrhaddq_u8(l,r));
        else {
            uint8x16_t p=vld1q_u8(a+i-shift),q=vld1q_u8(b+i+shift);
            uint8x8_t lo=plz_mid_mix(vaddl_u8(vget_low_u8(l),vget_low_u8(r)),
                                     vaddl_u8(vget_low_u8(p),vget_low_u8(q)),weight);
            uint8x8_t hi=plz_mid_mix(vaddl_u8(vget_high_u8(l),vget_high_u8(r)),
                                     vaddl_u8(vget_high_u8(p),vget_high_u8(q)),weight);
            vst1q_u8(out+i,vcombine_u8(lo,hi));
        }
    }
#elif defined(PLZ_MID_SSE2)
    for(;i+16<=width;i+=16) {
        __m128i l=_mm_loadu_si128((const __m128i*)(a+i)),r=_mm_loadu_si128((const __m128i*)(b+i));
        if(!weight)_mm_storeu_si128((__m128i*)(out+i),_mm_avg_epu8(l,r));
        else {
            __m128i p=_mm_loadu_si128((const __m128i*)(a+i-shift));
            __m128i q=_mm_loadu_si128((const __m128i*)(b+i+shift));
            __m128i z=_mm_setzero_si128();
            __m128i lo=plz_mid_mix(_mm_add_epi16(_mm_unpacklo_epi8(l,z),_mm_unpacklo_epi8(r,z)),
                                  _mm_add_epi16(_mm_unpacklo_epi8(p,z),_mm_unpacklo_epi8(q,z)),weight);
            __m128i hi=plz_mid_mix(_mm_add_epi16(_mm_unpackhi_epi8(l,z),_mm_unpackhi_epi8(r,z)),
                                  _mm_add_epi16(_mm_unpackhi_epi8(p,z),_mm_unpackhi_epi8(q,z)),weight);
            _mm_storeu_si128((__m128i*)(out+i),_mm_packus_epi16(lo,hi));
        }
    }
#endif
    for(;i<width;i++) {
        unsigned still=a[i]+b[i],warped=weight?a[i-shift]+b[i+shift]:still;
        out[i]=(uint8_t)((still*(256-weight)+warped*weight+256)>>9);
    }
}
// Every 16-row band writes disjoint luma and chroma rows. Sum the signed
// votes across the whole frame before deciding whether this is a scene cut.
static inline int plz_midpoint_rows(const uint8_t *a,const uint8_t *au,
                        const uint8_t *b,const uint8_t *bu,uint8_t *out,
                        int w,int h,int bgra,int first,int last) {
    int step=bgra?4:1,pitch=w*step,poor=0,tiles=0;
    for(int y=first;y<last;y+=16)for(int x=0;x<w;x+=16) {
        int dx=0,dy=0;
        unsigned weight=0;
        if(x>=4&&y>=4&&x+20<=w&&y+20<=h) {
            int pos=y*pitch+x*step+(bgra?1:0);
            int zero=plz_score(a+pos,b+pos,pitch,step,0),best=zero,second=4096;
            if(zero>48) {
                for(int v=-4;v<=4;v++) {
                    uint16_t costs[9];
                    plz_score_row(a+pos,b+pos,pitch,step,v,costs);
                    for(int u=-4;u<=4;u++) {
                        if(!u&&!v)continue;
                        int score=costs[u+4];
                        if(score<best){second=best;best=score;dx=u;dy=v;}
                        else if(score<second)second=score;
                    }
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
                int start=row*pitch+x*step;
                plz_mid_row(lhs+start,rhs+start,dst+start,right-x*step,shift,weight);
            }
        }
    }
    return tiles-2*poor;
}
static inline int plz_midpoint_planes(const uint8_t *a,const uint8_t *au,
                        const uint8_t *b,const uint8_t *bu,uint8_t *out,
                        int w,int h,int bgra) {
    if(!a||!b||!out||(!bgra&&(!au||!bu))||w<32||h<32||w>3840||h>2160||(w|h)&1)return 0;
    return plz_midpoint_rows(a,au,b,bu,out,w,h,bgra,0,h)>0;
}
static inline int plz_midpoint(const uint8_t *a,const uint8_t *b,uint8_t *out,
                               int w,int h,int bgra) {
    if(!a||!b||w<32||h<32||w>3840||h>2160)return 0;
    return plz_midpoint_planes(a,a+w*h,b,b+w*h,out,w,h,bgra);
}
