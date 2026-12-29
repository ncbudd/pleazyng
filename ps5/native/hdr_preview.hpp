// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <immintrin.h>
extern "C" {
#include <libavutil/cpu.h>
#include <libavutil/frame.h>
#include <libswscale/swscale.h>
// Same pinned libavutil slice API as the FEL compositor.
typedef struct AVSliceThread AVSliceThread;
int avpriv_slicethread_create(AVSliceThread **,void *,void (*)(void *,int,int,int,int),void (*)(void *),int);
void avpriv_slicethread_free(AVSliceThread **);
void avpriv_slicethread_execute(AVSliceThread *,int,int);
}

namespace plz::preview {
// The UI composites SDR textures. Do the transfer and primary conversion
// before quantizing the picture to RGBA8. Keep the lookup tables immutable
// and share them between panes. No full-size RGB intermediate is needed.
inline bool hdr(int trc){return trc==AVCOL_TRC_SMPTE2084 || trc==AVCOL_TRC_ARIB_STD_B67;}
struct Tables {
    static constexpr int steps=4096;
    float pq[steps+1],hlg[steps+1],hlgGain[steps+1];
    int srgb[steps+1];
    Tables(){
        for(int i=0;i<=steps;i++){
            const double x=double(i)/steps;
            // BT.2100 PQ EOTF in cd/m² and HLG inverse OETF in scene light.
            const double p=std::pow(x,32./2523.);
            pq[i]=float(10000*std::pow(std::max(0.,p-3424./4096.)/(2413./128.-2392./128.*p),16384./2610.));
            hlg[i]=float(x<=.5?x*x/3.:(std::exp((x-.55991073)/.17883277)+.28466892)/12.);
            // 1000-nit reference HLG, gamma 1.2. Index by sqrt(scene Y)
            // to preserve near-black precision. Use the same soft shoulder
            // as PQ, with an SDR half-brightness point of 75 cd/m².
            const double g=1000.*std::pow(x*x,.2);
            hlgGain[i]=float(g/(75.+x*x*g));
            srgb[i]=int(std::lround(255.*(x<=.0031308?12.92*x:1.055*std::pow(x,1./2.4)-.055)));
        }
    }
};
inline const Tables& tables(){static const Tables t;return t;}

struct Transform {
    // Rows operate on raw samples and on linear light, respectively.
    float input[3][4]{},linear[3][3]{};
    bool hlg;
    static constexpr float to709[3][3]={{1.660491f,-.587641f,-.072850f},
        {-.124550f,1.132900f,-.008350f},{-.018151f,-.100579f,1.118730f}};
    Transform(const AVFrame& f,int space,bool full,bool eight):hlg(f.color_trc==AVCOL_TRC_ARIB_STD_B67){
        if(f.colorspace==AVCOL_SPC_UNSPECIFIED && f.color_primaries!=AVCOL_PRI_BT709)space=SWS_CS_BT2020;
        const bool wide=f.color_primaries==AVCOL_PRI_BT2020 ||
            (f.color_primaries!=AVCOL_PRI_BT709 && space==SWS_CS_BT2020);
        const float scale=eight?1.f:4.f;
        float white=eight?255.f:1023.f;
        const float y=1.f/(full?white:219.f*scale);
        const float uv=1.f/(full?white:224.f*scale);
        const int *c=sws_getCoefficients(space);
        const float k=uv*224.f/(255.f*65536.f);
        input[0][2]=c[0]*k;
        input[1][1]=-c[2]*k;
        input[1][2]=-c[3]*k;
        input[2][1]=c[1]*k;
        for(int i=0;i<3;i++){
            input[i][0]=y;
            input[i][3]=-(full?0.f:16.f*scale*y)-128.f*scale*(input[i][1]+input[i][2]);
            for(int j=0;j<3;j++)linear[i][j]=wide?to709[i][j]:float(i==j);
        }
    }
    // The FEL compositor already applied nonlinear reshaping. Its output
    // is an opponent picture, so use the actual RPU matrices around PQ.
    template<class Params> void opponent(const Params& p){
        hlg=false;
        for(int i=0;i<3;i++){
            input[i][3]=0;
            for(int j=0;j<3;j++){
                input[i][j]=p.ycc[i][j]/1024.f;
                input[i][3]-=p.ycc[i][j]*p.off[j];
                linear[i][j]=0;
                for(int k=0;k<3;k++)linear[i][j]+=to709[i][k]*p.lms[k][j];
            }
        }
    }
};

#define PLZ_HDR_AVX2 __attribute__((target("avx2")))
PLZ_HDR_AVX2 inline __m256i index(__m256 value){
    // Clamp before conversion, including negative out-of-gamut input.
    value=_mm256_min_ps(_mm256_max_ps(value,_mm256_setzero_ps()),_mm256_set1_ps(1.f));
    return _mm256_cvtps_epi32(value*_mm256_set1_ps(Tables::steps));
}
PLZ_HDR_AVX2 inline __m256 dot(const float *m,__m256 x,__m256 y,__m256 z){
    return x*_mm256_set1_ps(m[0])+y*_mm256_set1_ps(m[1])+z*_mm256_set1_ps(m[2]);
}
PLZ_HDR_AVX2 inline __m256i map8(const Transform& m,const Tables& t,__m256 y,__m256 u,__m256 v){
    __m256 rgb[3],display[3];
    for(int c=0;c<3;c++){
        const auto code=dot(m.input[c],y,u,v)+_mm256_set1_ps(m.input[c][3]);
        rgb[c]=_mm256_i32gather_ps(m.hlg?t.hlg:t.pq,index(code),4);
    }
    for(int c=0;c<3;c++)display[c]=dot(m.linear[c],rgb[0],rgb[1],rgb[2]);
    constexpr float luma[]={.2126f,.7152f,.0722f};
    const auto light=_mm256_max_ps(dot(luma,display[0],display[1],display[2]),_mm256_setzero_ps());
    const auto gain=m.hlg?_mm256_i32gather_ps(t.hlgGain,index(_mm256_sqrt_ps(light)),4):
        _mm256_div_ps(_mm256_set1_ps(1.f),light+_mm256_set1_ps(75.f));
    __m256i out=_mm256_set1_epi32(-16777216);
    for(int c=0;c<3;c++){
        const auto code=_mm256_i32gather_epi32(t.srgb,index(display[c]*gain),4);
        out=_mm256_or_si256(out,_mm256_sll_epi32(code,_mm_cvtsi32_si128(8*c)));
    }
    return out;
}
PLZ_HDR_AVX2 inline __m256 samples(const uint8_t *p,bool eight,bool half,bool high){
    __m128i words;
    if(eight){
        if(half){
            int bytes;
            std::memcpy(&bytes,p,4);
            words=_mm_cvtepu8_epi16(_mm_cvtsi32_si128(bytes));
        }else words=_mm_cvtepu8_epi16(_mm_loadl_epi64((const __m128i*)p));
    }else{
        words=half?_mm_loadl_epi64((const __m128i*)p):_mm_loadu_si128((const __m128i*)p);
        if(high)words=_mm_srli_epi16(words,6);
    }
    if(half)words=_mm_unpacklo_epi16(words,words);
    return _mm256_cvtepi32_ps(_mm256_cvtepu16_epi32(words));
}
PLZ_HDR_AVX2 inline void rows(const AVFrame& f,uint32_t *out,const Transform& m,bool semi,bool eight,bool high,int start,int end){
    const Tables& t=tables();
    int bytes=eight?1:2;
    for(int y=start;y<end;y+=2){
        for(int x=0;x<f.width;x+=8){
            int n=std::min(8,f.width-x);
            const uint8_t *a=f.data[0]+ptrdiff_t(y)*f.linesize[0]+x*bytes;
            const uint8_t *b=a+f.linesize[0];
            const uint8_t *u=f.data[1]+ptrdiff_t(y/2)*f.linesize[1]+(semi?x:x/2)*bytes;
            const uint8_t *v=semi?nullptr:f.data[2]+ptrdiff_t(y/2)*f.linesize[2]+x/2*bytes;
            uint8_t tail[4][16];
            if(n<8){
                std::memset(tail,0,sizeof tail);
                std::memcpy(tail[0],a,n*bytes);std::memcpy(tail[1],b,n*bytes);
                std::memcpy(tail[2],u,(semi?n:n/2)*bytes);
                if(!semi)std::memcpy(tail[3],v,n/2*bytes);
                a=tail[0];b=tail[1];u=tail[2];v=tail[3];
            }
            auto cb=samples(u,eight,!semi,high);
            __m256 cr;
            if(semi){
                cr=_mm256_movehdup_ps(cb);
                cb=_mm256_moveldup_ps(cb);
            }else cr=samples(v,eight,true,high);
            for(int r=0;r<2;r++){
                auto rgba=map8(m,t,samples(r?b:a,eight,false,high),cb,cr);
                auto *dst=out+(y+r)*f.width+x;
                if(n==8)_mm256_storeu_si256((__m256i*)dst,rgba);
                else std::memcpy(dst,&rgba,n*4);
            }
        }
    }
}
#undef PLZ_HDR_AVX2
// Owned by one feed. FFmpeg runs one slice on the calling worker and
// joins every slice before any borrowed decoder memory can be recycled.
class Renderer {
    struct Job {
        const AVFrame *frame;
        uint32_t *out;
        const Transform *transform;
        bool semi,eight,high;
    } job{};
    AVSliceThread *pool=nullptr;
    bool tried=false;
    static void slice(void *ptr,int part,int,int count,int){
        const auto& j=*static_cast<const Job*>(ptr);
        int pairs=j.frame->height/2;
        rows(*j.frame,j.out,*j.transform,j.semi,j.eight,j.high,
             2*(pairs*part/count),2*(pairs*(part+1)/count));
    }
public:
    Renderer()=default;
    Renderer(const Renderer&)=delete;
    Renderer& operator=(const Renderer&)=delete;
    ~Renderer(){if(pool)avpriv_slicethread_free(&pool);}
    void draw(const AVFrame& f,uint32_t *out,const Transform& m,bool semi,bool eight,bool high){
        if(f.width*f.height>=1920*1080 && !tried){
            tried=true;
            if(avpriv_slicethread_create(&pool,&job,slice,nullptr,4)<0)pool=nullptr;
        }
        job={&f,out,&m,semi,eight,high};
        if(pool && f.height>=480)avpriv_slicethread_execute(pool,32,0);
        else slice(&job,0,0,1,1);
        job={};
    }
};

inline bool render(const AVFrame& f,uint32_t *out,int space,bool full,bool native,
                   const Transform *custom=nullptr,Renderer *renderer=nullptr){
    if(!hdr(f.color_trc) || !out || f.width<2 || f.height<2 || f.width>4096 || f.height>2160 ||
       ((f.width|f.height)&1) || !(av_get_cpu_flags()&AV_CPU_FLAG_AVX2))return false;
    bool high=f.format==AV_PIX_FMT_P010LE;
    bool eight=f.format==AV_PIX_FMT_YUV420P || f.format==AV_PIX_FMT_NV12;
    bool semi=native || high || f.format==AV_PIX_FMT_NV12;
    if(native?f.format!=AV_PIX_FMT_NONE:(!high && !eight && f.format!=AV_PIX_FMT_YUV420P10LE))return false;
    for(int i=0;i<(semi?2:3);++i)if(!f.data[i] || f.linesize[i]<(i && !semi?f.width/2:f.width)*(eight?1:2)
                                             || f.linesize[i]>(1<<20))return false;
    const Transform m=custom?*custom:Transform(f,space,full,eight);
    if(renderer)renderer->draw(f,out,m,semi,eight,high);
    else rows(f,out,m,semi,eight,high,0,f.height);
    return true;
}
}
