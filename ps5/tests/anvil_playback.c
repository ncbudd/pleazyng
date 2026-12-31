// SPDX-License-Identifier: GPL-3.0-or-later
static const char *path;
#define PLZ_ANVIL_PATH path
#define PLZ_ANVIL_M_PATH path
#define PLZ_ANVIL_L_PATH path
#include "../native/motion.hpp"
#include <assert.h>
#include "anvil_uhd.h"

int check_anvil_feature_output(const plz_spec *spec,const char *model,int width,int height,
                               const float *input,const float *gpu){
    plz_anvil cpu={0};
    if(!plz_anvil_open(&cpu,spec,model) || !plz_anvil_size(&cpu,width,height)){
        plz_anvil_free(&cpu);
        return 0;
    }
    int ok=1;
    for(int batch=1;batch<=cpu.steps;batch++){
        const int *begin=cpu.stop[batch-1],*end=cpu.stop[batch];
        for(int y=begin[0];y<end[0];y++){
            float *row=plz_anvil_write_row(&cpu,0,y,6)+6;
            memcpy(row,input+(size_t)y*width*6,(size_t)width*6*sizeof(float));
        }
        if(!plz_anvil_run(&cpu,batch,0)){ok=0;break;}
        for(int y=begin[cpu.output];ok && y<end[cpu.output];y++)
            for(int x=0;x<width;x++)for(int c=0;c<3;c++){
                float expected=plz_anvil_row(&cpu,cpu.output,y)[(x+1)*3+c];
                float actual=gpu[plz_rgb_index(width,x,y,c)];
                if(!isfinite(actual) || fabsf(actual-expected)>0.0002f){
                    fprintf(stderr,"CPU/GPU feature mismatch at %d,%d,%d: %.8f expected %.8f\n",
                            x,y,c,actual,expected);
                    ok=0;
                }
            }
        }
    plz_anvil_free(&cpu);
    return ok;
}

// Compare every reconstructed YUV sample after alignment, padding, graph
// execution, residual conversion, chroma subsampling and clipping.
void check_playback(plz_compute *compute,const char *model){
    path=model;
    // All widths share the same padded 112x96 tensor. Exercise the SSE
    // tail, AVX2 with reflected edges, and a complete AVX2 tile.
    const int widths[]={102,104,112,112};
    for(int i=0;i<4;i++)for(int ten=0;ten<=1;ten++)
    for(int variant=0;variant<(i==3?4:1);variant++){
        int hd=ten^(variant&1),full=ten^(variant>>1);
        const int width=widths[i];
        plz_motion cpu={.enabled=1,.quality=compute->quality};
        plz_motion gpu={.enabled=1,.quality=compute->quality,.compute=compute};
        for(int k=0;k<2;k++){
            AVFrame *f=av_frame_alloc();
            f->format=ten?AV_PIX_FMT_YUV420P10LE:AV_PIX_FMT_YUV420P;
            f->width=width;f->height=i==3?96:94;
            f->colorspace=hd?AVCOL_SPC_BT709:AVCOL_SPC_SMPTE170M;
            f->color_range=full?AVCOL_RANGE_JPEG:AVCOL_RANGE_MPEG;
            assert(av_frame_get_buffer(f,32)>=0);
            for(int c=0;c<3;c++)for(int y=0;y<(f->height>>!!c);y++)
                for(int x=0;x<(f->width>>!!c);x++){
                    uint8_t *line=f->data[c]+y*f->linesize[c];
                    int v=(x+((4-4*k)>>!!c))*17+y*19+c*87;
                    if(ten)((uint16_t*)line)[x]=(v*4+3)&1023;
                    else line[x]=v&255;
                }
            assert(plz_interpolate(&cpu,f,k*41666,0)==k);
            assert(plz_interpolate(&gpu,f,k*41666,0)==k);
            av_frame_free(&f);
        }
        if(compute->accepts_yuv && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2))
            assert(compute->pair_format==(i==3?
                (hd?PLZ_PAIR_709:PLZ_PAIR_601)|(full?PLZ_FULL:0)|(ten?PLZ_TEN:0):PLZ_PAIR_RGB));
        if(compute->accepts_delta && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2))
            assert(compute->delta_flags==(i==3?PLZ_DELTA:0));
        assert(cpu.anvil_used && gpu.anvil_used && !gpu.refine->net.model);
        for(int c=0;c<3;c++)for(int y=0;y<(cpu.middle->height>>!!c);y++){
            const uint8_t *a=cpu.middle->data[c]+y*cpu.middle->linesize[c];
            const uint8_t *b=gpu.middle->data[c]+y*gpu.middle->linesize[c];
            for(int x=0;x<(width>>!!c);x++){
                int delta=ten?((const uint16_t*)a)[x]-((const uint16_t*)b)[x]:a[x]-b[x];
                assert(abs(delta)<=1);
            }
        }
        plz_motion_reset(&cpu);
        plz_motion_reset(&gpu);
    }
    puts("ANVIL GPU and CPU playback agree within one code value at 8 and 10 bits");
}


void measure_playback(plz_compute *compute,int count,int64_t *times){
    plz_motion m={.enabled=1,.quality=compute->quality,.compute=compute};
    AVFrame *f[2];
    init_uhd_pair(f);
    AVFrame *expected=NULL,*previous=NULL;
    if(compute->accepts_yuv && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2)){
        plz_motion rgb={.enabled=1,.quality=compute->quality,.compute=compute};
        compute->accepts_yuv=0;
        assert(!plz_interpolate(&rgb,f[0],0,0));
        assert(plz_interpolate(&rgb,f[1],1000000/24,0) && rgb.anvil_gpu);
        assert(compute->pair_format==PLZ_PAIR_RGB && !compute->delta_flags);
        float *reference=av_memdup(compute->output,compute->output_bytes);
        assert(reference);
        expected=av_frame_clone(rgb.middle);
        assert(expected);
        plz_motion_reset(&rgb);
        compute->accepts_yuv=1;
        plz_motion compact={.enabled=1,.quality=compute->quality,.compute=compute};
        int delta=compute->accepts_delta;
        compute->accepts_delta=0;
        assert(!plz_interpolate(&compact,f[0],0,0));
        assert(plz_interpolate(&compact,f[1],1000000/24,0) && compact.anvil_gpu);
        assert(compute->pair_format==(PLZ_PAIR_709|PLZ_TEN) && !compute->delta_flags);
        for(size_t j=0;j<compute->output_bytes/sizeof(float);j++)
            assert(fabsf(compute->output[j]-reference[j])<=0.0002f);
        av_freep(&reference);
        printf("4K compact pair agrees with RGB input across all %zu output values\n",
               compute->output_bytes/sizeof(float));
        previous=av_frame_clone(compact.middle);
        assert(previous);
        plz_motion_reset(&compact);
        compute->accepts_delta=delta;
    }
    assert(!plz_interpolate(&m,f[0],0,0));
    for(int i=1;i<=count+1;i++){
        // Disable deadline backoff to measure every complete GPU midpoint.
        int64_t start=av_gettime_relative();
        int ok=plz_interpolate(&m,f[i%2],(int64_t)i*1000000/24,0);
        int64_t elapsed=av_gettime_relative()-start;
        assert(ok && m.anvil_used && m.anvil_gpu && m.anvil_factor==1 && !m.anvil_skipped);
        if(i==1 && expected){
            assert(compute->delta_flags==PLZ_DELTA);
            int changed=0,changed_output=0;
            for(int c=0;c<3;c++)for(int y=0;y<(2160>>!!c);y++){
                const uint16_t *a=(const uint16_t *)(expected->data[c]+y*expected->linesize[c]);
                const uint16_t *old=(const uint16_t *)(previous->data[c]+y*previous->linesize[c]);
                const uint16_t *b=(const uint16_t *)(m.middle->data[c]+y*m.middle->linesize[c]);
                for(int x=0;x<(3840>>!!c);x++){
                    assert(abs(a[x]-b[x])<=1);
                    assert(abs(old[x]-b[x])<=1);
                    changed+=a[x]!=b[x];
                    changed_output+=old[x]!=b[x];
                }
            }
            printf("4K packed output: %d of 12441600 samples differ by one code\n",changed);
            printf("4K output conversion alone: %d of 12441600 samples differ by one code\n",changed_output);
            av_frame_free(&previous);
            av_frame_free(&expected);
        }
        if(i>1)times[i-2]=elapsed;
    }
    plz_motion_reset(&m);
    av_frame_free(&f[0]);
    av_frame_free(&f[1]);
}
