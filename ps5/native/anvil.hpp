// SPDX-License-Identifier: GPL-3.0-or-later
// Packed ANVIL-S inference. Only the qualified graph is compiled into the app.
// Model data is read once per decoder. All feature buffers have zero halos.
#pragma once
#include <libavutil/cpu.h>
#include <libavutil/mem.h>
#include <libavutil/time.h>
#include <immintrin.h>
#include <stdio.h>
#include <math.h>
#include <stdint.h>

typedef struct AVSliceThread AVSliceThread;
extern int avpriv_slicethread_create(AVSliceThread **,void *,void (*)(void *,int,int,int,int),void (*)(void *),int);
extern void avpriv_slicethread_free(AVSliceThread **);
extern void avpriv_slicethread_execute(AVSliceThread *,int,int);

typedef struct {int src,skip,dst,relu,w,h,ic,oc,k,stride,weights;} plz_layer;
#include "anvil_graph.hpp"
typedef struct {
    float *model,*arena;
    const plz_layer *layer;
    AVSliceThread *pool;
    int initialized,cooldown;
} plz_anvil;
static void plz_anvil_free(plz_anvil *a){
    if(a->pool)avpriv_slicethread_free(&a->pool);
    av_free(a->arena);av_free(a->model);*a=(plz_anvil){0};
}

// Each worker owns complete rows and accumulates four spatial positions
// by sixteen output channels. For a transpose convolution each subpixel
// selects its own 1x1 kernel, since stride and kernel size are both two.
__attribute__((target("avx2,fma")))
static void plz_anvil_rows(void *arg,int job,int thread,int jobs,int threads){
    (void)thread;(void)threads;
    plz_anvil *a=arg;
    const plz_layer *l=a->layer;
    int w=l->w,ic=l->ic,oc=l->oc,up=l->k==2;
    int inPitch=((up?w/2:w*l->stride)+2)*ic;
    int outPitch=(w+2)*oc;
    const float *bias=a->model+l->weights,*filter=bias+oc;
    const float *src=a->arena+l->src;
    for(int y=l->h*job/jobs;y<l->h*(job+1)/jobs;y++){
        int out=(y+1)*outPitch+oc;
        float *dst=a->arena+l->dst+out;
        if(l->k==1){
            const float *in=src+(y+1)*inPitch+ic;
            for(int x=0;x<w;x++,in+=ic){
                for(int c=0;c<3;c++){
                    float v=bias[c];
                    for(int i=0;i<ic;i++)v+=in[i]*filter[3*i+c];
                    dst[x*3+c]=v;
                }
            }
            continue;
        }
        const int pitch=up?ic:ic*l->stride,cols=up?w/2:w;
        for(int parity=0;parity<=up;parity++){
            const int lane=up?((y&1)*2+parity):0;
            const float *in=src+(up?(y/2+1)*inPitch+ic:y*l->stride*inPitch);
            for(int c=0;c<oc;c+=16){
                const float *base=filter+(c*l->k*l->k+lane*16)*ic;
                for(int x=0;x<cols;x+=4){
                    int n=cols-x<4?cols-x:4;
                    __m256 lo0=_mm256_loadu_ps(bias+c),hi0=_mm256_loadu_ps(bias+c+8);
                    __m256 lo1=lo0,hi1=hi0,lo2=lo0,hi2=hi0,lo3=lo0,hi3=hi0;
                    const float *k=base;
                    for(int j=0;j<(up?1:3);j++){
                        const float *p0=in+j*inPitch+x*pitch;
                        const float *p1=n>1?p0+pitch:p0,*p2=n>2?p1+pitch:p0,*p3=n>3?p2+pitch:p0;
                        for(int i=0;i<(up?ic:ic*3);i++,k+=16){
                            __m256 f=_mm256_loadu_ps(k),g=_mm256_loadu_ps(k+8);
                            #define PLZ_MAC(N) do { \
                                __m256 z=_mm256_broadcast_ss(p##N+i); \
                                lo##N=_mm256_fmadd_ps(z,f,lo##N);hi##N=_mm256_fmadd_ps(z,g,hi##N); \
                            } while(0)
                            PLZ_MAC(0);PLZ_MAC(1);PLZ_MAC(2);PLZ_MAC(3);
                            #undef PLZ_MAC
                        }
                    }
                    __m256 values[]={lo0,hi0,lo1,hi1,lo2,hi2,lo3,hi3};
                    for(int at=0;at<n;at++){
                        int off=((x+at)*(up+1)+parity)*oc+c;
                        for(int half=0;half<2;half++){
                            __m256 v=values[at*2+half];
                            int d=off+half*8;
                            if(l->skip>=0)v=_mm256_add_ps(v,_mm256_loadu_ps(a->arena+l->skip+out+d));
                            if(l->relu)v=_mm256_max_ps(v,_mm256_setzero_ps());
                            _mm256_storeu_ps(dst+d,v);
                        }
                    }
                }
            }
        }
    }
}
static int plz_anvil_open(plz_anvil *a,const char *path){
    if(a->initialized)return a->arena!=NULL;
    a->initialized=1;
    int required=AV_CPU_FLAG_AVX2|AV_CPU_FLAG_FMA3;
    if((av_get_cpu_flags()&required)!=required)return 0;
    FILE *f=fopen(path,"rb");
    if(!f)return 0;
    float *model=av_malloc(ANVIL_FLOATS*sizeof(float));
    int ok=model && fread(model,sizeof(float),ANVIL_FLOATS,f)==ANVIL_FLOATS && fgetc(f)==EOF && !ferror(f);
    fclose(f);
    if(!ok){av_free(model);return 0;}
    if(!(a->arena=av_mallocz(ANVIL_ARENA*sizeof(float)))){av_free(model);return 0;}
    a->model=model;
    avpriv_slicethread_create(&a->pool,a,plz_anvil_rows,NULL,4);
    return 1;
}
static void plz_anvil_run(plz_anvil *a){
    for(unsigned i=0;i<sizeof(plz_graph)/sizeof(*plz_graph);i++){
        a->layer=&plz_graph[i];
        if(a->pool && a->layer->h>=8)avpriv_slicethread_execute(a->pool,4,0);
        else plz_anvil_rows(a,0,0,1,1);
    }
}
