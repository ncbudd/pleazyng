// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "opencl_blend.h"
#include "dv_kernel.h"

enum { PZ_DV_STRIDE=3264, PZ_LIGHT=32+3*PZ_DV_STRIDE, PZ_FLOATS=PZ_LIGHT+2*(PZ_STEPS+1) };
struct pz_gpu {
    TvBlend cl;
    void *parameters;
    float data[PZ_FLOATS];
    int frames;
};
static void pz_gpu_close(struct pz_gpu *gpu) {
    if (gpu->parameters) gpu->cl.release_buffer(gpu->parameters);
    gpu->parameters=NULL;
    tv_blend_close(&gpu->cl);
}
static void pz_gpu_destroy(struct pz_gpu **gpu) {
    if (!*gpu) return;
    pz_gpu_close(*gpu);
    free(*gpu);
    *gpu=NULL;
}

static void pz_pack(float *out,const struct pz_transform *t) {
    memcpy(out,t->nonlinear,sizeof(t->nonlinear));
    memcpy(out+9,t->linear,sizeof(t->linear));
    memcpy(out+18,t->offset,sizeof(t->offset));
    out[27]=t->el_x8; out[28]=t->el_y8;
    for(int i=0;i<3;i++) {
        const struct pz_curve *c=t->curves+i;
        out[21+i]=c->low; out[24+i]=c->high;
        float *lut=out+32+PZ_DV_STRIDE*i;
        memcpy(lut,c->mapped,sizeof(c->mapped));
        memcpy(lut+1024,c->residual,sizeof(c->residual));
        for(int j=0;j<1024;j++) lut[2048+j]=c->piece[j];
        const AVDOVIReshapingCurve *cv=c->source;
        for(int p=0;p<cv->num_pivots-1;p++) {
            if (cv->mapping_idc[p]!=AV_DOVI_MAPPING_MMR) continue;
            for(int k=0;k<3;k++) for(int j=0;j<7;j++)
                lut[3072+p*21+k*7+j]=k<cv->mmr_order[p]?t->unit*cv->mmr_coef[p][k][j]:0;
        }
    }
    memcpy(out+PZ_LIGHT,pz_tables.nits,sizeof(pz_tables.nits));
    memcpy(out+PZ_LIGHT+PZ_STEPS+1,pz_tables.pq_full,sizeof(pz_tables.pq_full));
}

static bool pz_gpu_run(struct pz_gpu *g,const struct pz_transform *t,const struct pz_planes *bl,
                       const struct pz_planes *el,uint8_t **dst,const ptrdiff_t *pitch) {
    TvBlend *b=&g->cl;
    const int scale=el?(el->w==bl->w?1:2):0;
    const size_t bytes=(size_t)bl->w*bl->h*3;
    const size_t grid[]={bl->w/2,bl->h/2};
    if (bytes>b->capacity) {
        for (int i=0;i<3;i++) {
            if (b->buffers[i]) b->release_buffer(b->buffers[i]);
            b->buffers[i]=b->create_buffer(b->context,1,bytes,NULL,NULL);
            if (!b->buffers[i] || b->set_arg(b->kernel,i,sizeof(void*),&b->buffers[i])) return false;
        }
        b->capacity=bytes;
    }
    if (!g->parameters) {
        g->parameters=b->create_buffer(b->context,4,sizeof(g->data),NULL,NULL);
        if (!g->parameters || b->set_arg(b->kernel,3,sizeof(void*),&g->parameters)) return false;
    }
    const size_t origin[3]={0}, params[3]={sizeof(g->data),1,1};
    pz_pack(g->data,t);
    g->data[29]=bl->p010;
    g->data[30]=el && el->p010;
    if (b->set_arg(b->kernel,4,sizeof(scale),&scale) ||
        b->write_rect(b->queue,g->parameters,0,origin,origin,params,0,0,0,0,g->data,0,NULL,NULL))
        return false;
    for (int i=0;i<(el?2:1);i++) {
        const struct pz_planes *p=i?el:bl;
        for (int c=0;c<(p->p010?2:3);c++) {
            size_t offset[]={0,c==0?0:p->p010?p->h:c==1?2*p->h:5*p->h/2,0};
            size_t size[]={c && !p->p010?p->w:2*p->w,p->h>>!!c,1};
            if (p->stride[c]<=0 || b->write_rect(b->queue,b->buffers[i],0,offset,origin,size,
                size[0],0,p->stride[c],0,p->data[c],0,NULL,NULL)) return false;
        }
    }
    if (b->enqueue(b->queue,b->kernel,2,NULL,grid,NULL,0,NULL,NULL)) return false;
    for (int c=0;c<3;c++) {
        size_t offset[]={0,c==0?0:c==1?2*bl->h:5*bl->h/2,0};
        size_t size[]={c?bl->w:2*bl->w,bl->h>>!!c,1};
        // The final blocking read also completes all queued writes.
        if (pitch[c]<=0 || b->read_rect(b->queue,b->buffers[2],c==2,offset,origin,size,
            size[0],0,pitch[c],0,dst[c],0,NULL,NULL)) return false;
    }
    if (g->frames<INT_MAX) ++g->frames;
    return true;
}

static bool pz_try_gpu(struct pz_gpu **owner,const struct pz_transform *t,const struct pz_planes *bl,
                       const struct pz_planes *el,uint8_t **dst,const ptrdiff_t *pitch) {
    if (!owner) return false;
    if (!*owner) *owner=calloc(1,sizeof(**owner));
    struct pz_gpu *g=*owner;
    if (!g) return false;
    const TvKernel kernel={pz_kernel,"dv_compose"};
    while (g->cl.kernel || (!g->cl.attempted && tv_kernel_open(&g->cl,kernel))) {
        if (pz_gpu_run(g,t,bl,el,dst,pitch)) return true;
        // Synchronize even a partial read before the CPU overwrites dst.
        unsigned next=g->cl.next_device;
        pz_gpu_close(g);
        g->cl.next_device=next;
        g->cl.attempted=0;
    }
    return false;
}
