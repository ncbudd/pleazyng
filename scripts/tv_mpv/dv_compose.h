// SPDX-License-Identifier: GPL-3.0-or-later
// Software Profile 7/8 -> limited BT.2020 PQ. The decoder owns both
// references. Carry the residual at floating point up to the final packing.
#pragma once
#include "hdr_transfer.h"
#include <limits.h>
#include <libavutil/dovi_meta.h>
#include <libavutil/buffer.h>
#include <string.h>

struct pz_curve {
    const AVDOVIReshapingCurve *source;
    int low, high;
    int8_t piece[1024];
    float mapped[1024], residual[1024];
};
struct pz_transform {
    struct pz_curve curves[3];
    float nonlinear[9], linear[9], offset[3], unit;
    bool residual;
    int el_x8, el_y8;
};

static inline bool pz_region(size_t n, size_t off, size_t len, size_t align) {
    return off >= sizeof(AVDOVIMetadata) && off <= n && len <= n-off && !(off % align);
}

static inline bool pz_build_transform(struct pz_transform *t, const AVBufferRef *buf, int profile) {
    if (!buf || !buf->data || buf->size < sizeof(AVDOVIMetadata) ||
        (profile != 7 && profile != 8)) return false;
    const AVDOVIMetadata *meta = (const void *)buf->data;
#define PZ_FIELD(off, type) pz_region(buf->size, meta->off, sizeof(type), _Alignof(type))
    if (!PZ_FIELD(header_offset, AVDOVIRpuDataHeader) ||
        !PZ_FIELD(mapping_offset, AVDOVIDataMapping) ||
        !PZ_FIELD(color_offset, AVDOVIColorMetadata)) return false;
#undef PZ_FIELD
    const AVDOVIRpuDataHeader *h = av_dovi_get_header(meta);
    const AVDOVIDataMapping *m = av_dovi_get_mapping(meta);
    const AVDOVIColorMetadata *c = av_dovi_get_color(meta);
    // The matrix path below assumes a PQ opponent signal. Leave
    // incompatible metadata on the original, correctly tagged base.
    if (c->signal_eotf!=UINT16_MAX || c->signal_eotf_param0 || c->signal_eotf_param1 ||
        c->signal_eotf_param2 || c->signal_color_space) return false;
    if (h->bl_bit_depth != 10 || h->coef_log2_denom > 32 ||
        (!h->disable_residual_flag && (profile != 7 || h->el_bit_depth != 10 ||
                                     m->nlq_method_idc != AV_DOVI_NLQ_LINEAR_DZ))) return false;
    const float unit = t->unit = ldexpf(1.f, -h->coef_log2_denom);
    t->residual = false;
    t->el_x8=0; t->el_y8=-2;
    // HPE LMS to BT.2020 RGB after applying the authored linear transform.
    const float hpe[9] = {3.06439677f,-2.16596123f,.10155741f, -.65613131f,1.78556941f,-.12943951f,
                          .01736063f,-.04724453f,1.02988947f};
    for (int i=0;i<9;i++) {
        if (c->ycc_to_rgb_matrix[i].den<=0 || c->rgb_to_lms_matrix[i].den<=0) return false;
        t->nonlinear[i] = av_q2d(c->ycc_to_rgb_matrix[i]);
        if (fabsf(t->nonlinear[i]) > 32 || fabs(av_q2d(c->rgb_to_lms_matrix[i])) > 32) return false;
    }
    for (int i=0;i<9;i++) {
        t->linear[i] = 0;
        for (int k=0;k<3;k++)
            t->linear[i] += hpe[i/3*3+k] * av_q2d(c->rgb_to_lms_matrix[k*3+i%3]);
    }
    for (int i=0;i<3;i++) {
        if (c->ycc_to_rgb_offset[i].den<=0) return false;
        t->offset[i] = av_q2d(c->ycc_to_rgb_offset[i]);
        if (fabsf(t->offset[i])>2) return false;
        struct pz_curve *curve = t->curves+i;
        const AVDOVIReshapingCurve *cv = curve->source = &m->curves[i];
        if (cv->num_pivots<2 || cv->num_pivots>9) return false;
        for (int k=1;k<cv->num_pivots;k++)
            if (cv->pivots[k]<=cv->pivots[k-1] || cv->pivots[k]>1023) return false;
        curve->low=cv->pivots[0];
        curve->high=cv->pivots[cv->num_pivots-1];
        const AVDOVINLQParams *nlq=m->nlq+i;
        if (!h->disable_residual_flag) {
            if (nlq->nlq_offset>1023) return false;
            if (nlq->linear_deadzone_slope || nlq->linear_deadzone_threshold) t->residual=true;
            else if (nlq->nlq_offset || nlq->vdr_in_max != (UINT64_C(1) << h->coef_log2_denom))
                return false;
        }
        int k=0;
        for (int v=0;v<1024;v++) {
            while (k+2<cv->num_pivots && v>=cv->pivots[k+1]) ++k;
            const float x = v/1024.f;
            if (cv->mapping_idc[k]==AV_DOVI_MAPPING_POLYNOMIAL && cv->poly_order[k]<=2) {
                const int64_t *p=cv->poly_coef[k];
                curve->mapped[v]=unit*(p[0]+x*(p[1]+x*(cv->poly_order[k]==2?p[2]:0)));
                curve->piece[v]=-1;
            } else if (cv->mapping_idc[k]==AV_DOVI_MAPPING_MMR &&
                       cv->mmr_order[k]>=1 && cv->mmr_order[k]<=3) {
                curve->mapped[v]=unit*cv->mmr_constant[k];
                curve->piece[v]=k;
            } else return false;
            curve->residual[v]=0;
            if (!h->disable_residual_flag) {
                int r=v-nlq->nlq_offset;
                float mag=(abs(r)-.5f)*nlq->linear_deadzone_slope+nlq->linear_deadzone_threshold;
                if (r) curve->residual[v]=(r<0?-unit:unit)*fminf(mag,nlq->vdr_in_max);
            }
        }
    }
    return true;
}

static inline float pz_map_component(const struct pz_transform *t,int plane,const int *in,int el) {
    const struct pz_curve *c=t->curves+plane;
    const int code=in[plane], k=c->piece[code];
    float v=c->mapped[code];
    if (k>=0) {
        float x=in[0]/1024.f,y=in[1]/1024.f,z=in[2]/1024.f;
        float basis[]={x,y,z,x*y,x*z,y*z,x*y*z};
        for (int j=0;j<c->source->mmr_order[k];j++)
            for (int i=0;i<7;i++) {
                float b=basis[i];
                v+=t->unit*c->source->mmr_coef[k][j][i]*(j==0?b:j==1?b*b:b*b*b);
            }
    }
    v=fminf(c->high/1024.f,fmaxf(c->low/1024.f,v));
    return fminf(1,fmaxf(0,v+c->residual[el]))-t->offset[plane];
}

// Half-size luma is co-sited horizontally and centred vertically, as
// in the pinned libplacebo sample_el. Chroma has its own grid in each
// layer. Keep offsets in eighths of an EL sample, then round once.
static inline int pz_el(const struct pz_planes *el,int c,int x,int y,bool half,const struct pz_transform *t) {
    if (!el) return 0;
    if (!half) return (int)pz_sample(el,c,x,y)&1023;
    int i=x/2,j=y/2,dx=4*(x&1)+(c?t->el_x8:0),dy=4*(y&1)+(c?t->el_y8:-2);
    int a=i+(dx<0?-1:1),b=j+(dy<0?-1:1);
    if (a<0 || a>=el->w>>!!c) a=i;
    if (b<0 || b>=el->h>>!!c) b=j;
    dx=abs(dx); dy=abs(dy);
    int top=(8-dx)*pz_sample(el,c,i,j)+dx*pz_sample(el,c,a,j);
    int bottom=(8-dx)*pz_sample(el,c,i,b)+dx*pz_sample(el,c,a,b);
    return (((8-dy)*top+dy*bottom+32)>>6)&1023;
}
static inline float pz_dot(const float *m,float x,float y,float z) {
    return m[0]*x+m[1]*y+m[2]*z;
}
static inline float pz_dv_pq(float light) {
    return pz_tables.pq_full[pz_index(sqrtf(fmaxf(0,light)*.0001f))];
}
struct pz_band {
    const struct pz_planes *bl,*el;
    const struct pz_transform *t;
    uint8_t **dst;
    const ptrdiff_t *pitch;
    int first,last;
};

static void *pz_reconstruct_rows(void *opaque) {
    const struct pz_band *job=opaque;
    const struct pz_transform *t=job->t;
    const struct pz_planes *bl=job->bl,*el=job->el;
    bool half=el && el->w!=bl->w;
    for (int y=job->first;y<job->last;y+=2) {
        uint16_t *row[3];
        for (int c=0;c<3;c++) row[c]=(void *)(job->dst[c]+(y>>!!c)*job->pitch[c]);
        for (int x=0;x<bl->w;x+=2) {
            int cb=pz_sample(bl,1,x/2,y/2),cr=pz_sample(bl,2,x/2,y/2);
            int u=pz_el(el,1,x/2,y/2,half,t),v=pz_el(el,2,x/2,y/2,half,t);
            float blue=0,red=0;
            for (int k=0;k<4;k++) {
                int i=x+(k&1),j=y+k/2;
                int in[3]={(int)pz_sample(bl,0,i,j),cb,cr};
                for (int c=0;c<3;c++) {
                    if (in[c]<t->curves[c].low) in[c]=t->curves[c].low;
                    if (in[c]>t->curves[c].high) in[c]=t->curves[c].high;
                }
                float a=pz_map_component(t,0,in,pz_el(el,0,i,j,half,t));
                float b=pz_map_component(t,1,in,u),d=pz_map_component(t,2,in,v);
                float l=pz_tables.nits[pz_index(pz_dot(t->nonlinear,a,b,d))];
                float m=pz_tables.nits[pz_index(pz_dot(t->nonlinear+3,a,b,d))];
                float s=pz_tables.nits[pz_index(pz_dot(t->nonlinear+6,a,b,d))];
                struct pz_rgb rgb={pz_dv_pq(pz_dot(t->linear,l,m,s)),pz_dv_pq(pz_dot(t->linear+3,l,m,s)),
                                   pz_dv_pq(pz_dot(t->linear+6,l,m,s))};
                float lum=pz_y2020(rgb);
                uint16_t *line=(void *)((uint8_t *)row[0]+(k/2)*job->pitch[0]);
                line[i]=(uint16_t)(64.5f+876*lum);
                blue+=rgb.b-lum;
                red+=rgb.r-lum;
            }
            row[1][x/2]=(uint16_t)(512.5f+224*blue/1.8814f);
            row[2][x/2]=(uint16_t)(512.5f+224*red/1.4746f);
        }
    }
    return NULL;
}

#include "dv_opencl.h"

static inline bool pz_compose(struct pz_gpu **gpu,const struct pz_transform *t,const struct pz_planes *bl,
                              const struct pz_planes *el,uint8_t **dst,const ptrdiff_t *pitch) {
    if (!pz_valid_planes(bl) || ((bl->w|bl->h)&1) || !dst || !pitch) return false;
    if (!t->residual) el=NULL;
    if (t->residual && (!pz_valid_planes(el) || ((el->w|el->h)&1) ||
        !((bl->w==el->w && bl->h==el->h) || (bl->w==2*el->w && bl->h==2*el->h)))) return false;
    struct pz_planes output={{dst[0],dst[1],dst[2]}, {pitch[0],pitch[1],pitch[2]}, bl->w,bl->h};
    if (!pz_valid_planes(&output)) return false;
    pthread_once(&pz_initialized,pz_init_transfer);
    if (pz_try_gpu(gpu,t,bl,el,dst,pitch)) return true;
    enum { N=4 };
    pthread_t workers[N];
    struct pz_band bands[N];
    bool launched[N]={false};
    int count=bl->h>=256?N:1;
    for (int i=0;i<count;i++) {
        bands[i]=(struct pz_band){bl,el,t,dst,pitch,2*(bl->h/2*i/count),2*(bl->h/2*(i+1)/count)};
        if (i+1==count || pthread_create(workers+i,NULL,pz_reconstruct_rows,bands+i))
            pz_reconstruct_rows(bands+i);
        else launched[i]=true;
    }
    for (int i=0;i<count;i++) if (launched[i]) pthread_join(workers[i],NULL);
    return true;
}
