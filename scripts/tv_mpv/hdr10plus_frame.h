// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "hdr10plus_meter.h"
#include "video/mp_image.h"
#include "video/fmt-conversion.h"
#include <libavutil/hdr_dynamic_metadata.h>
#include <libavutil/mem.h>
#include <pthread.h>

static unsigned pz_linear_light[4096];
static pthread_once_t pz_init_hdr_plus=PTHREAD_ONCE_INIT;
static void pz_init_hdr_meter(void) { pz_hdr_lut(pz_linear_light); }

// Return a reference in the exact format expected by mp_image and FFmpeg.
// A zero target has no display-dependent knee or Bezier curve.
static AVBufferRef *pz_hdr_plus_buffer(const struct pz_hdr_statistics *s) {
    size_t size;
    AVDynamicHDRPlus *meta=av_dynamic_hdr_plus_alloc(&size);
    if (!meta) return NULL;
    meta->itu_t_t35_country_code=0xb5;
    meta->application_version=1;
    meta->num_windows=1;
    meta->targeted_system_display_maximum_luminance=(AVRational){0,1};
    AVHDRPlusColorTransformParams *p=meta->params;
    p->window_upper_left_corner_x=p->window_upper_left_corner_y=(AVRational){0,1};
    p->window_lower_right_corner_x=p->window_lower_right_corner_y=(AVRational){1,1};
    for (int i=0;i<3;i++) p->maxscl[i]=(AVRational){s->maxScl[i],100000};
    p->average_maxrgb=(AVRational){s->average,100000};
    p->fraction_bright_pixels=(AVRational){s->fraction,1000};
    p->num_distribution_maxrgb_percentiles=9;
    for (int i=0;i<9;i++) {
        p->distribution_maxrgb[i].percentage=pz_hdr_percentages[i];
        p->distribution_maxrgb[i].percentile=(AVRational){s->percentile[i],100000};
    }
    AVBufferRef *buf=av_buffer_create((uint8_t*)meta,size,av_buffer_default_free,NULL,0);
    if (!buf) av_free(meta);
    return buf;
}

// Only for the *output* of the Profile 7/8 compatibility filter. Do not
// read opaque surfaces, apply an IPT transform twice or replace authored SEI.
static bool pz_attach_hdr_plus(struct mp_image *img) {
    const struct mp_image_params *p=&img->params;
    if (!p->no_dovi || img->dovi || img->enhancement_layer ||
        imgfmt2pixfmt(img->imgfmt)!=AV_PIX_FMT_YUV420P10LE ||
        p->color.transfer!=PL_COLOR_TRC_PQ || p->color.primaries!=PL_COLOR_PRIM_BT_2020 ||
        p->repr.sys!=PL_COLOR_SYSTEM_BT_2020_NC || p->repr.levels!=PL_COLOR_LEVELS_LIMITED)
        return false;
    for (int i=0;i<img->num_ff_side_data;i++)
        if (img->ff_side_data[i].type==AV_FRAME_DATA_DYNAMIC_HDR_PLUS) return false;
    const uint8_t *data[]={img->planes[0],img->planes[1],img->planes[2]};
    int pitch[3];
    for (int i=0;i<3;i++) {
        if (img->stride[i]<0 || img->stride[i]>65536) return false;
        pitch[i]=img->stride[i];
    }
    if (!pz_hdr_valid(false,data,pitch,img->w,img->h)) return false;
    int peak[3]={0};
    unsigned bins[4096]={0};
    struct pz_hdr_statistics s;
    pthread_once(&pz_init_hdr_plus,pz_init_hdr_meter);
    if (!pz_hdr_rows(false,data,pitch,img->w,0,img->h,peak,bins) ||
        !pz_hdr_summary(peak,bins,pz_linear_light,img->w,img->h,&s)) return false;
    AVBufferRef *buf=pz_hdr_plus_buffer(&s);
    if (!buf) return false;
    struct mp_ff_side_data sd={.type=AV_FRAME_DATA_DYNAMIC_HDR_PLUS,.buf=buf};
    MP_TARRAY_APPEND(NULL,img->ff_side_data,img->num_ff_side_data,sd);
    img->params.color.hdr.ootf=(struct pl_hdr_bezier){0};
    img->params.color.hdr.max_pq_y=img->params.color.hdr.avg_pq_y=0;
    for (int i=0;i<3;i++) img->params.color.hdr.scene_max[i]=s.maxScl[i]*.1f;
    img->params.color.hdr.scene_avg=s.average*.1f;
    return true;
}
