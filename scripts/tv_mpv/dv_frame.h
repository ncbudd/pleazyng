// SPDX-License-Identifier: GPL-3.0-or-later
// Called once per output picture after mpv's enhancement pairing and before
// VO negotiation. Both the native PQ plane and the SDR texture see the result.
#pragma once
#include "dv_compose.h"
#include "video/mp_image.h"
#include "video/fmt-conversion.h"
#include "common/common.h"
#include <libavutil/frame.h>

enum pz_picture { PZ_BASE, PZ_RESHAPED, PZ_FEL };

static const AVBufferRef *pz_metadata(const struct mp_image *img) {
    for (int i=0;i<img->num_ff_side_data;i++)
        if (img->ff_side_data[i].type==AV_FRAME_DATA_DOVI_METADATA)
            return img->ff_side_data[i].buf;
    return NULL;
}

static struct pz_planes pz_source(const struct mp_image *img) {
    return (struct pz_planes){{img->planes[0],img->planes[1],img->planes[2]},
        {img->stride[0],img->stride[1],img->stride[2]},img->w,img->h,imgfmt2pixfmt(img->imgfmt)==AV_PIX_FMT_P010LE};
}
static void pz_drop_mapping(struct mp_image *img,bool converted) {
    if (!converted) mp_image_params_restore_dovi_mapping(&img->params);
    img->params.no_dovi=true;
    img->params.no_enhancement_layer=true;
    img->params.repr.dovi=NULL;
    av_buffer_unref(&img->dovi);
    mp_image_unrefp(&img->enhancement_layer);
    int keep=0;
    for (int i=0;i<img->num_ff_side_data;i++) {
        struct mp_ff_side_data sd=img->ff_side_data[i];
        if (sd.type==AV_FRAME_DATA_DOVI_METADATA || sd.type==AV_FRAME_DATA_DOVI_RPU_BUFFER ||
            (converted && sd.type==AV_FRAME_DATA_DYNAMIC_HDR_PLUS)) av_buffer_unref(&sd.buf);
        else img->ff_side_data[keep++]=sd;
    }
    img->num_ff_side_data=keep;
}

// Chroma positions in half-luma units. Unknown HEVC siting defaults
// to left. A 2:1 layer puts base coordinate (x,y) at (x/2,y/2-1/4).
static int pz_siting_x(enum pl_chroma_location c) {
    return c==PL_CHROMA_CENTER || c==PL_CHROMA_TOP_CENTER || c==PL_CHROMA_BOTTOM_CENTER;
}
static int pz_siting_y(enum pl_chroma_location c) {
    if(c==PL_CHROMA_TOP_LEFT || c==PL_CHROMA_TOP_CENTER) return 0;
    return (c==PL_CHROMA_BOTTOM_LEFT || c==PL_CHROMA_BOTTOM_CENTER)?2:1;
}
static void pz_chroma_phase(struct pz_transform *t,enum pl_chroma_location bl,enum pl_chroma_location el) {
    t->el_x8=pz_siting_x(bl)-2*pz_siting_x(el);
    t->el_y8=pz_siting_y(bl)-2*pz_siting_y(el)-1;
}

static bool pz_can_read(const struct mp_image *img) {
    enum AVPixelFormat fmt=imgfmt2pixfmt(img->imgfmt);
    return fmt==AV_PIX_FMT_YUV420P10LE || fmt==AV_PIX_FMT_P010LE;
}

static enum pz_picture pz_convert_frame(struct mp_image **ref,int profile,bool allow,struct pz_gpu **gpu,
                                        struct pz_pool **pool) {
    struct mp_image *bl=*ref, *el=bl->enhancement_layer;
    if (profile!=7 && profile!=8) return PZ_BASE;
    // Unstamped or approximate matches cannot supply an RPU or a residual.
    if (profile!=7 || bl->params.no_enhancement_layer || !el ||
        bl->pts==MP_NOPTS_VALUE || el->pts==MP_NOPTS_VALUE ||
        !isfinite(bl->pts) || !isfinite(el->pts) || fabs(bl->pts-el->pts)>1e-6 ||
        !pz_can_read(el)) el=NULL;
    const AVBufferRef *meta=pz_metadata(bl);
    if (!meta && el) meta=pz_metadata(el);
    struct pz_transform transform;
    if (!allow || bl->params.no_dovi || !pz_can_read(bl) ||
        !pz_build_transform(&transform,meta,profile) || (transform.residual && !el)) goto base;

    if (el) pz_chroma_phase(&transform,bl->params.chroma_location,el->params.chroma_location);
    struct mp_image *dst=mp_image_alloc(pixfmt2imgfmt(AV_PIX_FMT_YUV420P10LE),bl->w,bl->h);
    if (!dst) goto base;
    struct pz_planes in=pz_source(bl),extra=el?pz_source(el):(struct pz_planes){0};
    const ptrdiff_t stride[]={dst->stride[0],dst->stride[1],dst->stride[2]};
    if (!pz_compose(pool,gpu,&transform,&in,el?&extra:NULL,dst->planes,stride)) {
        mp_image_unrefp(&dst);
        goto base;
    }
    mp_image_copy_attributes(dst,bl);
    pz_drop_mapping(dst,true);
    struct mp_image_params *p=&dst->params;
    p->repr.sys=p->sys_orig=PL_COLOR_SYSTEM_BT_2020_NC;
    p->repr.levels=PL_COLOR_LEVELS_LIMITED;
    p->color.primaries=p->primaries_orig=PL_COLOR_PRIM_BT_2020;
    p->color.transfer=p->transfer_orig=PL_COLOR_TRC_PQ;
    p->chroma_location=PL_CHROMA_CENTER;
    // Source HDR10+ describes different pixels. Clear its scene statistics.
    p->color.hdr.ootf=(struct pl_hdr_bezier){0};
    p->color.hdr.max_pq_y=p->color.hdr.avg_pq_y=0;
    p->color.hdr.scene_avg=0;
    memset(p->color.hdr.scene_max,0,sizeof(p->color.hdr.scene_max));
    mp_image_unrefp(ref);
    *ref=dst;
    return transform.residual ? PZ_FEL : PZ_RESHAPED;
base:
    pz_drop_mapping(bl,false);
    return PZ_BASE;
}
