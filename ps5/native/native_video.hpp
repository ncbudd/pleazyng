// SPDX-License-Identifier: GPL-3.0-or-later
// The decoder owns the reference surfaces. Copy to a reusable display frame
// before adding the residual. Never modify a surface used by the decoder.
#pragma once
#include "fel.hpp"
#include "pp_frame.h"
static int plz_prepare_main10(AVFrame **dst,const pp_frame *src,plz_main10_view *view){
    if(!dst || !src || src->format!=PP_FRAME_NV12_10 || !src->planes[0] || !src->planes[1] ||
        !src->width || src->width>4096 || !src->height || src->height>2160 ||
        (((uintptr_t)src->planes[1]|src->strides[1])&1) ||
        ((src->width|src->height)&1) || src->strides[0]<(int)src->width*2 ||
        src->strides[1]<(int)src->width*2)return 0;
    AVFrame *b=*dst;
    if(!b || !av_frame_is_writable(b) || b->format!=AV_PIX_FMT_YUV420P10LE || b->width!=(int)src->width || b->height!=(int)src->height){
        av_frame_free(dst);
        if(!(*dst=b=av_frame_alloc()))return 0;
        b->format=AV_PIX_FMT_YUV420P10LE;b->width=src->width;b->height=src->height;
        if(av_frame_get_buffer(b,32)<0){av_frame_free(dst);return 0;}
    }
    b->pts=src->pts_us;
    b->best_effort_timestamp=AV_NOPTS_VALUE;
    *view=(plz_main10_view){src->planes[0],src->planes[1],src->strides[0],src->strides[1]};
    return 1;
}

static int plz_copy_main10(AVFrame **dst,const pp_frame *src){
    plz_main10_view view;
    if(!plz_prepare_main10(dst,src,&view))return 0;
    for(int y=0;y<(*dst)->height;y+=2)plz_read_main10_pair(&view,*dst,y);
    return 1;
}

static inline int plz_compose_main10(plz_fel *f,AVFrame **dst,const pp_frame *src,AVFrame *el,
                                     const AVDOVIMetadata *md,int64_t pts){
    plz_main10_view view;
    f->frameToken=0;
    if(!src || !el || pts==AV_NOPTS_VALUE || src->pts_us!=pts || el->pts!=pts ||
       !plz_prepare_main10(dst,src,&view))return 0;
    return plz_compose_source_timed(f,*dst,el,md,pts,&view);
}
