// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <immintrin.h>
#include "pixel_weights.h"

#include "playback_stats.h"

// A per-sample network refines the tile prior using the disagreement
// between the two stationary and the two motion-aligned predictions.
// Ten-bit differences use the training scale, but the blend keeps all bits.
static inline int plz_pixel(int a,int b,int l,int r,int prior,int ten){
    int x=abs(a-b)>>(2*ten),y=abs(l-r)>>(2*ten);
    int sum=plz_pixel_bias+32768;
    for(int i=0;i<2;i++){
        const int *k=plz_pixel_hidden[i];
        int h=k[0]*x+k[1]*y+k[2]*prior+k[3]*256;
        if(h>0)sum+=h*plz_pixel_out[i];
    }
    int w=sum<0?0:sum>=256*65536?256:sum/65536;
    return ((a+b)*(256-w)+(l+r)*w+256)>>9;
}

static inline __m128i plz_pixel8(__m128i a,__m128i b,__m128i l,__m128i r,int prior,int ten){
    const __m128i zero=_mm_setzero_si128(),one=_mm_set1_epi16(256);
    __m128i x=_mm_sub_epi16(_mm_max_epi16(a,b),_mm_min_epi16(a,b));
    __m128i y=_mm_sub_epi16(_mm_max_epi16(l,r),_mm_min_epi16(l,r));
    if(ten){x=_mm_srli_epi16(x,2);y=_mm_srli_epi16(y,2);}
    __m128i h[2];
    // The generator bounds each hidden sum by 30720 and the output
    // accumulator by INT32_MAX, including rounding.
    for(int i=0;i<2;i++){
        const int *k=plz_pixel_hidden[i];
        __m128i z=_mm_add_epi16(_mm_mullo_epi16(x,_mm_set1_epi16(k[0])),
                                _mm_mullo_epi16(y,_mm_set1_epi16(k[1])));
        h[i]=_mm_max_epi16(zero,_mm_add_epi16(z,_mm_set1_epi16(k[2]*prior+k[3]*256)));
    }
    __m128i coeff=_mm_set1_epi32((unsigned)(uint16_t)plz_pixel_out[1]<<16 | (uint16_t)plz_pixel_out[0]);
    __m128i bias=_mm_set1_epi32(plz_pixel_bias+32768);
    __m128i lo=_mm_madd_epi16(_mm_unpacklo_epi16(h[0],h[1]),coeff);
    __m128i hi=_mm_madd_epi16(_mm_unpackhi_epi16(h[0],h[1]),coeff);
    __m128i w=_mm_packs_epi32(_mm_srai_epi32(_mm_add_epi32(lo,bias),16),
                              _mm_srai_epi32(_mm_add_epi32(hi,bias),16));
    w=_mm_min_epi16(one,_mm_max_epi16(w,zero));
    __m128i s=_mm_add_epi16(a,b),t=_mm_add_epi16(l,r),u=_mm_sub_epi16(one,w);
    lo=_mm_madd_epi16(_mm_unpacklo_epi16(s,t),_mm_unpacklo_epi16(u,w));
    hi=_mm_madd_epi16(_mm_unpackhi_epi16(s,t),_mm_unpackhi_epi16(u,w));
    return _mm_packs_epi32(_mm_srli_epi32(_mm_add_epi32(lo,_mm_set1_epi32(256)),9),
                           _mm_srli_epi32(_mm_add_epi32(hi,_mm_set1_epi32(256)),9));
}
