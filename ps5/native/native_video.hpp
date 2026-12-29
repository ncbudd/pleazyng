// SPDX-License-Identifier: GPL-3.0-or-later
// The decoder owns the reference surfaces. Copy to a reusable display frame
// before adding the residual. Never modify a surface used by the decoder.
#pragma once
#include "fel.hpp"
#include "pp_frame.h"
static inline int plz_view_main10(const pp_frame *src,plz_main10_view *view){
    if(!src || src->format!=PP_FRAME_NV12_10 || src->width>4096 || src->height>2160)return 0;
    *view=(plz_main10_view){src->planes[0],src->planes[1],src->strides[0],src->strides[1],NULL,0};
    return plz_nv12_10_valid(view,src->width,src->height);
}

static int plz_prepare_main10(AVFrame **dst,const pp_frame *src,plz_main10_view *view){
    if(!dst || !plz_view_main10(src,view))return 0;
    AVFrame *b=*dst;
    if(!b || !av_frame_is_writable(b) || b->format!=AV_PIX_FMT_YUV420P10LE || b->width!=(int)src->width || b->height!=(int)src->height){
        av_frame_free(dst);
        if(!(*dst=b=av_frame_alloc()))return 0;
        b->format=AV_PIX_FMT_YUV420P10LE;b->width=src->width;b->height=src->height;
        if(av_frame_get_buffer(b,32)<0){av_frame_free(dst);return 0;}
    }
    b->pts=src->pts_us;
    b->best_effort_timestamp=AV_NOPTS_VALUE;
    return 1;
}

static int plz_copy_main10(AVFrame **dst,const pp_frame *src){
    plz_main10_view view;
    if(!plz_prepare_main10(dst,src,&view))return 0;
    for(int y=0;y<(*dst)->height;y+=2)plz_read_main10_pair(&view,*dst,y);
    return 1;
}

// Deinterleave in the same slice that maps the RPU, including for MEL.
static inline uint64_t plz_single_main10(plz_fel *f,const pp_frame *src,
                                         const AVDOVIMetadata *md,int profile,int64_t pts){
    plz_main10_view view;
    if(!src || !md || pts==AV_NOPTS_VALUE || src->pts_us!=pts || !plz_single_wanted(f) ||
       !plz_view_main10(src,&view))return 0;
    // Only geometry and PTS are needed. The synchronous workers consume
    // the borrowed native planes before the decoder can recycle them.
    AVFrame shape={.width=src->width,.height=src->height,.format=AV_PIX_FMT_YUV420P10LE,
                   .pts=pts,.best_effort_timestamp=AV_NOPTS_VALUE};
    return plz_single_source_carrier(f,&shape,md,profile,pts,&view);
}

// UI panes have no Dolby pixel shader. Reshape their private surface once
// and retain the frame-matched colour matrices for linear-light conversion.
static inline int plz_preview_main10(plz_fel *f,AVFrame **dst,pp_frame *src,
                                      const AVDOVIMetadata *md,int profile){
    plz_main10_view view;
    if(!src || src->pts_us==AV_NOPTS_VALUE || !md || !plz_prepare_main10(dst,src,&view))return 0;
    plz_curve *t=av_malloc(3*sizeof(*t));
    if(!t || !profile || !plz_mapping_tables(md,t,profile)){av_free(t);return 0;}
    plz_map_rows(f,*dst,NULL,t,NULL,&view);
    av_free(t);
    for(int i=0;i<3;i++){src->planes[i]=(*dst)->data[i];src->strides[i]=(*dst)->linesize[i];}
    src->format=PP_FRAME_YUV420P10;
    src->coded_height=0;
    return 1;
}

static inline int plz_compose_main10(plz_fel *f,AVFrame **dst,const pp_frame *src,AVFrame *el,
                                     const AVDOVIMetadata *md,int64_t pts){
    plz_main10_view view;
    f->frameToken=0;
    if(!src || !el || pts==AV_NOPTS_VALUE || src->pts_us!=pts || el->pts!=pts ||
       !plz_prepare_main10(dst,src,&view))return 0;
    // pp_frame carries no chroma site. Preserve the base stream's declared
    // sample position when interpolating the enhancement layer.
    (*dst)->chroma_location=f->native_chroma;
    return plz_compose_source_timed(f,*dst,el,md,pts,&view);
}
