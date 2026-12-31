// SPDX-License-Identifier: GPL-3.0-or-later
// CPU midpoint interpolation with optional full or reduced-resolution ANVIL residuals.
#pragma once
#include <libavutil/frame.h>
#include <libavutil/pixfmt.h>
#include <stdlib.h>
#include "motion_weights.hpp"
#include "pixel_motion.h"
#include "anvil.hpp"
#include "anvil_fast_policy.h"
#include "anvil_compute.h"

#ifndef PLZ_ANVIL_PATH
#define PLZ_ANVIL_PATH "/app0/assets/pleazyng/anvil-s.bin"
#endif
#ifndef PLZ_ANVIL_M_PATH
#define PLZ_ANVIL_M_PATH "/app0/assets/pleazyng/anvil-m.bin"
#endif
#ifndef PLZ_ANVIL_L_PATH
#define PLZ_ANVIL_L_PATH "/app0/assets/pleazyng/anvil-l.bin"
#endif

typedef struct { int8_t dx,dy; uint16_t confidence; } plz_flow;
typedef struct {
    plz_anvil net;
    int pending_blend;
    plz_flow field[256*135];
    AVFrame *corrected;
    int16_t *delta;
    unsigned capacity;
    int16_t expanded[8][2][4096];
} plz_refinement;

static float plz_unit(float x){return x<0?0:x>1?1:x;}

// Fast modes average prealigned boxes inside one motion tile. Power-of-two
// divisors keep every box on the same displacement, even in chroma.
static int plz_anvil_factor(int quality,int w,int h){
    int factor=1;
    if((quality==3 || quality==4))while(factor<16 && (w>256*factor || h>144*factor) &&
        w>=64*factor && h>=64*factor)factor*=2;
    return factor;
}
static int plz_anvil_fast_mode(int quality){return quality==3 || quality==4;}
static int plz_anvil_extent(int size,int factor){
    return ((size+factor-1)/factor+1)&~1;
}

static int plz_box(const uint8_t *p,int stride,int w,int h,int ten){
    if(w==8 || w==16){
        __m128i sum=_mm_setzero_si128();
        for(int j=0;j<h;j++){
            const uint8_t *row=p+j*stride;
            if(ten){
                sum=_mm_add_epi16(sum,_mm_loadu_si128((const __m128i*)row));
                if(w==16)sum=_mm_add_epi16(sum,_mm_loadu_si128((const __m128i*)(row+16)));
            }else{
                __m128i bytes=w==16?_mm_loadu_si128((const __m128i*)row):_mm_loadl_epi64((const __m128i*)row);
                sum=_mm_add_epi16(sum,_mm_sad_epu8(bytes,_mm_setzero_si128()));
            }
        }
        // At most 32 ten-bit samples per lane. Widen before reducing.
        sum=_mm_madd_epi16(sum,_mm_set1_epi16(1));
        sum=_mm_add_epi32(sum,_mm_srli_si128(sum,8));
        return _mm_cvtsi128_si32(_mm_add_epi32(sum,_mm_srli_si128(sum,4)));
    }
    int sum=0;
    for(int j=0;j<h;j++){
        const uint8_t *row=p+j*stride;
        if(ten){
            const uint16_t *v=(const uint16_t*)row;
            for(int i=0;i<w;i++)sum+=v[i];
        }else for(int i=0;i<w;i++)sum+=row[i];
    }
    return sum;
}

static int plz_box_contribution(const AVFrame *f,int c,int x,int y,int factor,int side,plz_flow v,int ten){
    int sub=!!c,stride=f->linesize[c],size=factor>>sub;
    int dx=side*(v.dx/(1<<sub)),dy=side*(v.dy/(1<<sub));
    int w=(f->width-x)>>sub,h=(f->height-y)>>sub;
    if(w>size)w=size;
    if(h>size)h=size;
    const uint8_t *row=f->data[c]+(y>>sub)*stride+(x>>sub)*(1+ten);
    if(v.confidence==256 && (dx || dy))
        return 256*plz_box(row+dy*stride+dx*(1+ten),stride,w,h,ten);
    int still=plz_box(row,stride,w,h,ten);
    int warp=v.confidence && (dx || dy)?plz_box(row+dy*stride+dx*(1+ten),stride,w,h,ten):still;
    return still*(256-v.confidence)+warp*v.confidence;
}

// Adaptive retries can cover up to 4x4 motion tiles. A displacement is
// safe only within the tile where it was measured. Accumulate the clipped
// tile contributions in fixed point and round just once per model sample.
static int plz_box_sample(const AVFrame *f,int c,int x,int y,int factor,int side,
                          const plz_flow *field,int ten){
    int w=f->width-x,h=f->height-y,pitch=(f->width+15)/16;
    if(w>factor)w=factor;
    if(h>factor)h=factor;
    int area=(w>>!!c)*(h>>!!c);
    const plz_flow *origin=field+(y/16)*pitch+x/16;
    if(factor<=16)
        return (plz_box_contribution(f,c,x,y,factor,side,*origin,ten)+area/2)/area;
    int64_t sum=0;
    for(int j=0;j<h;j+=16)for(int i=0;i<w;i+=16)
        sum+=plz_box_contribution(f,c,x+i,y+j,16,side,origin[(j/16)*pitch+i/16],ten);
    return (int)((sum+area/2)/area);
}

// D-nomv takes six channels from the two prealigned source images.
// Sample the same displacement and confidence as the base midpoint.
static void plz_align(plz_refinement *r,const AVFrame *f,int side,float kr,float kb,
                      float yscale,float cscale,float black,int top,int end,plz_compute *gpu,int factor){
    int pitch=(f->width+15)/16,ten=f->format==AV_PIX_FMT_YUV420P10LE;
    int cols=(f->width+factor-1)/factor,rows=(f->height+factor-1)/factor;
    float divisor=ten?1024.f:256.f;
    for(int row=top;row<end;row++){
        int width=gpu?gpu->width:r->net.w;
        float *input=gpu?gpu->input+(size_t)row*width*6:
            (side<0?plz_anvil_write_row(&r->net,0,row,6):plz_anvil_row(&r->net,0,row))+6;
        if(side>0)input+=3;
        int y=plz_reflect(row,rows)*factor;
        for(int col=0;col<cols;col++){
            int x=col*factor;
            plz_flow v=r->field[(y/16)*pitch+x/16];
            int value[3];
            for(int c=0;c<3;c++){
                if(factor>1){
                    value[c]=plz_box_sample(f,c,x,y,factor,side,r->field,ten);
                    continue;
                }
                int sub=!!c,step=f->linesize[c];
                int dx=side*(v.dx/(1<<sub)),dy=side*(v.dy/(1<<sub));
                const uint8_t *line=f->data[c]+(y>>sub)*step;
                if(ten){
                    const uint16_t *p=(const uint16_t*)line+(x>>sub);
                    value[c]=p[0]*256+v.confidence*(p[dy*(step/2)+dx]-p[0]);
                }else{
                    const uint8_t *p=line+(x>>sub);
                    value[c]=p[0]*256+v.confidence*(p[dy*step+dx]-p[0]);
                }
            }
            float l=(value[0]/divisor-black)/yscale;
            float u=(value[1]/divisor-128)/cscale,cr=(value[2]/divisor-128)/cscale;
            float red=l+2*(1-kr)*cr,blue=l+2*(1-kb)*u;
            float *pixel=input+col*6;
            pixel[0]=plz_unit(red);
            pixel[1]=plz_unit((l-kr*red-kb*blue)/(1-kr-kb));
            pixel[2]=plz_unit(blue);
        }
        // Reflect only the triplet written by this pass.
        for(int col=cols;col<width;col++)
            memcpy(input+col*6,input+plz_reflect(col,cols)*6,3*sizeof(float));
    }
}

static int16_t plz_delta(float x,int scale){
    return (int16_t)lrintf((x>16?16:x< -16?-16:x)*scale);
}

// Split motion and full-frame GPU transfers into more bands than workers
// so a delayed worker need not hold up an entire eighth of the frame.
enum { PLZ_FLOW_BANDS=24 };

typedef struct {
    plz_refinement *r;
    const AVFrame *a,*b;
    AVFrame *m;
    float kr,kb,yscale,cscale,black;
    AVFrame *target;
    int scale,first,count,invalid[PLZ_FLOW_BANDS],factor,width,height;
    int64_t deadline;
    plz_compute *gpu;
} plz_refine_job;

// Four adjacent Y values or two 4:2:0 samples. Limit reads to the visible
// row even for a final two-pixel fragment or a tightly packed decoder plane.
static inline __m128i plz_plane4(const uint8_t *src,int ten,int chroma,int tail){
    __m128i v;
    if(ten){
        if(!chroma && !tail)v=_mm_loadl_epi64((const __m128i*)src);
        else if(chroma && tail){uint16_t a;memcpy(&a,src,2);v=_mm_cvtsi32_si128(a);}
        else {int a;memcpy(&a,src,4);v=_mm_cvtsi32_si128(a);}
    }else{
        if(!chroma && !tail){int a;memcpy(&a,src,4);v=_mm_cvtsi32_si128(a);}
        else if(chroma && tail)v=_mm_cvtsi32_si128(*src);
        else {uint16_t a;memcpy(&a,src,2);v=_mm_cvtsi32_si128(a);}
        v=_mm_unpacklo_epi8(v,_mm_setzero_si128());
    }
    return chroma?_mm_unpacklo_epi16(v,v):v;
}

static inline __m128 plz_clip_rgb(__m128 v){
    return _mm_min_ps(_mm_set1_ps(1),_mm_max_ps(_mm_setzero_ps(),v));
}

// Fuse both sources into one sequential pass over the GPU input. Combining
// the original and displaced samples in 32-bit lanes preserves all ten bits.
static void plz_gpu_pair(plz_refine_job *p,int first,int end){
    const int width=p->a->width,pitch=(width+15)/16,ten=p->a->format==AV_PIX_FMT_YUV420P10LE;
    const __m128 unit=_mm_set1_ps(ten?1.f/1024:1.f/256);
    const __m128 kr=_mm_set1_ps(p->kr),kb=_mm_set1_ps(p->kb);
    for(int row=first;row<end;row++){
        if(!((row-first)&7) && plz_anvil_expired(p->deadline))break;
        int y=plz_reflect(row,p->a->height);
        float *dst=p->gpu->input+(size_t)row*p->gpu->width*6;
        for(int tile=0;tile<width;tile+=16){
            plz_flow flow=p->r->field[(y/16)*pitch+tile/16];
            __m128i weights=_mm_set1_epi32((flow.confidence<<16)|(256-flow.confidence));
            const uint8_t *base[2][3];
            int offset[2][3];
            for(int side=0;side<2;side++){
                const AVFrame *f=side?p->b:p->a;
                for(int c=0;c<3;c++){
                    int sub=!!c,stride=f->linesize[c];
                    base[side][c]=f->data[c]+(y>>sub)*stride;
                    offset[side][c]=(side?1:-1)*((flow.dy/(1<<sub))*stride+(flow.dx/(1<<sub))*(1+ten));
                }
            }
            for(int x=tile;x<tile+16 && x<width;x+=4){
                int tail=x+4>width;
                __m128 rgb[8];
                for(int side=0;side<2;side++){
                    __m128 value[3];
                    for(int c=0;c<3;c++){
                        const uint8_t *src=base[side][c]+(x>>!!c)*(1+ten);
                        __m128i a=plz_plane4(src,ten,!!c,tail);
                        __m128i b=plz_plane4(src+offset[side][c],ten,!!c,tail);
                        value[c]=_mm_mul_ps(unit,_mm_cvtepi32_ps(_mm_madd_epi16(_mm_unpacklo_epi16(a,b),weights)));
                    }
                    __m128 l=_mm_div_ps(_mm_sub_ps(value[0],_mm_set1_ps(p->black)),_mm_set1_ps(p->yscale));
                    __m128 u=_mm_div_ps(_mm_sub_ps(value[1],_mm_set1_ps(128)),_mm_set1_ps(p->cscale));
                    __m128 v=_mm_div_ps(_mm_sub_ps(value[2],_mm_set1_ps(128)),_mm_set1_ps(p->cscale));
                    __m128 red=_mm_add_ps(l,_mm_mul_ps(_mm_set1_ps(2*(1-p->kr)),v));
                    __m128 blue=_mm_add_ps(l,_mm_mul_ps(_mm_set1_ps(2*(1-p->kb)),u));
                    __m128 green=_mm_sub_ps(_mm_sub_ps(l,_mm_mul_ps(kr,red)),_mm_mul_ps(kb,blue));
                    rgb[3*side]=plz_clip_rgb(red);
                    rgb[3*side+1]=plz_clip_rgb(_mm_div_ps(green,_mm_set1_ps(1-p->kr-p->kb)));
                    rgb[3*side+2]=plz_clip_rgb(blue);
                }
                rgb[6]=rgb[7]=_mm_setzero_ps();
                _MM_TRANSPOSE4_PS(rgb[0],rgb[1],rgb[2],rgb[3]);
                _MM_TRANSPOSE4_PS(rgb[4],rgb[5],rgb[6],rgb[7]);
                // Pack two RGB pairs into three consecutive vectors.
                for(int j=0;j<(tail?2:4);j+=2){
                    float *out=dst+(x+j)*6;
                    _mm_storeu_ps(out,rgb[j]);
                    _mm_storeu_ps(out+4,_mm_movelh_ps(rgb[j+4],rgb[j+1]));
                    _mm_storeu_ps(out+8,_mm_shuffle_ps(rgb[j+1],rgb[j+5],0x4e));
                }
            }
        }
        for(int x=width;x<p->gpu->width;x++)
            memcpy(dst+x*6,dst+plz_reflect(x,width)*6,6*sizeof(float));
    }
}

// A final half tile contains just four 4:2:0 samples. Its high lanes
// are unused, so no decoder row padding is required.
__attribute__((target("avx2")))
static inline __m128i plz_plane8(const uint8_t *src,int ten,int tail){
    if(ten)return tail?_mm_loadl_epi64((const __m128i*)src):_mm_loadu_si128((const __m128i*)src);
    if(!tail)return _mm_cvtepu8_epi16(_mm_loadl_epi64((const __m128i*)src));
    int a;memcpy(&a,src,4);
    return _mm_cvtepu8_epi16(_mm_cvtsi32_si128(a));
}

__attribute__((target("avx2")))
static inline __m256i plz_weighted8(const AVFrame *f,int c,int x,int y,int dx,int dy,
                                   int ten,int tail,__m256i weights){
    int stride=f->linesize[c];
    const uint8_t *src=f->data[c]+y*stride+x*(1+ten);
    __m128i a=plz_plane8(src,ten,tail);
    __m128i b=plz_plane8(src+dy*stride+dx*(1+ten),ten,tail);
    __m256i pairs=_mm256_set_m128i(_mm_unpackhi_epi16(a,b),_mm_unpacklo_epi16(a,b));
    return _mm256_madd_epi16(pairs,weights);
}

__attribute__((target("avx2")))
static inline void plz_store_pair8(float *dst,__m256 rgb[6],int stream){
    for(int i=0;i<6;i++)
        rgb[i]=_mm256_min_ps(_mm256_set1_ps(1),_mm256_max_ps(_mm256_setzero_ps(),rgb[i]));
    // Each 128-bit half packs two pixels as ABCD EFAB CDEF.
    // Join the halves in raster order for six aligned stores.
    __m256 a=_mm256_unpacklo_ps(rgb[0],rgb[1]),b=_mm256_unpackhi_ps(rgb[0],rgb[1]);
    __m256 c=_mm256_unpacklo_ps(rgb[2],rgb[3]),d=_mm256_unpackhi_ps(rgb[2],rgb[3]);
    __m256 e=_mm256_unpacklo_ps(rgb[4],rgb[5]),f=_mm256_unpackhi_ps(rgb[4],rgb[5]);
    __m256 ac=_mm256_shuffle_ps(a,c,0xee),bd=_mm256_shuffle_ps(b,d,0xee);
    __m256 packed[]={_mm256_shuffle_ps(a,c,0x44),_mm256_shuffle_ps(e,ac,0x44),
                     _mm256_shuffle_ps(ac,e,0xee),_mm256_shuffle_ps(b,d,0x44),
                     _mm256_shuffle_ps(f,bd,0x44),_mm256_shuffle_ps(bd,f,0xee)};
    for(int j=0;j<6;j+=2){
        __m256 left=_mm256_permute2f128_ps(packed[j],packed[j+1],0x20);
        __m256 right=_mm256_permute2f128_ps(packed[j],packed[j+1],0x31);
        float *out=dst+j*4;
        if(stream){_mm256_stream_ps(out,left);_mm256_stream_ps(out+24,right);}
        else {_mm256_storeu_ps(out,left);_mm256_storeu_ps(out+24,right);}
    }
}

__attribute__((target("avx2")))
static inline __m256i plz_store_codes(float *out,__m256i a,__m256i b,int stream){
    __m256i low=_mm256_or_si256(_mm256_and_si256(a,_mm256_set1_epi32(65535)),_mm256_slli_epi32(b,16));
    if(stream)_mm256_stream_si256((__m256i*)out,low);
    else _mm256_storeu_si256((__m256i*)out,low);
    return _mm256_or_si256(_mm256_srli_epi32(a,16),_mm256_slli_epi32(_mm256_srli_epi32(b,16),2));
}

__attribute__((target("avx2")))
static inline void plz_blend_codes(AVFrame *m,int c,int x,int y,int ten,__m256i a,__m256i b){
    // The two unclipped aligned predictions still carry all eight
    // fractional bits. Round their mean once, exactly as plz_blend8.
    __m256i sum=_mm256_add_epi32(a,b);
    __m256i pixels=_mm256_srli_epi32(_mm256_add_epi32(sum,_mm256_set1_epi32(256)),9);
    __m128i v=_mm_packus_epi32(_mm256_castsi256_si128(pixels),_mm256_extracti128_si256(pixels,1));
    uint8_t *dst=m->data[c]+y*m->linesize[c]+x*(1+ten);
    if(ten)_mm_storeu_si128((__m128i*)dst,v);
    else _mm_storel_epi64((__m128i*)dst,_mm_packus_epi16(v,v));
}

// Keep the integer motion blend before normalization. Each Y, U and V
// word holds the low 16 bits of both frames. Ten-bit sources need an
// extra word per chroma cell for six high nibbles (TL, TR, BL, BR, U, V).
__attribute__((target("avx2")))
static void plz_pack_codes(plz_refine_job *p,int first,int end){
    int w=p->gpu->width,n=w*p->gpu->height,ten=p->scale==4;
    float *out=p->gpu->input;
    int stream=w>=1920 && !((uintptr_t)out&31);
    AVFrame *blend=p->r->pending_blend?p->m:NULL;
    // Give both rows of a chroma cell to one worker at odd slice boundaries.
    for(int y=(first+1)&~1;y<end;y+=2){
        // Complete the base picture even when inference runs out of time.
        if(!blend && plz_anvil_expired(p->deadline))break;
        for(int x=0;x<w;x+=16){
            plz_flow flow=p->r->field[(y/16)*(w/16)+x/16];
            __m256i weights=_mm256_set1_epi32((flow.confidence<<16)|(256-flow.confidence));
            int cell=(y/2)*(w/2)+x/2;
            __m256i high=_mm256_setzero_si256();
            for(int c=1;c<=2;c++){
                int dx=flow.dx/2,dy=flow.dy/2;
                __m256i a=plz_weighted8(p->a,c,x/2,y/2,-dx,-dy,ten,0,weights);
                __m256i b=plz_weighted8(p->b,c,x/2,y/2,dx,dy,ten,0,weights);
                if(blend)plz_blend_codes(blend,c,x/2,y/2,ten,a,b);
                __m256i bits=plz_store_codes(out+n+(c-1)*(n/4)+cell,a,b,stream);
                if(ten)high=_mm256_or_si256(high,_mm256_sll_epi32(bits,_mm_cvtsi32_si128(12+c*4)));
            }
            for(int j=0;j<2;j++){
                __m256i bits[2];
                for(int k=0;k<2;k++){
                    int xx=x+k*8;
                    __m256i a=plz_weighted8(p->a,0,xx,y+j,-flow.dx,-flow.dy,ten,0,weights);
                    __m256i b=plz_weighted8(p->b,0,xx,y+j,flow.dx,flow.dy,ten,0,weights);
                    if(blend)plz_blend_codes(blend,0,xx,y+j,ten,a,b);
                    bits[k]=plz_store_codes(out+(y+j)*w+xx,a,b,stream);
                }
                if(ten){
                    __m256i pairs=_mm256_permute4x64_epi64(_mm256_packus_epi32(bits[0],bits[1]),0xd8);
                    __m256i row=_mm256_madd_epi16(pairs,_mm256_set1_epi32(0x00100001));
                    high=_mm256_or_si256(high,j?_mm256_slli_epi32(row,8):row);
                }
            }
            if(ten){
                __m256i *dst=(__m256i*)(out+n+n/2+cell);
                if(stream)_mm256_stream_si256(dst,high);
                else _mm256_storeu_si256(dst,high);
            }
        }
    }
    if(stream)_mm_sfence();
}

__attribute__((target("avx2")))
static void plz_gpu_pair8(plz_refine_job *p,int first,int end){
    const int width=p->a->width,pitch=(width+15)/16,ten=p->a->format==AV_PIX_FMT_YUV420P10LE;
    const __m256 unit=_mm256_set1_ps(ten?1.f/1024:1.f/256);
    const __m256 kr=_mm256_set1_ps(p->kr),kb=_mm256_set1_ps(p->kb);
    const int stream=width>=1920 && width==p->gpu->width && !((uintptr_t)p->gpu->input&31);
    for(int row=first;row<end;){
        if(plz_anvil_expired(p->deadline))break;
        int y=plz_reflect(row,p->a->height);
        // Pair only visible rows sharing a chroma row, a motion vector
        // and a worker. A slice can start or end on either parity.
        int rows=(!(row&1) && row+1<end && row+1<p->a->height)?2:1;
        for(int tile=0;tile<width;tile+=16){
            plz_flow flow=p->r->field[(y/16)*pitch+tile/16];
            __m256i weights=_mm256_set1_epi32((flow.confidence<<16)|(256-flow.confidence));
            int tail=tile+16>width;
            // Blend and scale eight U/V samples once per 16 x 2 tile.
            // Expand each half to eight luma positions after conversion.
            __m256 chroma[2][2];
            for(int side=0;side<2;side++){
                const AVFrame *f=side?p->b:p->a;
                int sign=side?1:-1;
                for(int c=0;c<2;c++){
                    __m256i codes=plz_weighted8(f,c+1,tile/2,y/2,sign*(flow.dx/2),sign*(flow.dy/2),
                                                ten,tail,weights);
                    __m256 value=_mm256_mul_ps(unit,_mm256_cvtepi32_ps(codes));
                    value=_mm256_div_ps(_mm256_sub_ps(value,_mm256_set1_ps(128)),_mm256_set1_ps(p->cscale));
                    chroma[side][c]=_mm256_mul_ps(_mm256_set1_ps(2*(1-(c?p->kr:p->kb))),value);
                }
            }
            for(int x=tile;x<tile+16 && x<width;x+=8){
                __m256i select=x==tile?_mm256_setr_epi32(0,0,1,1,2,2,3,3):_mm256_setr_epi32(4,4,5,5,6,6,7,7);
                for(int j=0;j<rows;j++){
                    float *dst=p->gpu->input+(size_t)(row+j)*p->gpu->width*6;
                    __m256 rgb[6];
                    for(int side=0;side<2;side++){
                        const AVFrame *f=side?p->b:p->a;
                        int sign=side?1:-1;
                        __m256i codes=plz_weighted8(f,0,x,y+j,sign*flow.dx,sign*flow.dy,ten,0,weights);
                        __m256 value=_mm256_mul_ps(unit,_mm256_cvtepi32_ps(codes));
                        __m256 l=_mm256_div_ps(_mm256_sub_ps(value,_mm256_set1_ps(p->black)),_mm256_set1_ps(p->yscale));
                        __m256 u=chroma[side][0],v=chroma[side][1];
                        __m256 red=_mm256_add_ps(l,_mm256_permutevar8x32_ps(v,select));
                        __m256 blue=_mm256_add_ps(l,_mm256_permutevar8x32_ps(u,select));
                        __m256 green=_mm256_sub_ps(_mm256_sub_ps(l,_mm256_mul_ps(kr,red)),_mm256_mul_ps(kb,blue));
                        rgb[3*side]=red;
                        rgb[3*side+1]=_mm256_div_ps(green,_mm256_set1_ps(1-p->kr-p->kb));
                        rgb[3*side+2]=blue;
                    }
                    plz_store_pair8(dst+x*6,rgb,stream);
                }
            }
        }
        for(int j=0;j<rows;j++){
            float *dst=p->gpu->input+(size_t)(row+j)*p->gpu->width*6;
            for(int x=width;x<p->gpu->width;x++)
                memcpy(dst+x*6,dst+plz_reflect(x,width)*6,6*sizeof(float));
        }
        row+=rows;
    }
    if(stream)_mm_sfence();
}

static void plz_prepare_pair(void *arg,int job,int jobs){
    plz_refine_job *p=arg;
    int first=p->first+p->count*job/jobs,end=p->first+p->count*(job+1)/jobs;
    if(p->gpu && p->factor==1){
        if(p->gpu->pair_format)plz_pack_codes(p,first,end);
        else if(!(p->a->width&7) && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2))plz_gpu_pair8(p,first,end);
        else plz_gpu_pair(p,first,end);
        return;
    }
    plz_align(p->r,p->a,-1,p->kr,p->kb,p->yscale,p->cscale,p->black,first,end,p->gpu,p->factor);
    plz_align(p->r,p->b, 1,p->kr,p->kb,p->yscale,p->cscale,p->black,first,end,p->gpu,p->factor);
}

// Once all workers finish, whole-frame graphs can copy the reflected
// bottom rows. Streaming CPU strips still sample their own padding because
// earlier rows may already have been recycled.
static void plz_prepare_input(plz_refine_job *p){
    plz_anvil *net=&p->r->net;
    int rows=(p->a->height+p->factor-1)/p->factor;
    int height=p->gpu?p->gpu->height:net->h;
    if(net->pool && p->gpu && p->gpu->pair_format && height>=480){
        plz_anvil_jobs(net,plz_prepare_pair,p,PLZ_FLOW_BANDS);
        return;
    }
    if(p->first || p->count!=height || rows>=height){
        plz_anvil_phase(net,plz_prepare_pair,p,p->count);
        return;
    }
    p->count=rows;
    plz_anvil_phase(net,plz_prepare_pair,p,rows);
    p->count=height;
    if(plz_anvil_expired(p->deadline))return;
    for(int y=rows;y<height;y++){
        int src=plz_reflect(y,rows);
        if(p->gpu){
            size_t pitch=(size_t)p->gpu->width*6;
            memcpy(p->gpu->input+y*pitch,p->gpu->input+src*pitch,pitch*sizeof(float));
        }else{
            memcpy(plz_anvil_row(net,0,y),plz_anvil_row(net,0,src),net->lines[0].pitch*sizeof(float));
        }
    }
}

static inline __m128i plz_delta4(__m128 value,int scale){
    __m128 clipped=_mm_min_ps(_mm_set1_ps(16),_mm_max_ps(_mm_set1_ps(-16),value));
    return _mm_cvtps_epi32(_mm_mul_ps(clipped,_mm_set1_ps(scale)));
}

static inline int plz_finite4(__m128 value){
    __m128i mask=_mm_set1_epi32(0x7f800000);
    __m128i exp=_mm_and_si128(_mm_castps_si128(value),mask);
    return !_mm_movemask_epi8(_mm_cmpeq_epi32(exp,mask));
}

// Each vector holds four independent 2x2 chroma blocks. Sum their samples
// in raster order, just like the scalar tail, before rounding to a code.
static int plz_gpu_residual8(const plz_refine_job *p,const float *lines[2],int x,int y){
    int w=p->width,h=p->height;
    int16_t *delta=p->r->delta;
    __m128 u=_mm_setzero_ps(),v=_mm_setzero_ps();
    for(int j=0;j<2;j++){
        __m128i codes[2];
        for(int i=0;i<2;i++){
            const int pitch=p->gpu->width/2;
            const float *src=lines[j]+i*3*pitch+x/2;
            __m128 red=_mm_loadu_ps(src);
            __m128 green=_mm_loadu_ps(src+pitch);
            __m128 blue=_mm_loadu_ps(src+2*pitch);
            __m128 l=_mm_add_ps(_mm_mul_ps(red,_mm_set1_ps(p->kr)),
                                _mm_mul_ps(green,_mm_set1_ps(1-p->kr-p->kb)));
            l=_mm_add_ps(l,_mm_mul_ps(blue,_mm_set1_ps(p->kb)));
            if(!plz_finite4(l))return 0;
            codes[i]=plz_delta4(_mm_mul_ps(l,_mm_set1_ps(p->yscale)),p->scale);
            u=_mm_add_ps(u,_mm_sub_ps(blue,l));
            v=_mm_add_ps(v,_mm_sub_ps(red,l));
        }
        __m128i lo=_mm_unpacklo_epi32(codes[0],codes[1]),hi=_mm_unpackhi_epi32(codes[0],codes[1]);
        _mm_storeu_si128((__m128i*)(delta+(y+j)*w+x),_mm_packs_epi32(lo,hi));
    }
    if(!plz_finite4(u) || !plz_finite4(v))return 0;
    u=_mm_div_ps(_mm_mul_ps(u,_mm_set1_ps(p->cscale)),_mm_set1_ps(8*(1-p->kb)));
    v=_mm_div_ps(_mm_mul_ps(v,_mm_set1_ps(p->cscale)),_mm_set1_ps(8*(1-p->kr)));
    int uv=w*h+(y/2)*(w/2)+x/2;
    __m128i pair=_mm_packs_epi32(plz_delta4(u,p->scale),plz_delta4(v,p->scale));
    _mm_storel_epi64((__m128i*)(delta+uv),pair);
    _mm_storel_epi64((__m128i*)(delta+uv+w*h/4),_mm_srli_si128(pair,8));
    return 1;
}

// Treat the two halves of a vector as independent sets of four 2x2
// blocks so the chroma sum retains the scalar sample order.
__attribute__((target("avx2")))
static inline __m256i plz_delta8(__m256 v,int scale){
    v=_mm256_min_ps(_mm256_set1_ps(16),_mm256_max_ps(_mm256_set1_ps(-16),v));
    return _mm256_cvtps_epi32(_mm256_mul_ps(v,_mm256_set1_ps(scale)));
}

__attribute__((target("avx2")))
static inline void plz_correct16(const uint8_t *src,uint8_t *dst,__m256i correction,int scale){
    const __m256i zero=_mm256_setzero_si256(),peak=_mm256_set1_epi16(1023);
    __m256i original=scale==4?_mm256_loadu_si256((const __m256i*)src):
        _mm256_cvtepu8_epi16(_mm_loadu_si128((const __m128i*)src));
    __m256i corrected=_mm256_add_epi16(original,correction);
    if(scale==4){
        corrected=_mm256_min_epi16(peak,_mm256_max_epi16(zero,corrected));
        _mm256_storeu_si256((__m256i*)dst,corrected);
    }else{
        __m128i bytes=_mm_packus_epi16(_mm256_castsi256_si128(corrected),_mm256_extracti128_si256(corrected,1));
        _mm_storeu_si128((__m128i*)dst,bytes);
    }
}

// Correct one vector without touching the confidence midpoint. A chroma
// vector spans two independent planes with eight samples each.
__attribute__((target("avx2")))
static inline void plz_correct8(const plz_refine_job *p,int c,int x,int y,__m128i delta){
    int ten=p->scale==4;
    const uint8_t *src=p->m->data[c]+y*p->m->linesize[c]+x*(1+ten);
    uint8_t *dst=p->target->data[c]+y*p->target->linesize[c]+x*(1+ten);
    __m128i v=ten?_mm_loadu_si128((const __m128i*)src):_mm_cvtepu8_epi16(_mm_loadl_epi64((const __m128i*)src));
    v=_mm_add_epi16(v,delta);
    if(ten){
        v=_mm_min_epi16(_mm_set1_epi16(1023),_mm_max_epi16(v,_mm_setzero_si128()));
        _mm_storeu_si128((__m128i*)dst,v);
    }else _mm_storel_epi64((__m128i*)dst,_mm_packus_epi16(v,v));
}

__attribute__((target("avx2")))
static int plz_gpu_residual_row(const plz_refine_job *p,const float *lines[2],int y){
    const int w=p->width,h=p->height;
    int16_t *delta=p->r->delta;
    const __m256i mask=_mm256_set1_epi32(0x7f800000);
    int x=0;
    for(;x+16<=w;x+=16){
        __m256 u=_mm256_setzero_ps(),v=_mm256_setzero_ps();
        __m256i invalid=_mm256_setzero_si256();
        for(int j=0;j<2;j++){
            __m256i codes[2];
            for(int i=0;i<2;i++){
                const int pitch=p->gpu->width/2;
                const float *src=lines[j]+i*3*pitch+x/2;
                __m256 red=_mm256_loadu_ps(src);
                __m256 green=_mm256_loadu_ps(src+pitch);
                __m256 blue=_mm256_loadu_ps(src+2*pitch);
                __m256 l=_mm256_add_ps(_mm256_mul_ps(red,_mm256_set1_ps(p->kr)),
                                       _mm256_mul_ps(green,_mm256_set1_ps(1-p->kr-p->kb)));
                l=_mm256_add_ps(l,_mm256_mul_ps(blue,_mm256_set1_ps(p->kb)));
                invalid=_mm256_or_si256(invalid,_mm256_cmpeq_epi32(_mm256_and_si256(_mm256_castps_si256(l),mask),mask));
                codes[i]=plz_delta8(_mm256_mul_ps(l,_mm256_set1_ps(p->yscale)),p->scale);
                u=_mm256_add_ps(u,_mm256_sub_ps(blue,l));
                v=_mm256_add_ps(v,_mm256_sub_ps(red,l));
            }
            __m256i lo=_mm256_unpacklo_epi32(codes[0],codes[1]),hi=_mm256_unpackhi_epi32(codes[0],codes[1]);
            __m256i luma=_mm256_packs_epi32(lo,hi);
            if(p->target){
                int offset=p->scale==4?2*x:x;
                plz_correct16(p->m->data[0]+(y+j)*p->m->linesize[0]+offset,
                              p->target->data[0]+(y+j)*p->target->linesize[0]+offset,luma,p->scale);
            }else _mm256_storeu_si256((__m256i*)(delta+(y+j)*w+x),luma);
        }
        if(_mm256_movemask_epi8(invalid) ||
           _mm256_movemask_epi8(_mm256_cmpeq_epi32(_mm256_and_si256(_mm256_castps_si256(u),mask),mask)) ||
           _mm256_movemask_epi8(_mm256_cmpeq_epi32(_mm256_and_si256(_mm256_castps_si256(v),mask),mask)))return -1;
        u=_mm256_div_ps(_mm256_mul_ps(u,_mm256_set1_ps(p->cscale)),_mm256_set1_ps(8*(1-p->kb)));
        v=_mm256_div_ps(_mm256_mul_ps(v,_mm256_set1_ps(p->cscale)),_mm256_set1_ps(8*(1-p->kr)));
        __m256i pair=_mm256_packs_epi32(plz_delta8(u,p->scale),plz_delta8(v,p->scale));
        pair=_mm256_permute4x64_epi64(pair,0xd8);
        if(p->target){
            plz_correct8(p,1,x/2,y/2,_mm256_castsi256_si128(pair));
            plz_correct8(p,2,x/2,y/2,_mm256_extracti128_si256(pair,1));
        }else{
            int uv=w*h+(y/2)*(w/2)+x/2;
            _mm_storeu_si128((__m128i*)(delta+uv),_mm256_castsi256_si128(pair));
            _mm_storeu_si128((__m128i*)(delta+uv+w*h/4),_mm256_extracti128_si256(pair,1));
        }
    }
    return x;
}

// Decode one packed YUV420 correction. Only the scratch frame is written.
// Reject invalid samples before the caller swaps it with the midpoint.
__attribute__((target("avx2")))
static int plz_apply_delta_rows(const plz_refine_job *p,int y){
    const int w=p->width,h=p->height;
    const int8_t *data=(const int8_t *)p->gpu->output;
    const __m128i invalid=_mm_set1_epi8(INT8_MIN);
    // Consume each mapped plane sequentially. Accumulate the invalid
    // marker across both luma rows and chroma before testing once.
    __m128i bad=_mm_setzero_si128();
    for(int c=0;c<3;c++){
        const int width=c?w/2:w;
        const int first=c?y/2:y;
        const int8_t *plane=data+(c?w*h+(c-1)*(w*h/4):0);
        for(int row=first;row<first+(c?1:2);row++){
            const int8_t *codes=plane+row*width;
            const uint8_t *src=p->m->data[c]+row*p->m->linesize[c];
            uint8_t *dst=p->target->data[c]+row*p->target->linesize[c];
            int x=0;
            for(;x+16<=width;x+=16){
                __m128i v=_mm_loadu_si128((const __m128i *)(codes+x));
                bad=_mm_or_si128(bad,_mm_cmpeq_epi8(v,invalid));
                int off=p->scale==4?2*x:x;
                plz_correct16(src+off,dst+off,_mm256_cvtepi8_epi16(v),p->scale);
            }
            // Packed luma is a multiple of 16. Chroma can end in eight codes.
            if(x<width){
                __m128i v=_mm_loadl_epi64((const __m128i *)(codes+x));
                bad=_mm_or_si128(bad,_mm_cmpeq_epi8(v,invalid));
                plz_correct8(p,c,x,row,_mm_cvtepi8_epi16(v));
            }
        }
    }
    return !_mm_movemask_epi8(bad);
}

// A job owns whole pairs of rows, including the shared chroma samples.
// Record invalid output separately so that no partial correction is visible.
static void plz_residual(void *arg,int job,int jobs){
    plz_refine_job *p=arg;
    plz_refinement *r=p->r;
    const int avx2=p->gpu && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2);
    int w=p->width,h=p->height,last=r->net.output,scale=p->scale;
    float kr=p->kr,kb=p->kb,yscale=p->yscale,cscale=p->cscale;
    int first=p->first+2*(p->count*job/jobs),end=p->first+2*(p->count*(job+1)/jobs);
    for(int y=first;y<end;y+=2){
        if(!((y-first)&7) && plz_anvil_expired(p->deadline))return;
        if(p->gpu && p->gpu->delta_flags){
            if(!plz_apply_delta_rows(p,y)){p->invalid[job]=1;return;}
            continue;
        }
        const float *lines[2];
        for(int j=0;j<2;j++)
            lines[j]=p->gpu?p->gpu->output+(size_t)(y+j)*p->gpu->width*3:
                           plz_anvil_row(&r->net,last,y+j)+3;
        int x=avx2?plz_gpu_residual_row(p,lines,y):0;
        if(x<0){p->invalid[job]=1;return;}
        if(p->gpu)for(;x+8<=w;x+=8)
            if(!plz_gpu_residual8(p,lines,x,y)){p->invalid[job]=1;return;}
        for(;x<w;x+=2){
            float u=0,v=0;
            for(int j=0;j<2;j++)for(int i=0;i<2;i++){
                int step=p->gpu?p->gpu->width/2:1;
                const float *raw=lines[j]+(p->gpu?i*3*step+x/2:(x+i)*3);
                float l=kr*raw[0]+(1-kr-kb)*raw[step]+kb*raw[2*step];
                if(!isfinite(l)){p->invalid[job]=1;return;}
                r->delta[(y+j)*w+x+i]=plz_delta(l*yscale,scale);
                u+=raw[2*step]-l;v+=raw[0]-l;
            }
            if(!isfinite(u)||!isfinite(v)){p->invalid[job]=1;return;}
            int uv=w*h+(y/2)*(w/2)+x/2;
            r->delta[uv]=plz_delta(u*cscale/(8*(1-kb)),scale);
            r->delta[uv+w*h/4]=plz_delta(v*cscale/(8*(1-kr)),scale);
        }
    }
}

// Centre the correction on each box. Expand horizontally once per
// input row and reuse both neighbours for the following output rows.
static void plz_expand_row(int16_t *out,const int16_t *in,int width,int samples,int factor){
    for(int x=0;x<width;x++){
        int pos=x-factor/2;
        int left=pos<0?0:pos/factor;
        int right=left+1<samples?left+1:left;
        int weight=pos<0?0:2*(pos%factor)+1;
        out[x]=(int16_t)(in[left]*(2*factor-weight)+in[right]*weight);
    }
}

// Keep interpolation in signed fixed point through the final saturating
// add. The unpack and pack pairs preserve the two independent 128-bit lanes.
__attribute__((target("avx2")))
static int plz_fast_row_avx2(uint8_t *p,int width,const int16_t *a,const int16_t *b,
                             int f,int weight,int shift,int scale){
    __m256i weights=_mm256_set1_epi32((weight<<16)|(2*f-weight));
    __m256i round=_mm256_set1_epi32(2*f*f);
    __m128i bits=_mm_cvtsi32_si128(shift);
    int x=0;
    for(;x+16<=width;x+=16){
        __m256i u=_mm256_loadu_si256((const __m256i*)(a+x));
        __m256i v=_mm256_loadu_si256((const __m256i*)(b+x));
        __m256i lo=_mm256_madd_epi16(_mm256_unpacklo_epi16(u,v),weights);
        __m256i hi=_mm256_madd_epi16(_mm256_unpackhi_epi16(u,v),weights);
        __m256i delta=_mm256_packs_epi32(_mm256_sra_epi32(_mm256_add_epi32(lo,round),bits),
                                         _mm256_sra_epi32(_mm256_add_epi32(hi,round),bits));
        if(scale==4){
            __m256i z=_mm256_add_epi16(_mm256_loadu_si256((const __m256i*)(p+2*x)),delta);
            z=_mm256_min_epi16(_mm256_max_epi16(z,_mm256_setzero_si256()),_mm256_set1_epi16(1023));
            _mm256_storeu_si256((__m256i*)(p+2*x),z);
        }else{
            __m256i z=_mm256_cvtepu8_epi16(_mm_loadu_si128((const __m128i*)(p+x)));
            z=_mm256_add_epi16(z,delta);
            _mm_storeu_si128((__m128i*)(p+x),_mm_packus_epi16(_mm256_castsi256_si128(z),
                                                              _mm256_extracti128_si256(z,1)));
        }
    }
    return x;
}

static void plz_commit_fast(void *arg,int job,int jobs){
    int avx2=av_get_cpu_flags()&AV_CPU_FLAG_AVX2;
    plz_refine_job *ctx=arg;
    AVFrame *m=ctx->m;
    int w=ctx->width,h=ctx->height,f=ctx->factor;
    int16_t (*lines)[4096]=ctx->r->expanded[job];
    for(int c=0;c<3;c++){
        int width=m->width>>!!c,rows=m->height>>!!c,sw=w>>!!c;
        // The even model extent can contain a reflected luma row or
        // column. Clamp the interpolation to actual source boxes.
        int cols=(width+f-1)/f,sh=(rows+f-1)/f;
        const int16_t *d=ctx->r->delta+(c?w*h+(c-1)*w*h/4:0);
        int loaded=-1;
        for(int y=rows*job/jobs;y<rows*(job+1)/jobs;y++){
            int pos=y-f/2,top=pos<0?0:pos/f;
            int bottom=top+1<sh?top+1:top;
            int weight=pos<0?0:2*(pos%f)+1;
            for(int i=top;i<=bottom;i++)if(i>loaded){
                plz_expand_row(lines[i&1],d+i*sw,width,cols,f);
                loaded=i;
            }
            const int16_t *a=lines[top&1],*b=lines[bottom&1];
            uint8_t *p=m->data[c]+y*m->linesize[c];
            int shift=2+2*__builtin_ctz((unsigned)f);
            __m128i weights=_mm_set1_epi32((weight<<16)|(2*f-weight));
            __m128i round=_mm_set1_epi32(2*f*f),bits=_mm_cvtsi32_si128(shift);
            int x=avx2?plz_fast_row_avx2(p,width,a,b,f,weight,shift,ctx->scale):0;
            for(;x+8<=width;x+=8){
                __m128i u=_mm_loadu_si128((const __m128i*)(a+x)),v=_mm_loadu_si128((const __m128i*)(b+x));
                __m128i lo=_mm_madd_epi16(_mm_unpacklo_epi16(u,v),weights);
                __m128i hi=_mm_madd_epi16(_mm_unpackhi_epi16(u,v),weights);
                __m128i delta=_mm_packs_epi32(_mm_sra_epi32(_mm_add_epi32(lo,round),bits),
                                              _mm_sra_epi32(_mm_add_epi32(hi,round),bits));
                __m128i zero=_mm_setzero_si128();
                if(ctx->scale==4){
                    __m128i z=_mm_add_epi16(_mm_loadu_si128((const __m128i*)(p+2*x)),delta);
                    _mm_storeu_si128((__m128i*)(p+2*x),_mm_min_epi16(_mm_max_epi16(z,zero),_mm_set1_epi16(1023)));
                }else{
                    __m128i z=_mm_unpacklo_epi8(_mm_loadl_epi64((const __m128i*)(p+x)),zero);
                    _mm_storel_epi64((__m128i*)(p+x),_mm_packus_epi16(_mm_add_epi16(z,delta),zero));
                }
            }
            for(;x<width;x++){
                int correction=(a[x]*(2*f-weight)+b[x]*weight+2*f*f)>>shift;
                if(ctx->scale==4){
                    int z=((uint16_t*)p)[x]+correction;
                    ((uint16_t*)p)[x]=z<0?0:z>1023?1023:z;
                }else{
                    int z=p[x]+correction;
                    p[x]=z<0?0:z>255?255:z;
                }
            }
        }
    }
}

__attribute__((target("avx2")))
static int plz_commit_row(uint8_t *p,const int16_t *d,int width,int scale){
    int bytes=scale==4?2:1;
    int x=0;
    for(;x+16<=width;x+=16)
        plz_correct16(p+x*bytes,p+x*bytes,_mm256_loadu_si256((const __m256i*)(d+x)),scale);
    return x;
}

static void plz_commit_pair(void *arg,int job,int jobs){
    const int avx2=av_get_cpu_flags()&AV_CPU_FLAG_AVX2;
    plz_refine_job *ctx=arg;
    AVFrame *m=ctx->m;
    int w=m->width,h=m->height,scale=ctx->scale;
    for(int c=0;c<3;c++){
        int rows=h>>!!c,top=rows*job/jobs,limit=rows*(job+1)/jobs;
        const int16_t *d=ctx->r->delta+(c?w*h+(c-1)*w*h/4:0)+top*(w>>!!c);
        for(int y=top;y<limit;y++){
            uint8_t *p=m->data[c]+y*m->linesize[c];
            int x=avx2?plz_commit_row(p,d,w>>!!c,scale):0;
            d+=x;
            for(;x<(w>>!!c);x++,d++){
                if(scale==4){
                    int z=((uint16_t*)p)[x]+*d;
                    ((uint16_t*)p)[x]=z<0?0:z>1023?1023:z;
                }else{
                    int z=p[x]+*d;
                    p[x]=z<0?0:z>255?255:z;
                }
            }
        }
    }
}

static AVFrame *plz_motion_buffer(AVFrame **slot,const AVFrame *m){
    AVFrame *f=*slot;
    if(!f || f->width!=m->width || f->height!=m->height || f->format!=m->format || !av_frame_is_writable(f)){
        av_frame_free(slot);
        f=*slot=av_frame_alloc();
        if(!f)return NULL;
        f->format=m->format;f->width=m->width;f->height=m->height;
        if(av_frame_get_buffer(f,32)<0){av_frame_free(slot);return NULL;}
    }
    f->pts=m->pts;f->colorspace=m->colorspace;f->color_range=m->color_range;f->color_trc=m->color_trc;
    return f;
}

static int plz_refine(plz_refinement *r,const AVFrame *a,const AVFrame *b,AVFrame **middle,int64_t deadline,plz_compute *gpu,int quality,int factor){
    AVFrame *m=*middle;
    const int w=plz_anvil_extent(m->width,factor),h=plz_anvil_extent(m->height,factor);
    const int pw=(w+15)&~15,ph=(h+15)&~15;
    if(plz_anvil_expired(deadline))return PLZ_REFINE_DEADLINE;
    if(gpu && gpu->prepare){
        int prepared=gpu->prepare(gpu,quality,pw,ph,deadline,av_gettime_relative);
        if(prepared!=PLZ_REFINE_APPLIED)return prepared;
        if(!plz_compute_matches(gpu,quality,pw,ph))return PLZ_REFINE_UNAVAILABLE;
    }else if(gpu && !plz_compute_matches(gpu,quality,pw,ph))return PLZ_REFINE_UNAVAILABLE;
    if(plz_anvil_expired(deadline))return PLZ_REFINE_DEADLINE;
    if(!gpu && !plz_anvil_size(&r->net,pw,ph))return PLZ_REFINE_UNAVAILABLE;
    if(plz_anvil_expired(deadline))return PLZ_REFINE_DEADLINE;
    // Complete AVX2 groups can apply RGB residuals as they are decoded,
    // avoiding a full-frame signed delta write and subsequent read.
    AVFrame *target=NULL;
    if(gpu && factor==1 && !(w&15) && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2))
        target=plz_motion_buffer(&r->corrected,m);
    if(!target){
        av_fast_malloc(&r->delta,&r->capacity,(size_t)w*h*3/2*sizeof(*r->delta));
        if(!r->delta)return PLZ_REFINE_UNAVAILABLE;
    }
    int full=b->color_range==AVCOL_RANGE_JPEG,scale=b->format==AV_PIX_FMT_YUV420P10LE?4:1;
    int hd=b->colorspace==AVCOL_SPC_BT709 || (b->colorspace==AVCOL_SPC_UNSPECIFIED && b->height>=720);
    float kr=hd?.2126f:.299f,kb=hd?.0722f:.114f,yscale=full?255:219,cscale=full?255:224;
    plz_refine_job job={.r=r,.a=a,.b=b,.m=m,.target=target,.kr=kr,.kb=kb,.yscale=yscale,.cscale=cscale,
                        .black=full?0:16,.scale=scale,.gpu=gpu,.width=w,.height=h,.factor=factor,.deadline=deadline};
    if(gpu){
        // Both input alignment and final correction touch the full frame.
        if(!r->net.pool && m->height>=480)
            avpriv_slicethread_create(&r->net.pool,&r->net,plz_anvil_rows,NULL,8);
        // Reflection and reduced-resolution inference keep the RGB path.
        gpu->pair_format=gpu->accepts_yuv && factor==1 && a->width==pw && a->height==ph &&
                         (av_get_cpu_flags()&AV_CPU_FLAG_AVX2)
                         ?(hd?PLZ_PAIR_709:PLZ_PAIR_601)|(full?PLZ_FULL:0)|(scale==4?PLZ_TEN:0):PLZ_PAIR_RGB;
        gpu->delta_flags=target && gpu->pair_format && gpu->accepts_delta
                         ?PLZ_DELTA:0;
        if(r->pending_blend && !gpu->pair_format)return PLZ_REFINE_UNAVAILABLE;
        job.count=ph;
        plz_prepare_input(&job);
        r->pending_blend=0;
        if(plz_anvil_expired(deadline))return PLZ_REFINE_DEADLINE;
        int result=gpu->run(gpu,deadline,av_gettime_relative);
        if(plz_anvil_expired(deadline) || result==PLZ_REFINE_DEADLINE)return PLZ_REFINE_DEADLINE;
        if(result!=PLZ_REFINE_APPLIED)return PLZ_REFINE_UNAVAILABLE;
        job.count=h/2;
        if(r->net.pool && gpu->delta_flags && h>=480)
            plz_anvil_jobs(&r->net,plz_residual,&job,PLZ_FLOW_BANDS);
        else plz_anvil_phase(&r->net,plz_residual,&job,job.count);
        for(int i=0;i<PLZ_FLOW_BANDS;i++)if(job.invalid[i])return PLZ_REFINE_UNAVAILABLE;
    }else for(int step=1;step<=r->net.steps;step++){
        if(plz_anvil_expired(deadline))return PLZ_REFINE_DEADLINE;
        const int *begin=r->net.stop[step-1],*end=r->net.stop[step];
        job.first=begin[0];job.count=end[0]-job.first;
        plz_prepare_input(&job);
        if(!plz_anvil_run(&r->net,step,deadline) || plz_anvil_expired(deadline))
            return PLZ_REFINE_DEADLINE;
        int last=r->net.output;
        job.first=begin[last];
        job.count=((end[last]<h?end[last]:h)-job.first)/2;
        plz_anvil_phase(&r->net,plz_residual,&job,job.count);
        for(int i=0;i<8;i++)if(job.invalid[i])return PLZ_REFINE_UNAVAILABLE;
    }
    // Commit all planes together. An interrupted graph leaves the
    // confidence midpoint untouched and its scratch is reused next time.
    if(plz_anvil_expired(deadline))return PLZ_REFINE_DEADLINE;
    if(target){
        r->corrected=m;
        *middle=target;
    }else plz_anvil_phase(&r->net,factor==1?plz_commit_pair:plz_commit_fast,&job,m->height/2);
    return PLZ_REFINE_APPLIED;
}

typedef struct {
    const AVFrame *a,*b;
    AVFrame *m;
    plz_refinement *r;
    int tiles[PLZ_FLOW_BANDS],poor[PLZ_FLOW_BANDS];
    int cpu_flags,pixel,blend_only;
} plz_flow_job;

typedef struct {
    plz_flow_job work;
    void (*stage)(void *,int,int);
    void *stage_context;
    plz_compute *compute;
    int enabled, queued, anvil_used, anvil_deadline, anvil_cooldown, quality, backoff, anvil_skipped, anvil_factor;
    int anvil_gpu, anvil_unavailable, pixel_used, retried_setup;
    plz_anvil_fast_policy fast;
    AVSliceThread *workers;
    plz_refinement *refine;
    AVFrame *previous,*middle;
    int64_t last;
} plz_motion;

static void plz_motion_reset(plz_motion *s){
    if(s->workers)avpriv_slicethread_free(&s->workers);
    av_frame_free(&s->previous);av_frame_free(&s->middle);
    if(s->refine){
        plz_anvil_free(&s->refine->net);
        av_frame_free(&s->refine->corrected);
        av_free(s->refine->delta);
        av_freep(&s->refine);
    }
    s->compute=NULL;
    s->fast=(plz_anvil_fast_policy){0};
    s->pixel_used=s->anvil_gpu=s->anvil_unavailable=s->anvil_factor=0;
    s->queued=s->anvil_skipped=s->anvil_used=s->anvil_deadline=s->anvil_cooldown=s->backoff=s->retried_setup=0;
}

static unsigned plz_weight(int zero,int best,int second,int motion){
    const float x[]={zero/1024.f,best/1024.f,second/1024.f,motion/8.f};
    float sum=plz_offset[0];
    for(int i=0;i<12;i++){
        float z=plz_bias[i];
        for(int j=0;j<4;j++)z+=x[j]*plz_inputs[4*i+j];
        if(z>0)sum+=plz_outputs[i]*z;
    }
    return sum<0?0:sum>=1?256:(unsigned)(sum*256+.5f);
}

static inline int plz_sad(const AVFrame *a,const AVFrame *b,int x,int y,int dx,int dy){
    int sad=0;
    if(b->format==AV_PIX_FMT_YUV420P10LE){
        for(int j=2;j<16;j+=4){
            const uint16_t *p=(const uint16_t*)(a->data[0]+(y+j-dy)*a->linesize[0])+x-dx;
            const uint16_t *q=(const uint16_t*)(b->data[0]+(y+j+dy)*b->linesize[0])+x+dx;
            for(int i=2;i<16;i+=4)sad+=abs(p[i]-q[i]);
        }
        return (sad+2)>>2;
    }
    for(int j=2;j<16;j+=4){
        const uint8_t *p=a->data[0]+(y+j-dy)*a->linesize[0]+x-dx;
        const uint8_t *q=b->data[0]+(y+j+dy)*b->linesize[0]+x+dx;
        for(int i=2;i<16;i+=4)sad+=abs(p[i]-q[i]);
    }
    return sad;
}

// Compare dx=-4..3 in parallel. A advances in the opposite direction
// to B, so reverse its eight samples before accumulating the SAD. The
// final column stays scalar to avoid reads outside tightly packed rows.
static inline void plz_sad_row(const AVFrame *a,const AVFrame *b,int x,int y,int dy,uint16_t costs[9]){
    int ten=b->format==AV_PIX_FMT_YUV420P10LE;
    __m128i sum=_mm_setzero_si128();
    int edge=0;
    for(int j=2;j<16;j+=4){
        const uint8_t *p=a->data[0]+(y+j-dy)*a->linesize[0];
        const uint8_t *q=b->data[0]+(y+j+dy)*b->linesize[0];
        for(int i=x+2;i<x+16;i+=4){
            __m128i left,right;
            if(ten){
                edge+=abs(((const uint16_t*)p)[i-4]-((const uint16_t*)q)[i+4]);
                left=_mm_loadu_si128((const __m128i*)(p+2*(i-3)));
                right=_mm_loadu_si128((const __m128i*)(q+2*(i-4)));
            }else{
                edge+=abs(p[i-4]-q[i+4]);
                left=_mm_unpacklo_epi8(_mm_loadl_epi64((const __m128i*)(p+i-3)),_mm_setzero_si128());
                right=_mm_unpacklo_epi8(_mm_loadl_epi64((const __m128i*)(q+i-4)),_mm_setzero_si128());
            }
            left=_mm_shufflelo_epi16(left,0x1b);
            left=_mm_shufflehi_epi16(left,0x1b);
            left=_mm_shuffle_epi32(left,_MM_SHUFFLE(1,0,3,2));
            __m128i diff=_mm_sub_epi16(left,right);
            sum=_mm_add_epi16(sum,_mm_max_epi16(diff,_mm_sub_epi16(_mm_setzero_si128(),diff)));
        }
    }
    // Sixteen differences of at most 1023 fit in each lane.
    if(ten)sum=_mm_srli_epi16(_mm_add_epi16(sum,_mm_set1_epi16(2)),2);
    _mm_storeu_si128((__m128i*)costs,sum);
    costs[8]=(uint16_t)(ten?(edge+2)>>2:edge);
}

// Each half of a 256-bit load covers eight candidates for a sample
// eight pixels apart from its partner. Reverse A within each half.
// The ninth displacement uses every fourth word of two overlapping
// windows. Align those words within each 64-bit lane before summing.
__attribute__((target("avx2")))
static void plz_sad_row_avx2(const AVFrame *a,const AVFrame *b,int x,int y,int dy,uint16_t costs[9]){
    const int ten=b->format==AV_PIX_FMT_YUV420P10LE;
    const __m256i reverse=_mm256_broadcastsi128_si256(
        _mm_setr_epi8(14,15,12,13,10,11,8,9,6,7,4,5,2,3,0,1));
    __m256i sum=_mm256_setzero_si256();
    __m256i edge=_mm256_setzero_si256();
    for(int j=2;j<16;j+=4){
        const uint8_t *p=a->data[0]+(y+j-dy)*a->linesize[0];
        const uint8_t *q=b->data[0]+(y+j+dy)*b->linesize[0];
        __m256i l4,r4;
        if(ten){
            l4=_mm256_loadu_si256((const __m256i*)((const uint16_t*)p+x-2));
            r4=_mm256_loadu_si256((const __m256i*)((const uint16_t*)q+x+3));
        }else{
            l4=_mm256_cvtepu8_epi16(_mm_loadu_si128((const __m128i*)(p+x-2)));
            r4=_mm256_cvtepu8_epi16(_mm_loadu_si128((const __m128i*)(q+x+3)));
        }
        edge=_mm256_add_epi16(edge,_mm256_abs_epi16(_mm256_sub_epi16(l4,_mm256_srli_epi64(r4,48))));
        for(int i=x+2;i<x+8;i+=4){
            __m256i left,right;
            if(ten){
                const uint16_t *l=(const uint16_t*)p+i,*r=(const uint16_t*)q+i;
                left=_mm256_loadu_si256((const __m256i*)(l-3));
                right=_mm256_loadu_si256((const __m256i*)(r-4));
            }else{
                left=_mm256_cvtepu8_epi16(_mm_loadu_si128((const __m128i*)(p+i-3)));
                right=_mm256_cvtepu8_epi16(_mm_loadu_si128((const __m128i*)(q+i-4)));
            }
            left=_mm256_shuffle_epi8(left,reverse);
            sum=_mm256_add_epi16(sum,_mm256_abs_epi16(_mm256_sub_epi16(left,right)));
        }
    }
    __m128i total=_mm_add_epi16(_mm256_castsi256_si128(sum),_mm256_extracti128_si256(sum,1));
    if(ten)total=_mm_srli_epi16(_mm_add_epi16(total,_mm_set1_epi16(2)),2);
    _mm_storeu_si128((__m128i*)costs,total);
    __m128i ends=_mm_add_epi16(_mm256_castsi256_si128(edge),_mm256_extracti128_si256(edge,1));
    int last=_mm_extract_epi16(ends,0)+_mm_extract_epi16(ends,4);
    costs[8]=(uint16_t)(ten?(last+2)>>2:last);
}

// PHMINPOSUW chooses the first minimum, preserving left-to-right ties.
// Only a row that can change confidence needs a second reduction.
__attribute__((target("avx2")))
static void plz_search_avx2(const AVFrame *a,const AVFrame *b,int x,int y,
                            int *best,int *second,int *dx,int *dy){
    const __m128i columns=_mm_setr_epi16(0,1,2,3,4,5,6,7);
    for(int u=-4;u<=4;u++){
        uint16_t costs[9];
        plz_sad_row_avx2(a,b,x,y,u,costs);
        // Zero displacement already starts as the best candidate.
        __m128i row=_mm_loadu_si128((const __m128i*)costs);
        if(!u)row=_mm_insert_epi16(row,4096,4);
        __m128i first=_mm_minpos_epu16(row);
        int cost=_mm_extract_epi16(first,0);
        if(cost<*second){
            int index=_mm_extract_epi16(first,1);
            if(cost<*best){
                __m128i mask=_mm_cmpeq_epi16(columns,_mm_set1_epi16(index));
                int runner=_mm_extract_epi16(_mm_minpos_epu16(_mm_or_si128(row,mask)),0);
                *second=runner<*best?runner:*best;
                *best=cost;*dx=index-4;*dy=u;
            }else *second=cost;
        }
        int edge=costs[8];
        if(edge<*best){*second=*best;*best=edge;*dx=4;*dy=u;}
        else if(edge<*second)*second=edge;
    }
}

// Reverse eight horizontal candidates in one byte shuffle. Keep dx=4
// separate so a search touching the frame edge never reads padding.
__attribute__((target("ssse3")))
static void plz_sad_row_ssse3(const AVFrame *a,const AVFrame *b,int x,int y,int dy,uint16_t costs[9]){
    const int ten=b->format==AV_PIX_FMT_YUV420P10LE;
    const __m128i reverse=_mm_setr_epi8(14,15,12,13,10,11,8,9,6,7,4,5,2,3,0,1);
    const __m128i expand=_mm_setr_epi8(7,-1,6,-1,5,-1,4,-1,3,-1,2,-1,1,-1,0,-1);
    __m128i sum=_mm_setzero_si128();
    int edge=0;
    for(int j=2;j<16;j+=4){
        const uint8_t *p=a->data[0]+(y+j-dy)*a->linesize[0];
        const uint8_t *q=b->data[0]+(y+j+dy)*b->linesize[0];
        for(int i=x+2;i<x+16;i+=4){
            __m128i left,right;
            if(ten){
                edge+=abs(((const uint16_t*)p)[i-4]-((const uint16_t*)q)[i+4]);
                left=_mm_shuffle_epi8(_mm_loadu_si128((const __m128i*)(p+2*(i-3))),reverse);
                right=_mm_loadu_si128((const __m128i*)(q+2*(i-4)));
            }else{
                edge+=abs(p[i-4]-q[i+4]);
                left=_mm_shuffle_epi8(_mm_loadl_epi64((const __m128i*)(p+i-3)),expand);
                right=_mm_unpacklo_epi8(_mm_loadl_epi64((const __m128i*)(q+i-4)),_mm_setzero_si128());
            }
            sum=_mm_add_epi16(sum,_mm_abs_epi16(_mm_sub_epi16(left,right)));
        }
    }
    if(ten)sum=_mm_srli_epi16(_mm_add_epi16(sum,_mm_set1_epi16(2)),2);
    _mm_storeu_si128((__m128i*)costs,sum);
    costs[8]=(uint16_t)(ten?(edge+2)>>2:edge);
}

// Pair the two predictions for each pixel and accumulate in 32 bits.
// One final rounding step gives the same result as the scalar path.
static inline __m128i plz_blend8(__m128i still,__m128i warp,unsigned weight){
    __m128i factors=_mm_set1_epi32((weight<<16)|(256-weight));
    __m128i lo=_mm_madd_epi16(_mm_unpacklo_epi16(still,warp),factors);
    __m128i hi=_mm_madd_epi16(_mm_unpackhi_epi16(still,warp),factors);
    __m128i round=_mm_set1_epi32(256);
    return _mm_packs_epi32(_mm_srli_epi32(_mm_add_epi32(lo,round),9),
                           _mm_srli_epi32(_mm_add_epi32(hi,round),9));
}

static void plz_motion_rows(void *arg,int job,int jobs){
    plz_flow_job *ctx=arg;
    const AVFrame *a=ctx->a,*b=ctx->b;
    AVFrame *m=ctx->m;
    plz_refinement *r=ctx->r;
    int tiles=0,poor=0;
    int rows=(b->height+15)/16;
    for(int y=16*(rows*job/jobs);y<16*(rows*(job+1)/jobs);y+=16)for(int x=0;x<b->width;x+=16){
        int dx=0,dy=0;
        unsigned w=0;
        if(ctx->blend_only){
            plz_flow flow=r->field[(y/16)*(b->width/16)+x/16];
            dx=flow.dx;dy=flow.dy;w=flow.confidence;
        }else if(x>=4 && y>=4 && x+20<=b->width && y+20<=b->height){
            int zero=plz_sad(a,b,x,y,0,0),best=zero,second=4096;
            if(zero>32){
                if(ctx->cpu_flags&AV_CPU_FLAG_AVX2)
                    plz_search_avx2(a,b,x,y,&best,&second,&dx,&dy);
                else for(int u=-4;u<=4;u++){
                    uint16_t costs[9];
                    if(ctx->cpu_flags&AV_CPU_FLAG_SSSE3)plz_sad_row_ssse3(a,b,x,y,u,costs);
                    else plz_sad_row(a,b,x,y,u,costs);
                    // Keep the original tie order and runner-up confidence.
                    for(int v=-4;v<=4;v++){
                        if(!u && !v)continue;
                        int err=costs[v+4];
                        if(err<best){second=best;best=err;dx=v;dy=u;}
                        else if(err<second)second=err;
                    }
                }
                w=plz_weight(zero,best,second,abs(dx)+abs(dy));
            }
            ++tiles;
            if(best>16*28)++poor;
        }
        if(r && !ctx->blend_only){
            r->field[(y/16)*((b->width+15)/16)+x/16]=(plz_flow){dx,dy,w};
            if(r->pending_blend)continue;
        }
        for(int c=0;c<3;c++){
            int sub=!!c;
            int ox=x>>sub,oy=y>>sub,maxx=b->width>>sub,maxy=b->height>>sub;
            int sx=dx/(1<<sub),sy=dy/(1<<sub),side=16>>sub;
            for(int j=oy;j<oy+side && j<maxy;j++){
                const uint8_t *p=a->data[c]+j*a->linesize[c],*q=b->data[c]+j*b->linesize[c];
                const uint8_t *l=p-sy*a->linesize[c],*r=q+sy*b->linesize[c];
                uint8_t *out=m->data[c]+j*m->linesize[c];
                int end=ox+side<maxx?ox+side:maxx;
                if(b->format==AV_PIX_FMT_YUV420P10LE){
                    const uint16_t *aa=(const uint16_t*)p,*bb=(const uint16_t*)q;
                    const uint16_t *al=(const uint16_t*)l,*br=(const uint16_t*)r;
                    uint16_t *dst=(uint16_t*)out;
                    int i=ox;
                    for(;i+8<=end;i+=8){
                        __m128i A=_mm_loadu_si128((const __m128i*)(aa+i));
                        __m128i B=_mm_loadu_si128((const __m128i*)(bb+i));
                        __m128i v=_mm_avg_epu16(A,B);
                        if((w || ctx->pixel) && (sx || sy)){
                            __m128i L=_mm_loadu_si128((const __m128i*)(al+i-sx));
                            __m128i R=_mm_loadu_si128((const __m128i*)(br+i+sx));
                            v=ctx->pixel?plz_pixel8(A,B,L,R,w,1):plz_blend8(_mm_add_epi16(A,B),_mm_add_epi16(L,R),w);
                        }
                        _mm_storeu_si128((__m128i*)(dst+i),v);
                    }
                    for(;i<end;i++){
                        unsigned still=aa[i]+bb[i],warp=al[i-sx]+br[i+sx];
                        dst[i]=ctx->pixel?plz_pixel(aa[i],bb[i],al[i-sx],br[i+sx],w,1):(still*(256-w)+warp*w+256)>>9;
                    }
                    continue;
                }
                int i=ox;
                for(;i+8<=end;i+=8){
                    __m128i A=_mm_loadl_epi64((const __m128i*)(p+i));
                    __m128i B=_mm_loadl_epi64((const __m128i*)(q+i));
                    __m128i v=_mm_avg_epu8(A,B);
                    if((w || ctx->pixel) && (sx || sy)){
                        __m128i L=_mm_loadl_epi64((const __m128i*)(l+i-sx));
                        __m128i R=_mm_loadl_epi64((const __m128i*)(r+i+sx));
                        __m128i zero=_mm_setzero_si128();
                        __m128i still=_mm_add_epi16(_mm_unpacklo_epi8(A,zero),_mm_unpacklo_epi8(B,zero));
                        __m128i warp=_mm_add_epi16(_mm_unpacklo_epi8(L,zero),_mm_unpacklo_epi8(R,zero));
                        __m128i blend=ctx->pixel?plz_pixel8(_mm_unpacklo_epi8(A,zero),_mm_unpacklo_epi8(B,zero),
                                _mm_unpacklo_epi8(L,zero),_mm_unpacklo_epi8(R,zero),w,0):plz_blend8(still,warp,w);
                        v=_mm_packus_epi16(blend,zero);
                    }
                    _mm_storel_epi64((__m128i*)(out+i),v);
                }
                for(;i<end;i++){
                    unsigned still=p[i]+q[i],warp=l[i-sx]+r[i+sx];
                    out[i]=ctx->pixel?plz_pixel(p[i],q[i],l[i-sx],r[i+sx],w,0):(uint8_t)((still*(256-w)+warp*w+256)>>9);
                }
            }
        }
    }
    ctx->tiles[job]=tiles;ctx->poor[job]=poor;
}

static void plz_motion_worker(void *arg,int job,int thread,int jobs,int threads){
    (void)thread;(void)threads;
    plz_motion *s=arg;
    s->stage(s->stage_context,job,jobs);
}

// Snapshot and search are sequential. Reuse one worker pool per decoder.
// Slice execution joins every job before the caller releases its context.
static void plz_motion_stage(plz_motion *s,int height,void (*stage)(void *,int,int),void *context){
    // A decoder never runs snapshot, motion search and inference at
    // the same time. Hand off the 24 bands to the model pool once it
    // exists, including during cooldown and rejected GPU submissions.
    if(height>=480 && s->refine && s->refine->net.pool){
        plz_anvil *net=&s->refine->net;
        if(s->workers)avpriv_slicethread_free(&s->workers);
        plz_anvil_jobs(net,stage,context,PLZ_FLOW_BANDS);
        return;
    }
    if(height>=480 && !s->workers)
        avpriv_slicethread_create(&s->workers,s,plz_motion_worker,NULL,height>=2160?6:4);
    if(!s->workers || height<480){
        stage(context,0,1);
        return;
    }
    s->stage=stage;
    s->stage_context=context;
    avpriv_slicethread_execute(s->workers,PLZ_FLOW_BANDS,0);
    s->stage=NULL;
    s->stage_context=NULL;
}

static int plz_interpolate(plz_motion *s,const AVFrame *b,int64_t pts,int64_t started){
    s->pixel_used=s->anvil_gpu=s->anvil_unavailable=0;
    s->anvil_skipped=s->anvil_used=s->anvil_deadline=s->anvil_factor=0;
    if(!s->enabled)return 0;
    if(pts==AV_NOPTS_VALUE || (b->format!=AV_PIX_FMT_YUV420P && b->format!=AV_PIX_FMT_YUV420P10LE) ||
       b->width>4096 || b->height>2160 || b->width<32 || b->height<32 ||
       ((b->width|b->height)&1) || b->decode_error_flags || (b->flags&AV_FRAME_FLAG_CORRUPT)){
        plz_motion_reset(s);return 0;
    }
    AVFrame *a=s->previous;
    int64_t prev=s->last;
    s->previous=av_frame_clone(b);s->last=pts;
    int ok=0;
    if(!a || !s->previous || a->format!=b->format || a->color_trc!=b->color_trc ||
       a->color_range!=b->color_range || a->colorspace!=b->colorspace || a->width!=b->width || a->height!=b->height || pts<=prev ||
       (uint64_t)pts-(uint64_t)prev<32000 || (uint64_t)pts-(uint64_t)prev>51000){
        s->anvil_cooldown=s->backoff=s->retried_setup=0;
        s->fast=(plz_anvil_fast_policy){0};
        goto done;
    }
    const int64_t deadline=started?started+(pts-prev):0;
    AVFrame *m=plz_motion_buffer(&s->middle,b);
    if(!m)goto done;
    m->pts=prev+(pts-prev)/2;
    const int pixel=s->quality==PLZ_PIXEL_QUALITY;
    const int eligible=!pixel && s->quality &&
        b->color_trc!=AVCOL_TRC_SMPTE2084 && b->color_trc!=AVCOL_TRC_ARIB_STD_B67 &&
        b->colorspace!=AVCOL_SPC_BT2020_NCL && b->colorspace!=AVCOL_SPC_BT2020_CL;
    const int try_anvil=eligible && !s->anvil_cooldown;
    // During ANVIL backoff keep learned blending at source resolution.
    // Never change the base picture used by a real ANVIL attempt.
    const int pixel_blend=pixel || (eligible && s->anvil_cooldown);
    if(try_anvil && !s->refine && !plz_anvil_expired(deadline))
        s->refine=av_mallocz(sizeof(*s->refine));
    // Both ANVIL models target SDR. Preserve HDR transfer and gamut
    // through the full-resolution motion confidence path.
    s->work=(plz_flow_job){.a=a,.b=b,.m=m,.r=try_anvil?s->refine:NULL,
                           .pixel=pixel_blend,.cpu_flags=av_get_cpu_flags()};
    // Aligned full-size GPU input already computes the two weighted
    // predictions. Avoid reading the same decoder planes twice per pair.
    if(s->work.r)s->work.r->pending_blend=s->compute && s->compute->accepts_yuv &&
        (s->quality<=2 || s->quality==PLZ_ANVIL_COMPACT_QUALITY) &&
        !((b->width|b->height)&15) && (s->work.cpu_flags&AV_CPU_FLAG_AVX2);
    plz_motion_stage(s,b->height,plz_motion_rows,&s->work);
    int tiles=0,poor=0;
    for(int i=0;i<PLZ_FLOW_BANDS;i++){tiles+=s->work.tiles[i];poor+=s->work.poor[i];}
    // Treat a widespread matching failure as an edit, not a pan.
    ok=tiles && poor*3<tiles;
    if(!ok && s->work.r)s->work.r->pending_blend=0;
    s->pixel_used=ok && pixel_blend;
    if(ok && eligible && s->anvil_cooldown){
        --s->anvil_cooldown;
        s->anvil_skipped=1;
    }
    if(ok && try_anvil){
        int result=PLZ_REFINE_UNAVAILABLE;
        int medium=s->quality==2 || s->quality==4;
        int compact=s->quality==PLZ_ANVIL_COMPACT_QUALITY;
        int modelQuality=compact?PLZ_ANVIL_COMPACT_QUALITY:medium?2:1;
        int baseFactor=plz_anvil_factor(s->quality,m->width,m->height);
        int fast=plz_anvil_fast_mode(s->quality);
        int factor=fast?plz_anvil_fast_factor(&s->fast,baseFactor):baseFactor;
        s->anvil_factor=factor;
        plz_refinement *r=s->refine;
        int motion_late=plz_anvil_expired(deadline);
        if(motion_late)result=PLZ_REFINE_DEADLINE;
        if(r){
            if(!motion_late && s->compute){
                result=plz_refine(r,a,b,&s->middle,deadline,s->compute,modelQuality,factor);
                // Release borrowed GPU ranges after the final CPU reader,
                // including invalid output, deadline and allocation failures.
                if(s->compute->end_frame)s->compute->end_frame(s->compute);
                // A rejected dispatch may still succeed through CPU fallback.
                s->anvil_gpu=result==PLZ_REFINE_APPLIED;
            }
            // A deadline or refused GPU lease before packing still needs
            // the ordinary confidence picture. Reuse the completed search.
            if(r->pending_blend){
                r->pending_blend=0;
                s->work.blend_only=1;
                plz_motion_stage(s,b->height,plz_motion_rows,&s->work);
            }
            if(result==PLZ_REFINE_UNAVAILABLE && !plz_anvil_expired(deadline) &&
               plz_anvil_open(&r->net,compact?&plz_l:medium?&plz_m:&plz_s,
                              compact?PLZ_ANVIL_L_PATH:medium?PLZ_ANVIL_M_PATH:PLZ_ANVIL_PATH))
                result=plz_refine(r,a,b,&s->middle,deadline,NULL,modelQuality,factor);
        }
        if(result==PLZ_REFINE_UNAVAILABLE && plz_anvil_expired(deadline))result=PLZ_REFINE_DEADLINE;
        s->anvil_unavailable=result==PLZ_REFINE_UNAVAILABLE;
        s->anvil_used=result==PLZ_REFINE_APPLIED;
        int setup_late=result==PLZ_REFINE_SESSION_READY_LATE;
        s->anvil_deadline=setup_late || result==PLZ_REFINE_DEADLINE;
        int missed=s->anvil_deadline || (s->anvil_used && plz_anvil_expired(deadline));
        // A one-time setup cost says nothing about inference speed. Keep
        // this missed frame in telemetry and retry the same graph once.
        // Repeated session eviction must still trigger normal backoff.
        if(setup_late && !s->retried_setup){
            s->retried_setup=1;
            s->fast.on_time=0;
        }else if(missed){
            // Retry the smaller graph on the next pair. Only throttle when
            // there is no cheaper graph left or motion alone ran out of time.
            int reduced=fast && factor<baseFactor*4 && r &&
                        !motion_late;
            if(fast)plz_anvil_fast_miss(&s->fast,baseFactor);
            s->backoff=reduced?0:!fast || s->backoff>=12?24:s->backoff?2*s->backoff:1;
            s->anvil_cooldown=s->backoff;
        }else if(s->anvil_unavailable){
            // Do not reopen missing weights or a failed provider on every pair.
            s->anvil_cooldown=24;
        }else if(s->anvil_used){
            s->retried_setup=0;
            s->backoff=0;
            if(fast){
                int64_t elapsed=started?av_gettime_relative()-started:0;
                plz_anvil_fast_applied(&s->fast,baseFactor,elapsed,pts-prev);
            }
        }
    }
done:
    av_frame_free(&a);return ok;
}
