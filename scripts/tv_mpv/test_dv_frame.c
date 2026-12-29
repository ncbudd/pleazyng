// SPDX-License-Identifier: GPL-3.0-or-later
// Host harness for the actual pinned mpv image ABI and FFmpeg metadata.
#include <assert.h>
#include <stdio.h>
#include <time.h>
#include "player/dv_frame.h"
// The rest of this image harness uses libc rather than mpv's talloc arena.
#undef MP_TARRAY_APPEND
#define MP_TARRAY_APPEND(ctx,p,n,value) do { \
    (p)=realloc((p),((n)+1)*sizeof(*(p))); assert(p); (p)[(n)++]=(value); \
} while(0)
#include "player/hdr10plus_frame.h"

static int allocations;
static struct pz_pool *workers;
int pixfmt2imgfmt(enum AVPixelFormat fmt) { return fmt==AV_PIX_FMT_YUV420P10LE?1:0; }
enum AVPixelFormat imgfmt2pixfmt(int fmt) { return fmt==1?AV_PIX_FMT_YUV420P10LE:fmt==2?AV_PIX_FMT_P010LE:AV_PIX_FMT_NONE; }
struct mp_image *mp_image_alloc(int fmt,int w,int h) {
    struct mp_image *p=calloc(1,sizeof(*p));
    assert(p);
    p->imgfmt=fmt;
    p->w=w; p->h=h;
    p->pts=5;
    for (int i=0;i<3;i++) {
        p->stride[i]=(i?w:w*2)+8;
        p->planes[i]=calloc(h>>!!i,p->stride[i]);
        assert(p->planes[i]);
    }
    ++allocations;
    return p;
}
void mp_image_copy_attributes(struct mp_image *dst,struct mp_image *src) {
    dst->pts=src->pts;
    dst->params=src->params;
    dst->num_ff_side_data=src->num_ff_side_data;
    dst->ff_side_data=calloc(src->num_ff_side_data,sizeof(struct mp_ff_side_data));
    for (int i=0;i<src->num_ff_side_data;i++) {
        dst->ff_side_data[i]=src->ff_side_data[i];
        dst->ff_side_data[i].buf=av_buffer_ref(src->ff_side_data[i].buf);
    }
}
void mp_image_unrefp(struct mp_image **ptr) {
    struct mp_image *p=*ptr;
    if (!p) return;
    mp_image_unrefp(&p->enhancement_layer);
    for (int i=0;i<3;i++) free(p->planes[i]);
    for (int i=0;i<p->num_ff_side_data;i++) av_buffer_unref(&p->ff_side_data[i].buf);
    free(p->ff_side_data);
    free(p);
    *ptr=NULL;
    --allocations;
}
void mp_image_params_restore_dovi_mapping(struct mp_image_params *p) {
    p->repr.sys=p->sys_orig;
    p->color.transfer=p->transfer_orig;
}
static void attach(struct mp_image *img,AVBufferRef *meta) {
    img->ff_side_data=calloc(2,sizeof(struct mp_ff_side_data));
    img->ff_side_data[0]=(struct mp_ff_side_data){AV_FRAME_DATA_DOVI_METADATA,av_buffer_ref(meta)};
    img->ff_side_data[1]=(struct mp_ff_side_data){AV_FRAME_DATA_DYNAMIC_HDR_PLUS,av_buffer_alloc(8)};
    img->num_ff_side_data=2;
}
static struct mp_image *solid(int w,int h,int level) {
    struct mp_image *p=mp_image_alloc(1,w,h);
    for (int c=0;c<3;c++) for (int y=0;y<h>>!!c;y++) {
        uint16_t *row=(void *)(p->planes[c]+y*p->stride[c]);
        for (int x=0;x<w>>!!c;x++) row[x]=level;
    }
    return p;
}
static void check_metadata(struct mp_image *pic) {
    assert(pz_attach_hdr_plus(pic,&workers));
    assert(!pz_attach_hdr_plus(pic,&workers));
    assert(pic->num_ff_side_data==1);
    const struct mp_ff_side_data *sd=pic->ff_side_data;
    assert(sd->type==AV_FRAME_DATA_DYNAMIC_HDR_PLUS);
    const AVDynamicHDRPlus *hdr=(const void *)sd->buf->data;
    uint8_t *t35=NULL;
    size_t bytes=0;
    assert(!av_dynamic_hdr_plus_to_t35(hdr,&t35,&bytes) && bytes>0);
    AVDynamicHDRPlus *read=av_dynamic_hdr_plus_alloc(NULL);
    assert(read && !av_dynamic_hdr_plus_from_t35(read,t35,bytes));
    assert(read->num_windows==1 && read->application_version==1);
    assert(read->params[0].num_distribution_maxrgb_percentiles==9);
    assert(read->params[0].average_maxrgb.num>0);
    for(int i=0;i<3;i++) {
        float light=av_q2d(read->params[0].maxscl[i])*10000;
        assert(fabsf(pic->params.color.hdr.scene_max[i]-light)<.01f);
    }
    av_free(read);
    av_free(t35);
}

static void pack_image(struct mp_image *pic) {
    int stride=pic->w*2+8;
    uint16_t *uv=calloc(pic->h/2,stride);
    assert(uv);
    for (int c=0;c<3;c++) for (int y=0;y<pic->h>>!!c;y++) {
        uint16_t *row=(void *)(pic->planes[c]+y*pic->stride[c]);
        for (int x=0;x<pic->w>>!!c;x++) {
            if (!c) row[x]<<=6;
            else uv[y*(stride/2)+2*x+c-1]=row[x]<<6;
        }
    }
    free(pic->planes[1]);
    free(pic->planes[2]);
    pic->stride[1]=stride;
    pic->planes[1]=(void *)uv;
    pic->planes[2]=NULL;
    pic->imgfmt=2;
}

// Compare padded, non-uniform frames against the independent CPU loop.
static void compare_paths(struct pz_gpu **gpu,AVBufferRef *buf,int scale,int packing) {
    int w=96,h=64;
    struct mp_image *ref=solid(w,h,0),*actual=solid(w,h,0);
    if(scale) {
        ref->enhancement_layer=solid(w/scale,h/scale,0);
        actual->enhancement_layer=solid(w/scale,h/scale,0);
        ref->params.chroma_location=actual->params.chroma_location=PL_CHROMA_TOP_LEFT;
        ref->enhancement_layer->params.chroma_location=PL_CHROMA_BOTTOM_CENTER;
        actual->enhancement_layer->params.chroma_location=PL_CHROMA_BOTTOM_CENTER;
    }
    for(int layer=0;layer<=(scale!=0);layer++) {
        struct mp_image *a=layer?ref->enhancement_layer:ref,*b=layer?actual->enhancement_layer:actual;
        for(int c=0;c<3;c++) for(int y=0;y<a->h>>!!c;y++) {
            uint16_t *r=(void *)(a->planes[c]+y*a->stride[c]);
            uint16_t *s=(void *)(b->planes[c]+y*b->stride[c]);
            for(int x=0;x<a->w>>!!c;x++) r[x]=s[x]=64+(x*73+y*137+c*197+layer*59)%876;
        }
    }
    if (packing&1) pack_image(actual);
    if (packing&2) pack_image(actual->enhancement_layer);
    attach(ref,buf); attach(actual,buf);
    enum pz_picture expected=scale?PZ_FEL:PZ_RESHAPED;
    assert(pz_convert_frame(&ref,scale?7:8,true,NULL,NULL)==expected);
    assert(pz_convert_frame(&actual,scale?7:8,true,gpu,&workers)==expected);
    int max_delta=0;
    for(int c=0;c<3;c++) for(int y=0;y<h>>!!c;y++) {
        uint16_t *a=(void *)(actual->planes[c]+y*actual->stride[c]);
        uint16_t *b=(void *)(ref->planes[c]+y*ref->stride[c]);
        for(int x=0;x<w>>!!c;x++) {
            int delta=abs(a[x]-b[x]);
            if(delta>max_delta) max_delta=delta;
        }
    }
    printf("EL scale %d packing %d max delta %d\n",scale,packing,max_delta);
    assert(max_delta<=2);
    mp_image_unrefp(&ref); mp_image_unrefp(&actual);
}

// Compare MaxSCL, average, percentiles and bright-pixel fraction on
// planar and semiplanar pictures with padding and uneven band heights.
static void compare_meter(int w,int h,int repeats) {
    struct mp_image *pic=solid(w,h,0),*packed=mp_image_alloc(2,w,h);
    free(packed->planes[2]);
    packed->planes[2]=NULL;
    free(packed->planes[1]);
    packed->stride[1]=2*w+16;
    packed->planes[1]=calloc(h/2,packed->stride[1]);
    assert(packed->planes[1]);
    for(int c=0;c<3;c++) for(int y=0;y<h>>!!c;y++) {
        uint16_t *a=(void *)(pic->planes[c]+y*pic->stride[c]);
        int plane=!!c;
        uint16_t *b=(void *)(packed->planes[plane]+y*packed->stride[plane]);
        for(int x=0;x<w>>!!c;x++) {
            a[x]=64+(x*71+y*31+c*17)%877;
            b[c?x*2+c-1:x]=a[x]<<6;
        }
    }
    struct pz_hdr_statistics ref,read;
    assert(pz_measure_picture(pic,false,NULL,&ref));
    struct timespec start,end;
    clock_gettime(CLOCK_MONOTONIC,&start);
    for (int i=0;i<repeats;i++) {
        assert(pz_measure_picture(i%2?packed:pic,i%2,&workers,&read));
        assert(!memcmp(&ref,&read,sizeof(ref)));
    }
    clock_gettime(CLOCK_MONOTONIC,&end);
    printf("TV meter %dx%d, %d pictures, %.1f ms total\n",w,h,repeats,
           1000.*(end.tv_sec-start.tv_sec)+(end.tv_nsec-start.tv_nsec)*1e-6);
    assert(workers);
    ((uint16_t *)(pic->planes[0]+(h-1)*pic->stride[0]))[w-1]=1024;
    assert(!pz_measure_picture(pic,false,&workers,&read));
    packed->params.no_dovi=true;
    packed->params.color.transfer=PL_COLOR_TRC_PQ;
    packed->params.color.primaries=PL_COLOR_PRIM_BT_2020;
    packed->params.repr.sys=PL_COLOR_SYSTEM_BT_2020_NC;
    packed->params.repr.levels=PL_COLOR_LEVELS_LIMITED;
    check_metadata(packed);
    mp_image_unrefp(&pic);
    mp_image_unrefp(&packed);
}

int main(int argc,char **argv) {
    (void)argv;
    // A ramp makes a quarter-sample displacement visible on both axes.
    struct mp_image *ramp=solid(8,8,0);
    for(int c=0;c<3;c++) for(int y=0;y<4;y++) for(int x=0;x<4;x++)
        ((uint16_t *)(ramp->planes[c]+y*ramp->stride[c]))[x]=80*x+160*y;
    struct pz_planes src=pz_source(ramp);
    struct pz_transform phase={0};
    pz_chroma_phase(&phase,PL_CHROMA_LEFT,PL_CHROMA_LEFT);
    assert(pz_el(&src,0,2,2,true,&phase)==200);
    assert(pz_el(&src,0,3,2,true,&phase)==240);
    assert(pz_el(&src,1,0,0,true,&phase)==0);
    assert(pz_el(&src,1,7,7,true,&phase)==720);
    pz_chroma_phase(&phase,PL_CHROMA_TOP_LEFT,PL_CHROMA_BOTTOM_CENTER);
    assert(pz_el(&src,2,2,2,true,&phase)==120);
    mp_image_unrefp(&ramp);
    struct pz_gpu *gpu=NULL;
    size_t size=0;
    AVDOVIMetadata *meta=av_dovi_metadata_alloc(&size);
    assert(meta);
    AVBufferRef *buf=av_buffer_create((uint8_t *)meta,size,av_buffer_default_free,NULL,0);
    AVDOVIRpuDataHeader *h=av_dovi_get_header(meta);
    AVDOVIDataMapping *m=av_dovi_get_mapping(meta);
    AVDOVIColorMetadata *color=av_dovi_get_color(meta);
    color->signal_eotf=UINT16_MAX;
    h->bl_bit_depth=h->el_bit_depth=10; h->coef_log2_denom=10;
    m->nlq_method_idc=AV_DOVI_NLQ_LINEAR_DZ;
    for(int i=0;i<9;i++)
        color->ycc_to_rgb_matrix[i]=color->rgb_to_lms_matrix[i]=(AVRational){i%4==0,1};
    for(int i=0;i<3;i++) {
        color->ycc_to_rgb_offset[i]=(AVRational){0,1};
        AVDOVIReshapingCurve *c=m->curves+i;
        c->num_pivots=2;
        c->pivots[1]=1023;
        c->mapping_idc[0]=AV_DOVI_MAPPING_POLYNOMIAL;
        c->poly_order[0]=1;
        c->poly_coef[0][1]=1024;
        m->nlq[i]=(AVDOVINLQParams){.nlq_offset=512,.vdr_in_max=1024,.linear_deadzone_slope=1};
    }
    for (int i=0;i<8;i++) {
        struct mp_image *pic=solid(16,16,512);
        bool half=i%2;
        if (i!=2) pic->enhancement_layer=solid(half?8:16,half?8:16,640);
        if (i==3) pic->enhancement_layer->pts=4;
        if (i==4) pic->pts=MP_NOPTS_VALUE;
        if (i==5) pic->params.no_enhancement_layer=true;
        if (i==6) pic->params.no_dovi=true;
        attach(i==1?pic->enhancement_layer:pic,buf);
        pic->params.transfer_orig=PL_COLOR_TRC_HLG;
        enum pz_picture kind=pz_convert_frame(&pic,7,i!=7,&gpu,&workers);
        int y=*(uint16_t *)pic->planes[0];
        if (i<2) {
            assert(kind==PZ_FEL && y>600 && y<618);
            assert(pic->params.color.transfer==PL_COLOR_TRC_PQ && pic->num_ff_side_data==0);
            assert(pic->pts==5 && !pic->enhancement_layer);
            check_metadata(pic);
        } else {
            assert(kind==PZ_BASE && y==512 && pic->params.color.transfer==PL_COLOR_TRC_HLG);
            assert(pic->num_ff_side_data==1 && pic->ff_side_data[0].type==AV_FRAME_DATA_DYNAMIC_HDR_PLUS);
            assert(!pz_attach_hdr_plus(pic,&workers));
        }
        mp_image_unrefp(&pic);
    }
    compare_meter(1922,1082,12);
    if (argc>1) {
        compare_meter(3840,2160,120);
        struct mp_image *pic=solid(3840,2160,512);
        pic->enhancement_layer=solid(1920,1080,640);
        attach(pic,buf);
        struct timespec a,b;
        clock_gettime(CLOCK_MONOTONIC,&a);
        assert(pz_convert_frame(&pic,7,true,&gpu,&workers)==PZ_FEL);
        clock_gettime(CLOCK_MONOTONIC,&b);
        printf("UHD frame %.1f ms\n",1000.*(b.tv_sec-a.tv_sec)+(b.tv_nsec-a.tv_nsec)*1e-6);
        mp_image_unrefp(&pic);
    }
    for (int pack=0;pack<4;pack++) {
        compare_paths(&gpu,buf,1,pack);
        compare_paths(&gpu,buf,2,pack);
    }
    for(int i=0;i<3;i++) m->nlq[i]=(AVDOVINLQParams){.vdr_in_max=1024};
    for (int profile=7;profile<=8;profile++) {
        struct mp_image *pic=solid(16,16,512);
        h->disable_residual_flag=profile==8;
        m->curves[1].mapping_idc[0]=AV_DOVI_MAPPING_MMR;
        m->curves[1].mmr_order[0]=1;
        m->curves[1].mmr_coef[0][0][1]=1024;
        attach(pic,buf);
        assert(pz_convert_frame(&pic,profile,true,&gpu,&workers)==PZ_RESHAPED);
        int y=*(uint16_t *)pic->planes[0];
        assert(y>=501 && y<=503);
        check_metadata(pic);
        mp_image_unrefp(&pic);
    }
    m->curves[1].mmr_order[0]=3;
    m->curves[1].mmr_coef[0][1][3]=110;
    m->curves[1].mmr_coef[0][2][6]=-64;
    compare_paths(&gpu,buf,0,0);
    compare_paths(&gpu,buf,0,1);
    struct pz_transform t;
    color->signal_eotf=0;
    assert(!pz_build_transform(&t,buf,8));
    color->signal_eotf=UINT16_MAX;
    color->signal_eotf_param0=1;
    assert(!pz_build_transform(&t,buf,8));
    color->signal_eotf_param0=0;
    color->signal_color_space=1;
    assert(!pz_build_transform(&t,buf,8));
    color->signal_color_space=0;
    assert(pz_build_transform(&t,buf,8));
    m->curves[1].mmr_order[0]=4;
    assert(!pz_build_transform(&t,buf,8));
    m->curves[1].mmr_order[0]=1;
    meta->mapping_offset=SIZE_MAX;
    assert(!pz_build_transform(&t,buf,7));
    av_buffer_unref(&buf);
    assert(!allocations);
    if (getenv("REQUIRE_OPENCL")) assert(gpu && gpu->frames==(argc>1?15:14));
    printf("OpenCL pictures %d\n",gpu?gpu->frames:0);
    pz_gpu_destroy(&gpu);
    pz_pool_close(&workers);
    assert(!workers);
    puts("TV P7 FEL/MEL, P8 MMR, full/half layer, metadata, PTS and base fallback passed");
}
