// SPDX-License-Identifier: GPL-3.0-or-later
// Repack the software decode into a padded console slot. The codec is
// still FFmpeg. This tests the native surface consumer, never the hardware.
#pragma once
#include "../native/native_video.hpp"

typedef struct {
    uint8_t *storage;
    pp_frame slot;
} main10_fixture;

static int fill_main10(main10_fixture *fixture,AVFrame *src,int64_t pts){
    pp_frame *slot=&fixture->slot;
    if(!plz_fel_pair_valid(src,src) || !plz_pts_match(src,pts))return 0;
    const int w=src->width,h=src->height;
    if(!slot->planes[0]){
        const int ys=(w+31)*2,cs=(w+19)*2;
        uint8_t *mem=av_malloc((size_t)ys*h+(size_t)cs*(h/2));
        if(!mem)return 0;
        fixture->storage=mem;
        *slot=(pp_frame){.format=PP_FRAME_NV12_10,.width=w,.height=h,.coded_height=h,
                         .planes={mem,mem+ys*h},.strides={ys,cs}};
    }
    if(w!=(int)slot->width || h!=(int)slot->height)return 0;
    slot->pts_us=pts;
    for(int y=0;y<h;y++)memcpy(fixture->storage+y*slot->strides[0],plz_row(src,0,y),2*w);
    for(int y=0;y<h/2;y++){
        uint16_t *uv=(uint16_t*)(fixture->storage+h*slot->strides[0]+y*slot->strides[1]);
        const uint16_t *u=plz_row(src,1,y),*v=plz_row(src,2,y);
        int x=0;
        for(;x+8<=w/2;x+=8){
            __m128i a=_mm_loadu_si128((const __m128i*)(u+x));
            __m128i b=_mm_loadu_si128((const __m128i*)(v+x));
            _mm_storeu_si128((__m128i*)(uv+2*x),_mm_unpacklo_epi16(a,b));
            _mm_storeu_si128((__m128i*)(uv+2*x+8),_mm_unpackhi_epi16(a,b));
        }
        for(;x<w/2;x++){uv[2*x]=u[x];uv[2*x+1]=v[x];}
    }
    return 1;
}
