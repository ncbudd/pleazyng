// SPDX-License-Identifier: GPL-3.0-or-later
static const char *model_path;
#define PLZ_ANVIL_PATH model_path
#include "../native/motion.hpp"
#include <assert.h>
#include <string.h>

static int pattern(int x,int y){
    return ((x*117+y*79+x*y*13)^(x*x+5*y))&255;
}

static AVFrame *picture(int offset){
    AVFrame *f=av_frame_alloc();
    f->format=AV_PIX_FMT_YUV420P;f->width=102;f->height=94;
    assert(av_frame_get_buffer(f,32)>=0);
    for(int c=0;c<3;c++)for(int y=0;y<(f->height>>!!c);y++)
        for(int x=0;x<(f->width>>!!c);x++)
            f->data[c][y*f->linesize[c]+x]=offset<0?0:c?128:pattern(x+offset,y);
    return f;
}
int main(int argc,char **argv){
    assert(argc==2);
    model_path=argv[1];
    AVFrame *a=picture(4),*b=picture(0),*cut=picture(-1);
    plz_motion m={0};
    assert(!plz_interpolate(&m,a,0) && !m.previous);
    m.enabled=1;
    assert(!plz_interpolate(&m,a,0));
    assert(plz_interpolate(&m,b,41666));
    assert(m.middle->pts==20833);
    int requires=AV_CPU_FLAG_AVX2|AV_CPU_FLAG_FMA3;
    assert(m.anvil_used==((av_get_cpu_flags()&requires)==requires));
    int warp=0,still=0;
    for(int y=16;y<80;y++)for(int x=16;x<80;x++){
        int truth=pattern(x+2,y);
        warp+=abs(m.middle->data[0][y*m.middle->linesize[0]+x]-truth);
        still+=abs((pattern(x+4,y)+pattern(x,y))/2-truth);
    }
    assert(warp*2<still);
    assert(!plz_interpolate(&m,cut,83332));
    assert(!plz_interpolate(&m,b,100000));
    assert(!plz_interpolate(&m,b,3000000));
    assert(!plz_interpolate(&m,b,AV_NOPTS_VALUE) && !m.previous);
    plz_motion_reset(&m);
    assert(!m.refine && !m.anvil_used);
    model_path="/dev/null";
    assert(!plz_interpolate(&m,a,0));
    assert(plz_interpolate(&m,b,41666) && !m.anvil_used);
    plz_motion_reset(&m);
    av_frame_free(&a);av_frame_free(&b);av_frame_free(&cut);
}
