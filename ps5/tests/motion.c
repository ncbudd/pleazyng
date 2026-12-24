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
    // Every confidence value, including exact endpoints and half-way
    // rounding, must match the unvectorized 10-bit formula.
    for(unsigned w=0;w<=256;w++)for(unsigned base=0;base<2047;base+=8){
        uint16_t a[8],b[8],out[8];
        for(unsigned i=0;i<8;i++){
            a[i]=(base+i)%2047;b[i]=(2046-((base+i)*317)%2047);
        }
        __m128i mixed=plz_blend8(_mm_loadu_si128((const __m128i*)a),_mm_loadu_si128((const __m128i*)b),w);
        _mm_storeu_si128((__m128i*)out,mixed);
        for(unsigned i=0;i<8;i++)assert(out[i]==(a[i]*(256-w)+b[i]*w+256)/512);
    }
    model_path=argv[1];
    AVFrame *a=picture(4),*b=picture(0),*cut=picture(-1);
    plz_motion m={0};
    assert(!plz_interpolate(&m,a,0,0) && !m.previous);
    m.enabled=1;m.quality=1;
    assert(!plz_interpolate(&m,a,0,0));
    assert(plz_interpolate(&m,b,41666,0));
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
    if(m.anvil_used){
        // Compare every output sample across threaded and serial row phases,
        // including padding, a partial strip and subsampled planes.
        AVFrame *reference=av_frame_clone(m.middle);assert(reference);
        if(m.refine->net.pool)avpriv_slicethread_free(&m.refine->net.pool);
        av_frame_free(&m.previous);av_frame_free(&m.middle);
        assert(!plz_interpolate(&m,a,0,0));
        assert(plz_interpolate(&m,b,41666,0) && m.anvil_used);
        for(int c=0;c<3;c++)for(int y=0;y<(b->height>>!!c);y++)
            assert(!memcmp(m.middle->data[c]+y*m.middle->linesize[c],
                           reference->data[c]+y*reference->linesize[c],b->width>>!!c));
        av_frame_free(&reference);
    }
    assert(!plz_interpolate(&m,cut,83332,0));
    assert(!plz_interpolate(&m,b,100000,0));
    assert(!plz_interpolate(&m,b,3000000,0));
    assert(!plz_interpolate(&m,b,AV_NOPTS_VALUE,0) && !m.previous);
    plz_motion_reset(&m);
    assert(!m.refine && !m.anvil_used);
    plz_motion base={.enabled=1};
    assert(!plz_interpolate(&base,a,0,0));
    assert(!plz_interpolate(&m,a,0,0));
    assert(plz_interpolate(&base,b,41666,0));
    assert(plz_interpolate(&m,b,41666,av_gettime_relative()-100000));
    assert(!m.anvil_used && m.anvil_deadline && m.anvil_cooldown==24);
    for(int c=0;c<3;c++)for(int y=0;y<(b->height>>!!c);y++)
        assert(!memcmp(m.middle->data[c]+y*m.middle->linesize[c],
                       base.middle->data[c]+y*base.middle->linesize[c],b->width>>!!c));
    assert(plz_interpolate(&m,a,83332,0));
    assert(!m.anvil_used && !m.anvil_deadline && m.anvil_cooldown==23);
    plz_motion_reset(&base);
    plz_motion_reset(&m);
    model_path="/dev/null";
    assert(!plz_interpolate(&m,a,0,0));
    assert(plz_interpolate(&m,b,41666,0) && !m.anvil_used);
    plz_motion_reset(&m);
    av_frame_free(&a);av_frame_free(&b);av_frame_free(&cut);
}
