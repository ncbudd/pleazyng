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
static inline void pz_hdr_add4(unsigned bins[],pz_int4 values) {
    values=(values+2048)>>12;
    values=pz_hdr_max4(values,values^values);
    values=(values&~(values>4095))|((values>4095)&4095);
    for(int i=0;i<4;i++) ++bins[values[i]];
}
static inline bool pz_hdr_group(bool packed,const uint8_t *top,const uint8_t *bottom,
                                const uint8_t *u,const uint8_t *v,pz_int4 highs[3],
                                unsigned bins[]) {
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
    pz_int4 offset=pz_hdr_max4(pz_hdr_max4(red,green),blue)-64*19147;
    pz_hdr_add4(bins,y0*19147+offset);
    pz_hdr_add4(bins,y1*19147+offset);
    pz_hdr_add4(bins,y2*19147+offset);
    pz_hdr_add4(bins,y3*19147+offset);
    return true;
}
#endif

// Both ends are even, so no chroma pair crosses a band boundary.
static inline bool pz_hdr_rows(bool p010,const uint8_t *const planes[],const int pitch[],int w,
                               int start,int end,int peak[3],unsigned histogram[4096]) {
    // A 2x2 block shares chroma. The brightest channel is the same at
    // all four sites, and each channel peaks at the highest luma site.
    // Rounding, saturation and PQ decoding are all monotonic.
#ifdef PZ_HDR_VECTORS
    pz_int4 highs[3]={{0,0,0,0},{0,0,0,0},{0,0,0,0}};
#endif
    for (int y=start; y<end; y+=2) {
        const uint8_t *u=planes[1]+(y/2)*pitch[1], *v=planes[2]+(y/2)*pitch[2];
        const uint8_t *top=planes[0]+y*pitch[0], *bottom=top+pitch[0];
        for (int x=0; x<w; x+=2) {
            const int chroma=p010?2*x:x;
            bool flat=x+8<=w && pz_hdr_flat(top+2*x,bottom+2*x,u+chroma,v+chroma,p010);
#ifdef PZ_HDR_VECTORS
            if(!flat && x+8<=w) {
                if (!pz_hdr_group(p010,top+2*x,bottom+2*x,u+chroma,v+chroma,highs,histogram))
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
                histogram[pz_hdr_bin(a*19147+offset)]+=2*count;
                x+=count-2;
                continue;
            }
            if (a==b && a==c && a==d) {
                histogram[pz_hdr_bin(a*19147+offset)]+=4;
                continue;
            }
            ++histogram[pz_hdr_bin(a*19147+offset)];
            ++histogram[pz_hdr_bin(b*19147+offset)];
            ++histogram[pz_hdr_bin(c*19147+offset)];
            ++histogram[pz_hdr_bin(d*19147+offset)];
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
                                  struct pz_hdr_statistics *out) {
    const unsigned pixels=(unsigned)(w*h);
    for (unsigned i=0;i<3;++i) out->maxScl[i]=linear[pz_hdr_bin(peak[i])];
    uint64_t sum=0;
    unsigned total=0, bright=0, index=0;
    const unsigned high=pz_hdr_max(out->maxScl[0],pz_hdr_max(out->maxScl[1],out->maxScl[2]));
    for (unsigned i=0;i<4096;++i) {
        total+=histogram[i];
        sum+=(uint64_t)(histogram[i])*linear[i];
        if (high && linear[i]*10 >= high*9) bright+=histogram[i];
        while (index<9 && (uint64_t)(total)*100>=(uint64_t)(pixels)*pz_hdr_percentages[index]) {
            out->percentile[index++]=linear[i];
        }
    }
    out->average=(unsigned)((sum+pixels/2)/pixels);
    out->fraction=(unsigned)(((uint64_t)(bright)*1000+pixels/2)/pixels);
    return index==9 && total==pixels;
}
