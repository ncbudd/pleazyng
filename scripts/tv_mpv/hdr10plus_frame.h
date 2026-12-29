// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "hdr10plus_meter.h"
#include "dv_workers.h"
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

struct pz_histogram {
    int peak[3];
    unsigned bins[4096];
    struct pz_hdr_luminance light;
    bool ok;
};
struct pz_hdr_job {
    bool packed;
    int w,h;
    const uint8_t *data[3];
    int pitch[3];
    struct pz_histogram *bands;
};
static void pz_meter_rows(void *opaque,int index,int count) {
    struct pz_hdr_job *job=opaque;
    struct pz_histogram *b=job->bands+index;
    int first=2*(job->h/2*index/count),last=2*(job->h/2*(index+1)/count);
    b->light.count=job->w*job->h/10000+1;
    b->ok=pz_hdr_rows(job->packed,job->data,job->pitch,job->w,first,last,b->peak,b->bins,&b->light,pz_linear_light);
}

static bool pz_measure_picture(const struct mp_image *img,bool packed,
                               struct pz_pool **pool,struct pz_hdr_statistics *s) {
    struct pz_hdr_job job={.packed=packed,.w=img->w,.h=img->h};
    for (int i=0;i<3;i++) {
        int plane=packed && i==2?1:i;
        if (!img->planes[plane] || img->stride[plane]<0 || img->stride[plane]>65536) return false;
        job.pitch[i]=img->stride[plane];
        job.data[i]=img->planes[plane];
    }
    if (!pz_hdr_valid(packed,job.data,job.pitch,img->w,img->h)) return false;
    if (packed) job.data[2]+=2;
    if (img->w*img->h<1920*1080) pool=NULL;
    struct pz_histogram *b=av_calloc(pool?PZ_BANDS:1,sizeof(*b));
    if (!b) return false;
    pthread_once(&pz_init_hdr_plus,pz_init_hdr_meter);
    job.bands=b;
    int count=pz_run(pool,pz_meter_rows,&job);
    for (int i=1;i<count;i++) {
        b[0].ok &= b[i].ok;
        pz_hdr_merge_y(&b[0].light,&b[i].light);
        for (int c=0;c<3;c++) b[0].peak[c]=pz_hdr_max(b[0].peak[c],b[i].peak[c]);
        for (int j=0;j<4096;j++) b[0].bins[j]+=b[i].bins[j];
    }
    bool ok=b[0].ok && pz_hdr_summary(b[0].peak,b[0].bins,pz_linear_light,img->w,img->h,&b[0].light,s);
    av_free(b);
    return ok;
}

// Only for the *output* of the Profile 7/8 compatibility filter. Do not
// read opaque surfaces, apply an IPT transform twice or replace authored SEI.
static bool pz_attach_hdr_plus(struct mp_image *img,struct pz_pool **pool) {
    const struct mp_image_params *p=&img->params;
    enum AVPixelFormat format=imgfmt2pixfmt(img->imgfmt);
    if (!p->no_dovi || img->dovi || img->enhancement_layer ||
        (format!=AV_PIX_FMT_YUV420P10LE && format!=AV_PIX_FMT_P010LE) ||
        p->color.transfer!=PL_COLOR_TRC_PQ || p->color.primaries!=PL_COLOR_PRIM_BT_2020 ||
        p->repr.sys!=PL_COLOR_SYSTEM_BT_2020_NC || p->repr.levels!=PL_COLOR_LEVELS_LIMITED)
        return false;
    for (int i=0;i<img->num_ff_side_data;i++)
        if (img->ff_side_data[i].type==AV_FRAME_DATA_DYNAMIC_HDR_PLUS) return false;
    struct pz_hdr_statistics s;
    if (!pz_measure_picture(img,format==AV_PIX_FMT_P010LE,pool,&s)) return false;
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
