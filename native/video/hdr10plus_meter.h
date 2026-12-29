// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the embedded TV C renderer and the Android C++ decoder.
// Only limited-range BT.2020 NCL PQ pictures, after all pixel transforms.
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>

struct pz_hdr_statistics {
    uint32_t maxScl[3], average, percentile[9], fraction;
};
static const unsigned pz_hdr_percentages[9]={1,5,10,25,50,75,90,95,99};

static inline double pz_hdr_nits(double code) {
    double p=pow(fmin(1.,fmax(code,0.)),32./2523.);
    return 10000.*pow(fmax(p-3424./4096.,0.)/(2413./128.-2392./128.*p),16384./2610.);
}
static inline void pz_hdr_lut(unsigned linear[4096]) {
    for (unsigned i=0;i<4096;++i) linear[i]=(unsigned)lround(pz_hdr_nits(i/4095.)*10.);
}

static inline int pz_hdr_bin(int value) {
    int bin=(value+2048)>>12;
    return bin<0 ? 0 : bin>4095 ? 4095 : bin;
}
static inline int pz_hdr_max(int a, int b) { return a>b?a:b; }
static inline int pz_hdr_sample(bool p010, const uint8_t* p) {
    return (p[0]+(p[1]<<8))>>(p010?6:0);
}
static inline bool pz_hdr_valid(bool p010,const uint8_t *const planes[],const int pitch[],int w,int h) {
    if (!planes || !pitch || w < 2 || h < 2 || w > 8192 || h > 4320 || (w | h) & 1) return false;
    for (int i=0; i<3; ++i)
        if (!planes[i] || pitch[i] < (i && !p010 ? w : 2*w) || pitch[i] > 65536) return false;
    return true;
}

// Application v1 uses wire labels 5 and 10 for DistributionY99 and
// DistributionY100nit. Measure linear BT.2020 luminance, not Y' or MaxRGB.
// Keep just the largest floor(N / 10000) + 1 samples (including zeroes).
// One bounded min-heap per worker preserves the exact nearest-rank result
// across bands, without clearing a 100001-bin histogram for every frame.
struct pz_hdr_luminance {
    unsigned top[8192*4320/10000+1];
    unsigned count, above100;
};
static inline void pz_hdr_keep(struct pz_hdr_luminance *y,unsigned value,unsigned repeats) {
    while (repeats-- && value>y->top[0]) {
        unsigned i=0;
        for (unsigned j=1;j<y->count;j=2*i+1) {
            if (j+1<y->count && y->top[j+1]<y->top[j]) ++j;
            if (value<=y->top[j]) break;
            y->top[i]=y->top[j];
            i=j;
        }
        y->top[i]=value;
    }
}
static inline void pz_hdr_merge_y(struct pz_hdr_luminance *y,const struct pz_hdr_luminance *other) {
    y->above100+=other->above100;
    for (unsigned i=0;i<other->count;++i) pz_hdr_keep(y,other->top[i],1);
}
static inline void pz_hdr_light(struct pz_hdr_luminance *y,unsigned r,unsigned g,unsigned b,unsigned count) {
    // Channels are in tenths of a nit. The BT.2020 weighted sum fits uint32_t.
    unsigned light=2627*r+6780*g+593*b;
    y->above100+=light>10000000 ? count : 0;
    pz_hdr_keep(y,(light+5000)/10000,count);
}

static inline void pz_hdr_meter_pixel(struct pz_hdr_luminance *y,const unsigned linear[],
                                      int level,int red,int green,int blue,int offset,
                                      unsigned bins[],unsigned count) {
    unsigned code=pz_hdr_bin(level*19147+offset);
    bins[code]+=count;
    unsigned max_rgb=linear[code];
    if (max_rgb<=1000 && max_rgb<=y->top[0]) return;
    int base=(level-64)*19147;
    pz_hdr_light(y,linear[pz_hdr_bin(base+red)],linear[pz_hdr_bin(base+green)],
                 linear[pz_hdr_bin(base+blue)],count);
}

// Fast path for flat picture areas (including black bars). Check every word
// before folding an 8x2 region into a single histogram update. No alignment,
// row padding, plane aliasing or pixel subsampling assumptions.
static inline bool pz_hdr_same4(const uint8_t *p) {
    uint64_t words;
    memcpy(&words,p,sizeof(words));
    return words==(words&65535)*UINT64_C(0x0001000100010001);
}
static inline bool pz_hdr_flat(const uint8_t *top,const uint8_t *bottom,const uint8_t *u,
                               const uint8_t *v,bool p010) {
    if (!pz_hdr_same4(top) || memcmp(top,top+8,8) || memcmp(top,bottom,8) ||
        memcmp(top,bottom+8,8)) return false;
    if (!p010) return pz_hdr_same4(u) && pz_hdr_same4(v);
    // The V view may end at the last sample with no trailing bytes.
    for (int i=4;i<=12;i+=4)
        if (memcmp(u,u+i,2) || memcmp(v,v+i,2)) return false;
    return true;
}

// Groups of four 2x2 blocks. Compute the channel maxima in parallel,
// then scatter the sixteen bins. GCC and Clang both implement these
// fixed-size vector operations on NEON and SSE2. Keep scalar tails.
#if (defined(__ARM_NEON) || defined(__SSE2__)) && \
    (defined(__clang__) || (defined(__GNUC__) && __GNUC__ >= 12)) && \
    __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
#define PZ_HDR_VECTORS 1
typedef int32_t pz_int4 __attribute__((vector_size(16)));
typedef uint16_t pz_ushort4 __attribute__((vector_size(8)));
typedef uint16_t pz_ushort8 __attribute__((vector_size(16)));
static inline pz_int4 pz_hdr_max4(pz_int4 a,pz_int4 b) {
    return b^((a^b)&(a>b));
}
static inline pz_int4 pz_hdr_chroma4(const uint8_t *src,bool packed) {
    pz_ushort4 v;
    if (packed) {
        for (int i=0;i<4;i++) v[i]=pz_hdr_sample(true,src+4*i);
    } else memcpy(&v,src,sizeof(v));
    return __builtin_convertvector(v,pz_int4);
}
static inline pz_int4 pz_hdr_bins4(pz_int4 values) {
    values=(values+2048)>>12;
    values=pz_hdr_max4(values,values^values);
    return (values&~(values>4095))|((values>4095)&4095);
}
static inline void pz_hdr_add4(unsigned bins[],pz_int4 luma,pz_int4 r,pz_int4 g,pz_int4 b,
                               struct pz_hdr_luminance *y,const unsigned linear[]) {
    pz_int4 base=(luma-64)*19147;
    r=pz_hdr_bins4(base+r);
    g=pz_hdr_bins4(base+g);
    b=pz_hdr_bins4(base+b);
    pz_int4 values=pz_hdr_max4(pz_hdr_max4(r,g),b);
    for(int i=0;i<4;i++) {
        ++bins[values[i]];
        pz_hdr_light(y,linear[r[i]],linear[g[i]],linear[b[i]],1);
    }
}
// The largest component of a block is an upper bound on every
// weighted luminance in that block. If all sixteen sites are already
// below both thresholds we need only MaxRGB, never three light lookups.
static inline void pz_hdr_max_bins4(unsigned bins[],pz_int4 luma,pz_int4 delta) {
    pz_int4 values=pz_hdr_bins4((luma-64)*19147+delta);
    for (int i=0;i<4;i++) ++bins[values[i]];
}
static inline bool pz_hdr_group(bool packed,const uint8_t *top,const uint8_t *bottom,
                                const uint8_t *u,const uint8_t *v,pz_int4 highs[3],
                                unsigned bins[],struct pz_hdr_luminance *light,const unsigned linear[]) {
    pz_ushort8 t,b;
    memcpy(&t,top,sizeof(t));
    memcpy(&b,bottom,sizeof(b));
    if(packed) { t>>=6; b>>=6; }
    pz_int4 y0=__builtin_convertvector(__builtin_shufflevector(t,t,0,2,4,6),pz_int4);
    pz_int4 y1=__builtin_convertvector(__builtin_shufflevector(t,t,1,3,5,7),pz_int4);
    pz_int4 y2=__builtin_convertvector(__builtin_shufflevector(b,b,0,2,4,6),pz_int4);
    pz_int4 y3=__builtin_convertvector(__builtin_shufflevector(b,b,1,3,5,7),pz_int4);
    pz_int4 cb=pz_hdr_chroma4(u,packed), cr=pz_hdr_chroma4(v,packed);
    pz_int4 check=y0|y1|y2|y3|cb|cr;
    if (!packed && (check[0]|check[1]|check[2]|check[3])>1023) return false;
    cb-=512;
    cr-=512;
    pz_int4 red=27595*cr, green=-3069*cb-10692*cr, blue=35220*cb;
    pz_int4 luma=(pz_hdr_max4(pz_hdr_max4(y0,y1),pz_hdr_max4(y2,y3))-64)*19147;
    highs[0]=pz_hdr_max4(highs[0],luma+red);
    highs[1]=pz_hdr_max4(highs[1],luma+green);
    highs[2]=pz_hdr_max4(highs[2],luma+blue);
    pz_int4 delta=pz_hdr_max4(red,pz_hdr_max4(green,blue));
    pz_int4 upper=luma+delta;
    int high=pz_hdr_max(pz_hdr_max(upper[0],upper[1]),pz_hdr_max(upper[2],upper[3]));
    unsigned bound=linear[pz_hdr_bin(high)];
    if (bound<=1000 && bound<=light->top[0]) {
        pz_hdr_max_bins4(bins,y0,delta);
        pz_hdr_max_bins4(bins,y1,delta);
        pz_hdr_max_bins4(bins,y2,delta);
        pz_hdr_max_bins4(bins,y3,delta);
        return true;
    }
    pz_hdr_add4(bins,y0,red,green,blue,light,linear);
    pz_hdr_add4(bins,y1,red,green,blue,light,linear);
    pz_hdr_add4(bins,y2,red,green,blue,light,linear);
    pz_hdr_add4(bins,y3,red,green,blue,light,linear);
    return true;
}
#endif

#if defined(__x86_64__) && (defined(__clang__) || defined(__GNUC__)) && defined(PZ_HDR_VECTORS)
#include <immintrin.h>
#define PZ_HDR_AVX2 1
#define PZ_HDR_FAST __attribute__((target("avx2")))

static inline PZ_HDR_FAST __m256i pz_hdr_codes8(__m256i base,__m256i offset) {
    __m256i value=_mm256_srai_epi32(_mm256_add_epi32(base,offset),12);
    return _mm256_min_epi32(_mm256_max_epi32(value,_mm256_setzero_si256()),_mm256_set1_epi32(4095));
}

static inline PZ_HDR_FAST void pz_hdr_add8(unsigned bins[],__m256i base,__m256i red,__m256i green,
                                         __m256i blue,struct pz_hdr_luminance *y,const unsigned linear[]) {
    base=_mm256_add_epi32(base,_mm256_set1_epi32(2048));
    __m256i r=pz_hdr_codes8(base,red), g=pz_hdr_codes8(base,green), b=pz_hdr_codes8(base,blue);
    __m256i high=_mm256_max_epi32(r,_mm256_max_epi32(g,b));
    unsigned index[8];
    _mm256_storeu_si256((__m256i*)index,high);
    // Integer scatter cannot combine repeated bins. Count every site.
    for (int i=0;i<8;++i) ++bins[index[i]];
    __m256i lr=_mm256_i32gather_epi32((const int*)linear,r,4);
    __m256i lg=_mm256_i32gather_epi32((const int*)linear,g,4);
    __m256i lb=_mm256_i32gather_epi32((const int*)linear,b,4);
    __m256i light=_mm256_add_epi32(_mm256_mullo_epi32(lr,_mm256_set1_epi32(2627)),
                   _mm256_add_epi32(_mm256_mullo_epi32(lg,_mm256_set1_epi32(6780)),
                                    _mm256_mullo_epi32(lb,_mm256_set1_epi32(593))));
    __m256i bright=_mm256_cmpgt_epi32(light,_mm256_set1_epi32(10000000));
    y->above100+=__builtin_popcount((unsigned)_mm256_movemask_ps(_mm256_castsi256_ps(bright)));
    // Reject a whole vector below the current minimum before rounding.
    // The minimum can only rise as other lanes enter the heap.
    __m256i keep=_mm256_cmpgt_epi32(light,_mm256_set1_epi32((int)y->top[0]*10000+4999));
    unsigned mask=(unsigned)_mm256_movemask_ps(_mm256_castsi256_ps(keep));
    if (mask) {
        unsigned value[8];
        _mm256_storeu_si256((__m256i*)value,light);
        do {
            unsigned lane=(unsigned)__builtin_ctz(mask);
            pz_hdr_keep(y,(value[lane]+5000)/10000,1);
            mask&=mask-1;
        } while (mask);
    }
}

static inline PZ_HDR_FAST void pz_hdr_max_bins8(unsigned bins[],__m256i base,__m256i delta) {
    unsigned index[8];
    _mm256_storeu_si256((__m256i*)index,pz_hdr_codes8(base,delta));
    for(int i=0;i<8;++i) ++bins[index[i]];
}

static inline int pz_hdr_safe_cutoff(unsigned floor_y,const unsigned linear[]) {
    // The min-heap floor can only rise. A conservative threshold for
    // the entire span avoids three PQ gathers per row in dim regions.
    // Find the first LUT entry strictly above either limit, including
    // ties from rounding and clipping. Compare before the 12-bit shift.

    int lo=0,hi=4096;
    while(lo<hi) {
        int mid=(lo+hi)/2;
        if(linear[mid]<=floor_y)lo=mid+1;else hi=mid;
    }
    return lo*4096-2049;
}

// Each vector spans eight adjacent sites. Stay on the run-length path
// for constant regions. Never assume that Cb and Cr share an allocation.
static PZ_HDR_FAST int pz_hdr_span8(bool packed,const uint8_t *top,const uint8_t *bottom,
                                   const uint8_t *u,const uint8_t *v,int x,int w,int peak[3],
                                   unsigned bins[],struct pz_hdr_luminance *light,const unsigned linear[],
                                   int upper_limit) {
    __m256i highs[3]={_mm256_setzero_si256(),_mm256_setzero_si256(),_mm256_setzero_si256()};
    const __m256i cutoff=_mm256_set1_epi32(upper_limit);
    do {
        int offset=packed?2*x:x;
        __m256i t=_mm256_cvtepu16_epi32(_mm_loadu_si128((const __m128i*)(top+2*x)));
        __m256i b=_mm256_cvtepu16_epi32(_mm_loadu_si128((const __m128i*)(bottom+2*x)));
        __m256i cb,cr;
        if (packed) {
            t=_mm256_srli_epi32(t,6);
            b=_mm256_srli_epi32(b,6);
            // A cropped two-plane image may end at the last U or V word.
            // The eight-word load is safe only before the last group.
            if (v==u+2 && x+8<w) {
                __m256i uv=_mm256_cvtepu16_epi32(_mm_loadu_si128((const __m128i*)(u+offset)));
                uv=_mm256_srli_epi32(uv,6);
                cb=_mm256_shuffle_epi32(uv,_MM_SHUFFLE(2,2,0,0));
                cr=_mm256_shuffle_epi32(uv,_MM_SHUFFLE(3,3,1,1));
            } else {
                __m128i a=(__m128i)pz_hdr_chroma4(u+offset,true);
                __m128i d=(__m128i)pz_hdr_chroma4(v+offset,true);
                cb=_mm256_cvtepu16_epi32(_mm_packs_epi32(a,a));
                cr=_mm256_cvtepu16_epi32(_mm_packs_epi32(d,d));
                const __m256i pairs=_mm256_setr_epi32(0,0,1,1,2,2,3,3);
                cb=_mm256_permutevar8x32_epi32(cb,pairs);
                cr=_mm256_permutevar8x32_epi32(cr,pairs);
            }
        } else {
            __m128i a=_mm_loadl_epi64((const __m128i*)(u+offset));
            __m128i d=_mm_loadl_epi64((const __m128i*)(v+offset));
            cb=_mm256_cvtepu16_epi32(_mm_unpacklo_epi16(a,a));
            cr=_mm256_cvtepu16_epi32(_mm_unpacklo_epi16(d,d));
            __m256i check=_mm256_or_si256(_mm256_or_si256(t,b),_mm256_or_si256(cb,cr));
            if (_mm256_movemask_epi8(_mm256_cmpgt_epi32(check,_mm256_set1_epi32(1023)))) return -1;
        }
        cb=_mm256_sub_epi32(cb,_mm256_set1_epi32(512));
        cr=_mm256_sub_epi32(cr,_mm256_set1_epi32(512));
        __m256i red=_mm256_mullo_epi32(cr,_mm256_set1_epi32(27595));
        __m256i green=_mm256_add_epi32(_mm256_mullo_epi32(cb,_mm256_set1_epi32(-3069)),
                                      _mm256_mullo_epi32(cr,_mm256_set1_epi32(-10692)));
        __m256i blue=_mm256_mullo_epi32(cb,_mm256_set1_epi32(35220));
        t=_mm256_mullo_epi32(_mm256_sub_epi32(t,_mm256_set1_epi32(64)),_mm256_set1_epi32(19147));
        b=_mm256_mullo_epi32(_mm256_sub_epi32(b,_mm256_set1_epi32(64)),_mm256_set1_epi32(19147));
        __m256i max_y=_mm256_max_epi32(t,b);
        highs[0]=_mm256_max_epi32(highs[0],_mm256_add_epi32(max_y,red));
        highs[1]=_mm256_max_epi32(highs[1],_mm256_add_epi32(max_y,green));
        highs[2]=_mm256_max_epi32(highs[2],_mm256_add_epi32(max_y,blue));
        __m256i delta=_mm256_max_epi32(red,_mm256_max_epi32(green,blue));
        __m256i upper=_mm256_add_epi32(max_y,delta);
        if (!_mm256_movemask_epi8(_mm256_cmpgt_epi32(upper,cutoff))) {
            delta=_mm256_add_epi32(delta,_mm256_set1_epi32(2048));
            pz_hdr_max_bins8(bins,t,delta);
            pz_hdr_max_bins8(bins,b,delta);
        } else {
            pz_hdr_add8(bins,t,red,green,blue,light,linear);
            pz_hdr_add8(bins,b,red,green,blue,light,linear);
        }
        x+=8;
        offset=packed?2*x:x;
        if (x+8>w || pz_hdr_flat(top+2*x,bottom+2*x,u+offset,v+offset,packed)) break;
    } while (true);
    for(int c=0;c<3;++c) {
        int lanes[8];
        _mm256_storeu_si256((__m256i*)lanes,highs[c]);
        for(int i=0;i<8;++i) peak[c]=pz_hdr_max(peak[c],lanes[i]);
    }
    return x;
}
#undef PZ_HDR_FAST
#endif

// Both ends are even, so no chroma pair crosses a band boundary.
static inline bool pz_hdr_rows(bool p010,const uint8_t *const planes[],const int pitch[],int w,
                               int start,int end,int peak[3],unsigned histogram[4096],
                               struct pz_hdr_luminance *light,const unsigned linear[4096]) {
    // A 2x2 block shares chroma. The brightest channel is the same at
    // all four sites, and each channel peaks at the highest luma site.
    // Rounding, saturation and PQ decoding are all monotonic.
#ifdef PZ_HDR_VECTORS
    pz_int4 highs[3]={{0,0,0,0},{0,0,0,0},{0,0,0,0}};
#endif
#ifdef PZ_HDR_AVX2
    const bool avx2=__builtin_cpu_supports("avx2");
    unsigned previous=UINT32_MAX;
    int cutoff=0;
#endif
    for (int y=start; y<end; y+=2) {
        const uint8_t *u=planes[1]+(y/2)*pitch[1], *v=planes[2]+(y/2)*pitch[2];
        const uint8_t *top=planes[0]+y*pitch[0], *bottom=top+pitch[0];
        for (int x=0; x<w; x+=2) {
            const int chroma=p010?2*x:x;
            bool flat=x+8<=w && pz_hdr_flat(top+2*x,bottom+2*x,u+chroma,v+chroma,p010);
#ifdef PZ_HDR_VECTORS
            if(!flat && x+8<=w) {
#ifdef PZ_HDR_AVX2
                if (avx2) {
                    unsigned floor_y=light->top[0]<1000?light->top[0]:1000;
                    if (floor_y!=previous) {
                        cutoff=pz_hdr_safe_cutoff(floor_y,linear);
                        previous=floor_y;
                    }
                    int next=pz_hdr_span8(p010,top,bottom,u,v,x,w,peak,histogram,light,linear,cutoff);
                    if (next<0) return false;
                    x=next-2;
                    continue;
                }
#endif
                if (!pz_hdr_group(p010,top+2*x,bottom+2*x,u+chroma,v+chroma,highs,histogram,light,linear))
                    return false;
                x+=6;
                continue;
            }
#endif
            int cb=pz_hdr_sample(p010,u+chroma), cr=pz_hdr_sample(p010,v+chroma);
            int a=pz_hdr_sample(p010,top+2*x), b=pz_hdr_sample(p010,top+2*x+2);
            int c=pz_hdr_sample(p010,bottom+2*x), d=pz_hdr_sample(p010,bottom+2*x+2);
            if ((cb|cr|a|b|c|d)>1023) return false;
            cb-=512;
            cr-=512;
            int red=27595*cr, green=-3069*cb-10692*cr, blue=35220*cb;
            int luma=(pz_hdr_max(pz_hdr_max(a,b),pz_hdr_max(c,d))-64)*19147;
            peak[0]=pz_hdr_max(peak[0],luma+red);
            peak[1]=pz_hdr_max(peak[1],luma+green);
            peak[2]=pz_hdr_max(peak[2],luma+blue);
            int offset=pz_hdr_max(pz_hdr_max(red,green),blue)-64*19147;
            // A flat 2x2 block otherwise has four dependent increments.
            if (flat) {
                // The first eight luma values and four Cb/Cr pairs are
                // constant. Compare each new sample with its predecessor
                // eight pixels back. Each P010 view ends at its last word,
                // so eight chroma words span 30 bytes, not 32.
                int count=8;
                while (x+count+16<=w) {
                    const int bx=2*(x+count), bc=p010?bx:bx/2;
                    if (memcmp(top+bx,top+bx-16,32) ||
                        memcmp(bottom+bx,top+bx-16,32)) break;
                    if (p010) {
                        if (memcmp(u+bc,u+bc-16,30) || memcmp(v+bc,v+bc-16,30)) break;
                    } else if (memcmp(u+bc,u+bc-8,16) || memcmp(v+bc,v+bc-8,16)) break;
                    count+=16;
                }
                pz_hdr_meter_pixel(light,linear,a,red,green,blue,offset,histogram,2*count);
                x+=count-2;
                continue;
            }
            if (a==b && a==c && a==d) {
                pz_hdr_meter_pixel(light,linear,a,red,green,blue,offset,histogram,4);
                continue;
            }
            pz_hdr_meter_pixel(light,linear,a,red,green,blue,offset,histogram,1);
            pz_hdr_meter_pixel(light,linear,b,red,green,blue,offset,histogram,1);
            pz_hdr_meter_pixel(light,linear,c,red,green,blue,offset,histogram,1);
            pz_hdr_meter_pixel(light,linear,d,red,green,blue,offset,histogram,1);
        }
    }
#ifdef PZ_HDR_VECTORS
    for (int c=0;c<3;c++) for (int lane=0;lane<4;lane++)
        peak[c]=pz_hdr_max(peak[c],highs[c][lane]);
#endif
    return true;
}

static inline bool pz_hdr_summary(const int peak[3],const unsigned histogram[4096],
                                  const unsigned linear[4096],int w,int h,
                                  const struct pz_hdr_luminance *light,struct pz_hdr_statistics *out) {
    const unsigned pixels=(unsigned)(w*h);
    if (!pixels || light->count!=pixels/10000+1 || light->above100>pixels) return false;
    for (unsigned i=0;i<3;++i) out->maxScl[i]=linear[pz_hdr_bin(peak[i])];
    uint64_t sum=0;
    unsigned total=0, bright=0, index=0;
    const unsigned high=pz_hdr_max(out->maxScl[0],pz_hdr_max(out->maxScl[1],out->maxScl[2]));
    for (unsigned i=0;i<4096;++i) {
        total+=histogram[i];
        sum+=(uint64_t)(histogram[i])*linear[i];
        if (high && linear[i]*10 >= high*9) bright+=histogram[i];
        while (index<9 && (uint64_t)total*10000>=(uint64_t)pixels*
               (index==8?9998:100*pz_hdr_percentages[index])) {
            out->percentile[index++]=linear[i];
        }
    }
    out->percentile[1]=light->top[0];
    out->percentile[2]=((pixels-light->above100)*100u+pixels/2)/pixels;
    out->average=(unsigned)((sum+pixels/2)/pixels);
    out->fraction=(unsigned)(((uint64_t)(bright)*1000+pixels/2)/pixels);
    return index==9 && total==pixels;
}
