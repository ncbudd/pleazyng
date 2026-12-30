// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "dv_output.h"
#include "dv_carrier.hpp"
#include "dv_hdmi.hpp"
#include "dv_sequence.hpp"
#include "dv_rehearsal.hpp"
#include "dv_videoout_owner.hpp"
#include <atomic>
#include <chrono>
#ifdef __SSE2__
#include <immintrin.h>
#endif
#include <cstdlib>
#include <memory>
#include <mutex>
#include <new>
extern "C" {
#include <libavutil/cpu.h>
#include <libavutil/dovi_meta.h>
#include <libavutil/version.h>
#include <libavutil/mem.h>
}

namespace plzdv {
inline bool coefficient(AVRational value,int scale,int16_t &word){
    const int64_t n=int64_t(value.num)*scale;
    if(value.den<=0 || n%value.den || n/value.den<INT16_MIN || n/value.den>INT16_MAX)return false;
    word=int16_t(n/value.den);
    return true;
}

// Read the authored frame metadata, not the later HDR10 shader parameters.
// The pinned 7.1 FFmpeg exposes DM blocks. Older host test headers do not.
inline bool authored(const AVDOVIMetadata *md,StandardDvMetadata& m,int profile=0){
#if LIBAVUTIL_VERSION_MAJOR >= 59
    if(!md || md->num_ext_blocks<1 || md->num_ext_blocks>AV_DOVI_MAX_EXT_BLOCKS ||
       md->ext_block_size<sizeof(AVDOVIDmData))return false;
    auto h=av_dovi_get_header(md);
    auto c=av_dovi_get_color(md);
    const bool ipt=profile==5;
    if(profile!=0 && !ipt && profile!=7 && profile!=8)return false;
    if(ipt && (h->vdr_rpu_profile!=0 || !h->bl_video_full_range_flag))return false;
    if((ipt || profile==8) ? !h->disable_residual_flag : (h->disable_residual_flag || h->el_bit_depth!=10))return false;
    if(profile==7){
        const auto map=av_dovi_get_mapping(md);
        if(map->nlq_method_idc!=AV_DOVI_NLQ_LINEAR_DZ || h->coef_log2_denom>32)return false;
        for(const auto &n:map->nlq)
            if(n.nlq_offset || n.linear_deadzone_threshold || n.linear_deadzone_slope ||
               n.vdr_in_max!=(UINT64_C(1)<<h->coef_log2_denom))return false;
    }
    if(h->vdr_bit_depth!=12 || h->bl_bit_depth!=10 ||
       c->signal_bit_depth!=12 || c->signal_full_range_flag!=1 || c->signal_chroma_format ||
       c->signal_color_space!=(ipt?2:0) || c->signal_eotf!=UINT16_MAX || c->signal_eotf_param0 ||
       c->signal_eotf_param1 || c->signal_eotf_param2)return false;
    for(int i=0;i<3;i++){
        auto off=c->ycc_to_rgb_offset[i];
        if(off.den<=0 || (ipt && !i ? off.num!=0 : int64_t(off.num)*(i?2:16)!=off.den))return false;
    }
    m={};
    if(ipt)m.space=StandardDvColorSpace::kIpt;
    for(int i=0;i<9;i++)
        if(!coefficient(c->ycc_to_rgb_matrix[i],8192,m.opponent_to_rgb_q13[i]) ||
           !coefficient(c->rgb_to_lms_matrix[i],16384,m.rgb_to_lms_q14[i]))return false;
    m.source_min_pq=c->source_min_pq;m.source_max_pq=c->source_max_pq;
    m.source_diagonal=c->source_diagonal;m.scene_refresh=c->scene_refresh_flag;
    bool brightness=false;
    for(int i=0;i<md->num_ext_blocks;i++){
        auto b=av_dovi_get_ext(md,i);
        pleazyng_standard_dv_block block{};
        block.level=b->level;
        auto byte=[&](uint8_t n){block.data[block.length++]=n;};
        auto word=[&](uint16_t n){byte(n>>8);byte(n&255);};
        auto primaries=[&](const AVColorPrimariesDesc& p){
            for(auto xy:{p.prim.r,p.prim.g,p.prim.b,p.wp}){
                int16_t x,y;
                if(!coefficient(xy.x,32767,x) || !coefficient(xy.y,32767,y))return false;
                word(uint16_t(x));word(uint16_t(y));
            }
            return true;
        };
        switch(b->level){
        case 1:
            if(brightness)return false;
            m.level1={b->l1.min_pq,b->l1.max_pq,b->l1.avg_pq};brightness=true;continue;
        case 2:
            m.level2.push_back({b->l2.target_max_pq,b->l2.trim_slope,b->l2.trim_offset,b->l2.trim_power,
                 b->l2.trim_chroma_weight,b->l2.trim_saturation_gain,uint16_t(b->l2.ms_weight)});
            continue;
        case 3:word(b->l3.min_pq_offset);word(b->l3.max_pq_offset);word(b->l3.avg_pq_offset);break;
        case 4:word(b->l4.anchor_pq);word(b->l4.anchor_power);break;
        case 5:
            if(m.active_area)return false;
            m.active_area=std::array<uint16_t,4>{b->l5.left_offset,b->l5.right_offset,
                                               b->l5.top_offset,b->l5.bottom_offset};
            continue;
        case 6:continue; // Static HDR10 compatibility data.
#ifdef PLZ_DOVI_EXT_LENGTH
        case 8:{
            // Preserve explicit zero-valued trims, including all-zero vectors.
            const auto &v=b->l8;
            int n=b->encoded_length;
            if(n!=10 && n!=12 && n!=13 && n!=19 && n!=25)return false;
            byte(v.target_display_index);word(v.trim_slope);word(v.trim_offset);word(v.trim_power);
            word(v.trim_chroma_weight);word(v.trim_saturation_gain);word(v.ms_weight);
            if(n>=12)word(v.target_mid_contrast);
            if(n>=13)word(v.clip_trim);
            if(n>=19)for(auto value:v.saturation_vector_field)byte(value);
            if(n>=25)for(auto value:v.hue_vector_field)byte(value);
            break;
        }
#endif
        case 9:
#ifdef PLZ_DOVI_EXT_LENGTH
            if(b->encoded_length!=(b->l9.source_primary_index==255?17:1))return false;
#endif
            byte(b->l9.source_primary_index);
            if(b->l9.source_primary_index==255 && !primaries(b->l9.source_display_primaries))return false;
            break;
        case 10:
#ifdef PLZ_DOVI_EXT_LENGTH
            if(b->encoded_length!=(b->l10.target_primary_index==255?21:5))return false;
#endif
            byte(b->l10.target_display_index);word(b->l10.target_max_pq);
            word(b->l10.target_min_pq);byte(b->l10.target_primary_index);
            if(b->l10.target_primary_index==255 && !primaries(b->l10.target_display_primaries))return false;
            break;
        case 11:
            if(b->l11.sharpness || b->l11.noise_reduction || b->l11.mpeg_noise_reduction ||
               b->l11.frame_rate_conversion || b->l11.brightness || b->l11.color)return false;
            byte(b->l11.content_type);byte((b->l11.whitepoint<<4)|(b->l11.reference_mode_flag<<3));
            byte(0);byte(0);break;
        case 254:byte(b->l254.dm_mode);byte(b->l254.dm_version_index);break;
        // Stock host FFmpeg 7.1 omits the encoded length of optional L8 fields.
        // Never infer it from zero-valued trims or silently discard a level.
        default:return false;
        }
        m.extended_blocks.push_back(block);
    }
    return brightness;
#else
    (void)md;(void)m;
    return false;
#endif
}

using Buffer=std::unique_ptr<uint32_t,decltype(&std::free)>;
struct Scanout {
    HdmiFrames infoframes;
    Island aviIsland,vendorIsland;
    std::shared_ptr<const uint32_t> raster;
    int width,height;
    int64_t pts;
    uint64_t ticket;
    size_t packets;
    unsigned metadataId;
};

struct Transport {
private:
    // Reuse at most one released raster. A 4K allocation is 31.6 MiB.
    // The last scanout reference returns the storage from any thread.
    // Never infer exclusive ownership from a shared_ptr reference count.
    struct Recycle {
        std::mutex lock;
        Buffer spare{nullptr,std::free};
        size_t capacity=0;
        Buffer take(size_t bytes){
            std::lock_guard<std::mutex> guard(lock);
            if(spare && capacity==bytes)return std::move(spare);
            spare.reset();
            return Buffer(static_cast<uint32_t*>(std::malloc(bytes)),std::free);
        }
        void give(uint32_t* pixels,size_t bytes){
            std::lock_guard<std::mutex> guard(lock);
            spare.reset(pixels);
            capacity=bytes;
        }
    };
    std::shared_ptr<Recycle> recycle;
    // Completions can outlive the whole playback session.
    inline static std::atomic<uint64_t> serial{0};
    uint64_t ticket=0;
    // A retained raster protects its bytes, while this lock protects the
    // matching metadata state when completion races with seek or retry.
    mutable std::mutex state;
    friend bool verify(const Transport&);
public:
    Transport()=default;
    Transport(const Transport&)=delete;
    Transport& operator=(const Transport&)=delete;
    StandardDvPacketState presented;
    std::optional<StandardDvPacketBatch> pending;
    int64_t pts=INT64_MIN;
    std::shared_ptr<uint32_t> raster;
    int width=0,height=0;
private:
    void discardLocked(){
        raster.reset();pending.reset();pts=INT64_MIN;width=height=0;ticket=0;
    }

    // The pending raster and signalling belong to the same flip. A
    // rejected flip, cancellation or unplug cannot advance metadata IDs.
    std::optional<HdmiFrames> framesLocked(const Sink& sink,unsigned vic)const{
        if(!pending || !raster)return {};
        return signal(sink,vic,width,height);
    }
public:
    void discard(){std::lock_guard<std::mutex> guard(state);discardLocked();}
    void reset(){std::lock_guard<std::mutex> guard(state);discardLocked();presented={};recycle.reset();}
    std::optional<HdmiFrames> frames(const Sink& sink,unsigned vic)const{
        std::lock_guard<std::mutex> guard(state);
        return framesLocked(sink,vic);
    }
    // The backend retains this snapshot until it releases the flip.
    // Cancelling the ticket invalidates completion but leaves its pixels alive.
    std::optional<Scanout> scanout(const Sink& sink,unsigned vic,bool controller=false)const{
        std::lock_guard<std::mutex> guard(state);
        auto info=framesLocked(sink,vic);
        if(controller && sink.legacy() && sink.allowsController(vic) && pending && raster &&
           width==3840 && height==2160)info=HdmiFrames::hdmi14(uint8_t(vic));
        if(!info)return {};
        return Scanout{*info,encodeIsland(info->avi),encodeIsland(info->vendor),raster,width,height,pts,ticket,pending->count,pending->next_state.metadata_id};
    }
    bool complete(uint64_t completed,bool displayed){
        std::lock_guard<std::mutex> guard(state);
        if(!pending || completed!=ticket)return false;
        if(displayed)presented=std::move(pending->next_state);
        discardLocked();
        return true;
    }
private:
    friend class Stream;
    friend struct BridgeSession;
    struct Picture {
        StandardDvMetadata metadata;
        std::shared_ptr<uint32_t> pixels;
        int width=0,height=0;
        int64_t pts=INT64_MIN;
        bool direct=false;
    };
#ifdef __SSE2__
    // The luma and chroma are relative to the decoded picture even when a
    // crop starts on an odd output row. Filter only valid picture rows.
    struct PackRow {
        const uint16_t *luma=nullptr,*cb=nullptr,*adjacent=nullptr;
        void set(const uint16_t *yuv,size_t pixels,int w,int h,int y){
            if(y<0 || y>=h){luma=nullptr;return;}
            luma=yuv+size_t(y)*w;
            cb=yuv+pixels+(y/2)*(w/2);
            adjacent=yuv+pixels+std::clamp(y/2+(y%2?1:-1),0,h/2-1)*(w/2);
        }
        template<bool Tiled>
        void pack(int x,size_t plane,__m128i& seen,__m128i *out)const{
            auto load=[&](const uint16_t *src){
                auto v=_mm_loadu_si128(reinterpret_cast<const __m128i*>(src));
                seen=_mm_or_si128(seen,v);
                return v;
            };
            auto filter=[&](size_t offset){
                auto a=load(cb+offset),b=load(adjacent+offset);
                auto sum=_mm_add_epi16(_mm_mullo_epi16(a,_mm_set1_epi16(3)),b);
                return _mm_srli_epi16(_mm_add_epi16(sum,_mm_set1_epi16(2)),2);
            };
            auto combine=[&](int i,__m128i c){
                auto v=load(luma+x+i*4);
                auto mask=_mm_set1_epi16(15);
                auto low=_mm_or_si128(_mm_and_si128(v,mask),_mm_slli_epi16(_mm_and_si128(c,mask),4));
                auto gy=_mm_or_si128(low,_mm_slli_epi16(_mm_srli_epi16(v,4),8));
                auto red=_mm_srli_epi16(c,4);
                if constexpr(Tiled)red=_mm_or_si128(red,_mm_set1_epi16(-256));
                out[i]=_mm_unpacklo_epi16(gy,red);
                out[i+1]=_mm_unpackhi_epi16(gy,red);
            };
            auto u=filter(x/2),v=filter(plane+x/2);
            combine(0,_mm_unpacklo_epi16(u,v));
            combine(2,_mm_unpackhi_epi16(u,v));
        }
    };
    static bool valid12(__m128i seen){
        return _mm_movemask_epi8(_mm_cmpeq_epi16(_mm_srli_epi16(seen,12),_mm_setzero_si128()))==65535;
    }
    // A four-by-four block is exactly one cache line in the pinned tile
    // map. Finish the whole line before streaming to another address.
    static int directRows(uint32_t *dest,const uint16_t *yuv,size_t pixels,int w,int h,int top,
                          int start,int end,const plz_tile_row *map,unsigned black){
        __m128i seen=_mm_setzero_si128();
        for(int row=start;row<end;row+=4){
            PackRow lines[4];
            for(int i=0;i<4;i++)lines[i].set(yuv,pixels,w,h,row+i-top);
            const auto *offsets=map[row%128];
            for(int x=0;x<w;x+=16){
                __m128i group[4][4];
                for(int i=0;i<4;i++){
                    if(lines[i].luma)lines[i].pack<true>(x,pixels/4,seen,group[i]);
                    else for(auto& v:group[i])v=_mm_set1_epi32(int(0xff800000u|(black<<4)));
                }
                auto *tile=dest+size_t(row&~127)*w+(x/512)*65536;
                for(int k=0;k<4;k++){
                    auto *out=reinterpret_cast<__m128i*>(tile+offsets[x%512+4*k]);
                    for(int i=0;i<4;i++)_mm_stream_si128(out+i,group[i][k]);
                }
            }
        }
        return valid12(seen)?PLZ_DV_PACKED:PLZ_DV_INVALID_FRAME;
    }
    // Put consecutive scanlines in the two AVX2 lanes. After interleaving
    // the channels, each vector is two complete four-pixel tile rows.
    // Both rows use the same central 4:2:0 sample but different neighbours.
    #define PLZ_TILE_AVX2 __attribute__((target("avx2")))
    PLZ_TILE_AVX2 static inline __m256i pairLoad(const uint16_t *a,const uint16_t *b){
        return _mm256_set_m128i(_mm_loadu_si128(reinterpret_cast<const __m128i*>(b)),
                                _mm_loadu_si128(reinterpret_cast<const __m128i*>(a)));
    }
    PLZ_TILE_AVX2 static inline __m256i pairChroma(const PackRow *lines,size_t offset,__m256i& seen){
        const auto center=_mm256_broadcastsi128_si256(
            _mm_loadu_si128(reinterpret_cast<const __m128i*>(lines[0].cb+offset)));
        const auto side=pairLoad(lines[0].adjacent+offset,lines[1].adjacent+offset);
        seen=_mm256_or_si256(seen,_mm256_or_si256(center,side));
        const auto weighted=_mm256_add_epi16(_mm256_mullo_epi16(center,_mm256_set1_epi16(3)),side);
        return _mm256_srli_epi16(_mm256_add_epi16(weighted,_mm256_set1_epi16(2)),2);
    }
    PLZ_TILE_AVX2 static inline void pairPixels(const PackRow *lines,int x,__m256i c,__m256i& seen,__m256i *out){
        const auto l=pairLoad(lines[0].luma+x,lines[1].luma+x);
        seen=_mm256_or_si256(seen,l);
        const auto mask=_mm256_set1_epi16(15);
        const auto low=_mm256_or_si256(_mm256_and_si256(l,mask),_mm256_slli_epi16(_mm256_and_si256(c,mask),4));
        const auto gy=_mm256_or_si256(low,_mm256_slli_epi16(_mm256_srli_epi16(l,4),8));
        const auto red=_mm256_or_si256(_mm256_srli_epi16(c,4),_mm256_set1_epi16(-256));
        out[0]=_mm256_unpacklo_epi16(gy,red);
        out[1]=_mm256_unpackhi_epi16(gy,red);
    }
    PLZ_TILE_AVX2 static int pairedRows(uint32_t *dest,const uint16_t *src,size_t pixels,int w,int h,int top,
                                       int start,int end,const plz_tile_row *map,unsigned black){
        __m256i seen=_mm256_setzero_si256();
        for(int row=start;row<end;row+=4){
            if(row<top || row+4>top+h){
                if(directRows(dest,src,pixels,w,h,top,row,row+4,map,black)!=PLZ_DV_PACKED)
                    return PLZ_DV_INVALID_FRAME;
                continue;
            }
            PackRow lines[4];
            for(int i=0;i<4;++i)lines[i].set(src,pixels,w,h,row+i-top);
            const auto *offsets=map[row%128];
            for(int x=0;x<w;x+=16){
                __m256i group[2][4];
                for(int i=0;i<2;++i){
                    const auto *pair=lines+i*2;
                    const auto u=pairChroma(pair,x/2,seen);
                    const auto v=pairChroma(pair,pixels/4+x/2,seen);
                    pairPixels(pair,x,_mm256_unpacklo_epi16(u,v),seen,group[i]);
                    pairPixels(pair,x+8,_mm256_unpackhi_epi16(u,v),seen,group[i]+2);
                }
                auto *tile=dest+size_t(row&~127)*w+(x/512)*65536;
                for(int k=0;k<4;++k){
                    auto *out=reinterpret_cast<__m256i*>(tile+offsets[x%512+4*k]);
                    _mm256_stream_si256(out,group[0][k]);
                    _mm256_stream_si256(out+1,group[1][k]);
                }
            }
        }
        return _mm256_testz_si256(seen,_mm256_set1_epi16(-4096))?PLZ_DV_PACKED:PLZ_DV_INVALID_FRAME;
    }
    #undef PLZ_TILE_AVX2
#endif
    template<bool Tiled>
    static int packRows(uint32_t *dest,const uint16_t *yuv,size_t pixels,int w,int h,int top,
                        int start,int end,const plz_tile_row *map,StandardDvColorSpace space,bool direct){
        const unsigned black=space==StandardDvColorSpace::kIpt?0:256;
#ifdef __SSE2__
        if constexpr(Tiled)if(direct){
            // Odd placement changes the chroma phase within a tile.
            if(!(top&1) && (av_get_cpu_flags()&AV_CPU_FLAG_AVX2))
                return pairedRows(dest,yuv,pixels,w,h,top,start,end,map,black);
            return directRows(dest,yuv,pixels,w,h,top,start,end,map,black);
        }
#else
        (void)direct;
#endif
        for(int row=start;row<end;row++){
            const int y=row-top;
            const size_t first=size_t(row)*w;
            auto tiledAt=[&](int x){
                return dest+size_t(row&~127)*w+(x/512)*65536+map[row%128][x%512];
            };
            if(y<0 || y>=h){
                if constexpr(Tiled){
                    for(int x=0;x<w;x+=4)std::fill_n(tiledAt(x),4,0xff800000u|(black<<4));
                }else std::fill_n(dest+first,w,UINT32_C(0x800000)|(black<<4));
                continue;
            }
            // Chroma phase stays relative to the decoded picture, even
            // when placement starts on an odd output row.
            auto luma=yuv+size_t(y)*w;
            int neighbor=std::clamp(y/2+(y%2?1:-1),0,h/2-1);
            auto cb=yuv+pixels;
            const auto offset=(y/2)*(w/2),other=neighbor*(w/2);
            int x=0;
#ifdef __SSE2__
            {
                PackRow line;
                line.set(yuv,pixels,w,h,y);
                __m128i seen=_mm_setzero_si128();
                for(;x+16<=w;x+=16){
                    __m128i group[4];
                    line.pack<Tiled>(x,pixels/4,seen,group);
                    for(int k=0;k<4;k++){
                        auto *at=Tiled?tiledAt(x+4*k):dest+first+x+4*k;
                        _mm_storeu_si128(reinterpret_cast<__m128i*>(at),group[k]);
                    }
                }
                if(!valid12(seen))return PLZ_DV_INVALID_FRAME;
            }
#endif
            for(;x<w;x++){
                auto plane=cb+(x%2)*(pixels/4);
                unsigned hi=plane[offset+x/2],lo=plane[other+x/2],value=luma[x];
                if((hi|lo|value)>4095)return PLZ_DV_INVALID_FRAME;
                const size_t i=first+x;
                const unsigned c=(3*hi+lo+2)/4;
                const auto rgb=((c>>4)<<16)|((value>>4)<<8)|((c&15)<<4)|(value&15);
                if constexpr(Tiled)*tiledAt(x)=rgb|UINT32_C(0xff000000);
                else dest[i]=rgb;
            }
        }
        return PLZ_DV_PACKED;
    }
    // This part is independent of presentation history. The decoder can
    // release both the 12-bit source and its metadata before the flip.
    template<bool Tiled=false>
    static int convert(Picture& picture,std::shared_ptr<Recycle>& recycle,StandardDvMetadata m,
                       const uint16_t *yuv,size_t words,int w,int h,int64_t time,const plz_tile_row *map=nullptr,
                       plz_dv_dispatch dispatch=nullptr,void *owner=nullptr,
                       std::shared_ptr<uint32_t> target={}){
        if(!yuv || time==INT64_MIN || w<2 || w>4096 || h<2 || h>2160 || ((w|h)&1) ||
           words!=size_t(w)*h*3/2)return PLZ_DV_INVALID_FRAME;
        const int rasterHeight=w==3840?2160:w==1920 && h<1080?1080:h;
        const int top=(rasterHeight-h)/2;
        if(rasterHeight!=h){
            auto area=m.active_area.value_or(std::array<uint16_t,4>{});
            if(area[0]+area[1]>=w || area[2]+area[3]>=h)return PLZ_DV_UNSUPPORTED_METADATA;
            area[2]+=top;
            area[3]+=rasterHeight-h-top;
            m.active_area=area;
        }
        const size_t pixels=size_t(w)*h;
        if constexpr(Tiled)if(!map || w!=3840 || rasterHeight!=2160)return PLZ_DV_INVALID_FRAME;
        const size_t bytes=(Tiled?plz_tiled_words(w,rasterHeight):size_t(w)*rasterHeight)*sizeof(uint32_t);
        const bool direct=bool(target);
        if(direct && (!Tiled || bytes>PLZ_DV_STRIDE || (uintptr_t(target.get())&63)))return PLZ_DV_INVALID_FRAME;
        if(!direct && !recycle)try {
            recycle=std::make_shared<Recycle>();
        }catch(const std::bad_alloc&){return PLZ_DV_NO_MEMORY;}
        Buffer dest=direct?Buffer(nullptr,std::free):recycle->take(bytes);
        auto *out=direct?target.get():dest.get();
        if(!out)return PLZ_DV_NO_MEMORY;
        std::atomic<bool> invalid{false};
        auto task=[&](int part,int total){
            // Assign complete tile rows or disjoint linear scanlines.
            // Chroma neighbours are read-only and relative to the picture.
            const int first=Tiled?128*(17*part/total):rasterHeight*part/total;
            const int last=Tiled?128*(17*(part+1)/total):rasterHeight*(part+1)/total;
            auto result=packRows<Tiled>(out,yuv,pixels,w,h,top,first,last,map,m.space,direct);
            // Each worker must drain its own streaming stores before the
            // prefix parity pass or reuse of a partially written surface.
#ifdef __SSE2__
            if(direct)_mm_sfence();
#endif
            if(result!=PLZ_DV_PACKED)
                invalid.store(true,std::memory_order_relaxed);
        };
        if(dispatch){
            dispatch(owner,[](void *job,int part,int total){
                (*static_cast<decltype(task)*>(job))(part,total);
            },&task,Tiled?17:12);
        }else task(0,1);
        if(invalid.load(std::memory_order_relaxed))return PLZ_DV_INVALID_FRAME;
        std::shared_ptr<uint32_t> owned=std::move(target);
        if(!direct)try {
            std::weak_ptr<Recycle> cache=recycle;
            owned=std::shared_ptr<uint32_t>(dest.release(),[cache,bytes](uint32_t *p){
                if(auto live=cache.lock())live->give(p,bytes);
                else std::free(p);
            });
        } catch(const std::bad_alloc&) {
            return PLZ_DV_NO_MEMORY;
        }
        picture={std::move(m),std::move(owned),w,rasterHeight,time,direct};
        return PLZ_DV_PACKED;
    }

    // Only the presentation owner knows the last acknowledged metadata ID.
    // Patch bit 4 of the blue byte in the prefix. The 24 packed bits are
    // a permutation of Y and C, so their parity is exactly parity(Y ^ C).
    int stage(Picture&& picture,bool refresh){
        auto batch=PrepareStandardDvPackets(picture.metadata,presented,refresh,picture.width,picture.height);
        if(!batch)return PLZ_DV_UNSUPPORTED_METADATA;
        for(size_t n=0;n<batch->count;n++){
            const auto& packet=batch->packets[n];
            auto *out=picture.pixels.get()+n*StandardDvPacketBatch::kPixelsPerPacket;
            for(unsigned j=0;j<StandardDvPacketBatch::kPixelsPerPacket;j++){
                unsigned bit=j%(8*packet.size());
                unsigned data=(packet[bit/8]>>(7-bit%8))&1u;
                out[j]^=(data^__builtin_parity(out[j]))<<4;
            }
        }
        // A repeated PTS after seek or retry must not alias an old flip.
        do {ticket=serial.fetch_add(1,std::memory_order_relaxed)+1;} while(!ticket);
        width=picture.width;height=picture.height;pts=picture.pts;
        raster=std::move(picture.pixels);pending=std::move(batch);
        return PLZ_DV_PACKED;
    }
public:
    int prepare(const StandardDvMetadata& m,const uint16_t *yuv,size_t words,int w,int h,int64_t time){
        std::lock_guard<std::mutex> guard(state);
        discardLocked();
        Picture picture;
        int result=convert(picture,recycle,m,yuv,words,w,h,time);
        return result==PLZ_DV_PACKED?stage(std::move(picture),false):result;
    }
};
} // namespace plzdv

// A decoder thread owns each request. Report a completed raster only after
// extracting and comparing all three repetitions of every metadata bit.
// Presentation still requires a matching signal. The one-frame analyzer
// diagnostic below is separate from all automatic playback paths.
namespace plzdv {
static std::atomic<uint64_t> report{PLZ_DV_IDLE};
inline bool verify(const Transport& tx){
    std::lock_guard<std::mutex> guard(tx.state);
    if(!tx.raster || !tx.pending || !tx.pending->count)return false;
    for(size_t n=0;n<tx.pending->count;n++){
        const auto &packet=tx.pending->packets[n];
        for(unsigned j=0;j<StandardDvPacketBatch::kPixelsPerPacket;j++){
            unsigned word=tx.raster.get()[n*StandardDvPacketBatch::kPixelsPerPacket+j];
            unsigned y=((word>>4)&0xff0)|(word&15),chroma=((word>>12)&0xff0)|((word>>4)&15);
            unsigned bit=j%(8*packet.size());
            if(unsigned(__builtin_parity(y^chroma))!=((packet[bit/8]>>(7-bit%8))&1u))return false;
        }
    }
    return true;
}
// One decoder producer and a separate presenter. Never hold the queue
// mutex during conversion or wait for conversion when resetting a link.
class Stream {
    using Picture=Transport::Picture;
    std::mutex producer;
    std::shared_ptr<Transport::Recycle> cache;
    bool refresh=false;
    // A rejected future cut belongs to a later picture, never a queued
    // predecessor or a flip that is currently awaiting completion.
    std::optional<int64_t> deferredCut;
    std::mutex lock;
    Transport tx;
    std::array<Picture,3> queue{};
    unsigned count=0;
    uint64_t generation=1;
    bool pending=false;
    unsigned timing=0;
    std::vector<uint8_t> display;
    int64_t presentedPts=INT64_MIN;
    int64_t pendingPts=INT64_MIN;
    void clear(){
        deferredCut.reset();
        queue={};count=0;pending=false;timing=0;refresh=false;tx.reset();cache.reset();
        display.clear();presentedPts=pendingPts=INT64_MIN;
        if(!++generation)++generation;
    }
public:
    uint64_t epoch(){
        std::lock_guard<std::mutex> guard(lock);
        return generation;
    }
    void reset(){
        std::lock_guard<std::mutex> guard(lock);
        clear();
    }
    bool enqueue(uint64_t id,StandardDvMetadata m,std::shared_ptr<const uint16_t> pixels,
                 size_t words,int w,int h,int64_t pts,plz_dv_dispatch dispatch=nullptr,void *owner=nullptr){
        if(!pixels || pts==INT64_MIN || (w!=1920 && w!=3840) ||
           h<2 || h%2 || h>(w==1920?1080:2160) || words!=size_t(w)*h*3/2)return false;
        std::lock_guard<std::mutex> decode(producer);
        auto ordered=[&]{
            return id==generation && pts>presentedPts && pts>pendingPts &&
                   (!count || pts>queue[count-1].pts);
        };
        const bool cut=m.scene_refresh;
        auto dropped=[&]{
            if(cut && ordered() && (!deferredCut || pts<*deferredCut))deferredCut=pts;
            return false;
        };
        std::shared_ptr<Transport::Recycle> pool;
        {
            std::lock_guard<std::mutex> guard(lock);
            if(!ordered())return false;
            if(count==queue.size())return dropped();
            pool=cache;
        }
        Picture pic;
        const auto result=Transport::convert(pic,pool,std::move(m),pixels.get(),words,w,h,pts,nullptr,dispatch,owner);
        std::lock_guard<std::mutex> guard(lock);
        if(result!=PLZ_DV_PACKED)return dropped();
        if(!ordered())return false;
        if(deferredCut && pts>=*deferredCut){
            pic.metadata.scene_refresh=true;
            deferredCut.reset();
        }
        cache=std::move(pool);
        queue[count++]=std::move(pic);
        return true;
    }
    std::optional<Scanout> acquire(uint64_t id,int64_t pts,const Sink& live,unsigned vic){
        std::lock_guard<std::mutex> guard(lock);
        if(id!=generation)return {};
        // Check for replacement before the in-flight guard. A late
        // completion from the old link must never advance the new one.
        if(!live.allows(vic) || (timing && (timing!=vic || display!=live.edid))){
            clear();return {};
        }
        if(pending)return {};
        while(count && queue[0].pts<=pts){
            auto pic=std::move(queue[0]);
            --count;
            for(unsigned i=0;i<count;i++)queue[i]=std::move(queue[i+1]);
            // An omitted scene cut must still reset display management on
            // the next picture that actually reaches the same display.
            refresh|=pic.metadata.scene_refresh;
            if(pic.pts!=pts)continue;
            if(!signal(live,vic,pic.width,pic.height))return {};
            if(tx.stage(std::move(pic),refresh)!=PLZ_DV_PACKED)return {};
            if(!verify(tx)){tx.discard();return {};}
            auto frame=tx.scanout(live,vic);
            if(!frame){tx.discard();return {};}
            if(!timing)display=live.edid;
            pending=true;pendingPts=pts;timing=vic;
            return frame;
        }
        return {};
    }
    bool complete(uint64_t ticket,bool displayed){
        std::lock_guard<std::mutex> guard(lock);
        if(!pending || !tx.complete(ticket,displayed))return false;
        if(displayed){presentedPts=pendingPts;refresh=false;}
        pendingPts=INT64_MIN;pending=false;
        return true;
    }
};

}
struct plz_dv_stream : plzdv::Stream {};
extern "C" uint64_t pleazyng_dv_epoch(plz_dv_stream *stream){
    return stream->epoch();
}
extern "C" void pleazyng_dv_flush(plz_dv_stream *stream){
    stream->reset();
}
extern "C" int pleazyng_dv_queue(plz_dv_stream *stream,uint64_t epoch,const void *raw,
                                  uint16_t *yuv,size_t words,int w,int h,int64_t pts){
    return pleazyng_dv_queue_profile(stream,epoch,raw,yuv,words,w,h,pts,0);
}
extern "C" int pleazyng_dv_queue_profile(plz_dv_stream *stream,uint64_t epoch,const void *raw,
                                          uint16_t *yuv,size_t words,int w,int h,int64_t pts,int profile){
    std::unique_ptr<uint16_t,decltype(&av_free)> owned(yuv,av_free);
    return pleazyng_dv_queue_borrowed(stream,epoch,raw,yuv,words,w,h,pts,profile,nullptr,nullptr);
}
extern "C" int pleazyng_dv_queue_borrowed(plz_dv_stream *stream,uint64_t epoch,const void *raw,
                                          const uint16_t *yuv,size_t words,int w,int h,int64_t pts,int profile,
                                          plz_dv_dispatch dispatch,void *owner){
    try {
        std::shared_ptr<const uint16_t> pixels(std::shared_ptr<const uint16_t>{},yuv);
        plzdv::StandardDvMetadata m;
        if(!stream || !pixels || !raw || !plzdv::authored(static_cast<const AVDOVIMetadata*>(raw),m,profile))return 0;
        return stream->enqueue(epoch,std::move(m),std::move(pixels),words,w,h,pts,dispatch,owner);
    } catch(const std::bad_alloc&){return 0;}
}
namespace plzdv {
static std::mutex probeLock;
static Sink probeSink;
static unsigned probeHz;
static std::optional<unsigned> probeActiveVic;
static uint64_t probeSerial,awaitingFlip;
static int64_t probeTime;
static uint64_t observed;
static std::optional<ProbeReference> reference;

// One step of CRC-32/ISO-HDLC, before the final complement.
inline uint32_t crcByte(uint32_t value,uint8_t byte){
    static constexpr auto lut=[]{
        std::array<uint32_t,256> table{};
        for(unsigned i=0;i<256;++i){
            uint32_t value=i;
            for(int bit=0;bit<8;++bit)value=(value>>1)^((value&1)?0xedb88320u:0u);
            table[i]=value;
        }
        return table;
    }();
    return (value>>8)^lut[(value^byte)&255];
}

// Compare with CarrierSequence in check_hdmi_capture.py. Include unchanged
// metadata on a new picture, but never include held, rejected or queued flips.
inline uint32_t metadataCrc32(uint32_t previous,const StandardDvPacketState& picture){
    uint32_t value=crcByte(~previous,picture.metadata_id);
    value=crcByte(value,uint8_t(picture.payload.size()>>8));
    value=crcByte(value,uint8_t(picture.payload.size()));
    for(auto byte:picture.payload)value=crcByte(value,byte);
    return ~value;
}

// Active RGB bytes in scan order. Ignore the unused alpha byte and tiling
// padding. Never retain or export the picture itself.
inline uint32_t rgbCrc(const uint32_t *raster,size_t pixels){
    uint32_t value=UINT32_MAX;
    for(size_t i=0;i<pixels;++i){
        uint32_t pixel=raster[i];
        for(int shift:{16,8,0})value=crcByte(value,uint8_t(pixel>>shift));
    }
    return ~value;
}

std::optional<ProbeReference> probeReference(const Sink& connected){
    std::lock_guard<std::mutex> guard(probeLock);
    if(!reference || !connected.allows(reference->vic) || connected.edid.empty() ||
       connected.edid!=probeSink.edid || (report.load()&255)!=PLZ_DV_PACKED)return {};
    return reference;
}
static std::atomic<const plz_tile_row*> tileMap{nullptr};
static std::atomic<int> tiled{0};

// All access under probeLock. Retain a verified tiled copy only between
// decoding the explicitly requested picture and submitting its own flip.
static WireReport wire;
static std::atomic<bool> barsRunning{false};
static std::atomic<bool> wireWaiting{false};
static Buffer wirePixels{nullptr,std::free};
static plz_output_sample wireMode;
using WireClock=std::chrono::steady_clock;
static WireClock::time_point wireDeadline;
static void clearWireLocked(WireState status){
    wirePixels.reset();
    wire={status};
    wireWaiting.store(wire.waiting());
}
static void updateWireLocked(){
    if(!wire.waiting())return;
    if(WireClock::now()>=wireDeadline){
        clearWireLocked(WireState::Expired);
        if(report.load()==PLZ_DV_ARMED)report.store(PLZ_DV_IDLE);
    }else if(wire.state==WireState::Armed && report.load()!=PLZ_DV_PROCESSING &&
             report.load()!=PLZ_DV_ARMED)clearWireLocked(WireState::Refused);
}
WireReport wireReport(){
    std::lock_guard<std::mutex> guard(probeLock);
    updateWireLocked();
    return wire;
}
void cancelWire(){
    std::lock_guard<std::mutex> guard(probeLock);
    if(!wire.waiting())return;
    clearWireLocked(WireState::Cancelled);
    if(report.load()==PLZ_DV_ARMED)report.store(PLZ_DV_IDLE);
}
static bool wireSinkLocked(int (*readEdid)(uint8_t*),const Sink& expected){
    uint8_t reply[PLZ_VIDEOOUT_EDID_BYTES]={};
    try {
        return readEdid && readEdid(reply)==PLZ_EDID_READ &&
               parseVideoOutEdid(reply,sizeof(reply)).edid==expected.edid;
    }catch(const std::bad_alloc&){return false;}
}

// The test borrows one decoded picture synchronously and keeps at most one
// carrier until the renderer retires the corresponding flip. Only an
// explicitly armed analyzer sequence can replace a compatibility picture.
// Shared ownership lets the UI stop a test while a decoder is packing it.
struct Sequence {
    Stream stream;
    Sink sink;
    unsigned hz=0,activeVic=0,waited=0;
    std::optional<plz_output_sample> timing;
    std::optional<int> sourceProfile;
    uint64_t token=0,ticket=0;
    SequenceSample next{};
    bool analyzer=false,submitted=false;
    Buffer pixels{nullptr,std::free};
    WireClock::time_point deadline{};
};
static SequenceReport measurements;
static std::shared_ptr<Sequence> sequence,claimedSequence;
static std::atomic<bool> pendingSample{false};
static std::atomic<bool> analyzerArmed{false};
static void endSequence(SequenceState state){
    if(!sequence)return;
    pendingSample.store(false);
    analyzerArmed.store(false);
    measurements.state=state;
    sequence.reset();
    if(report.load()!=PLZ_DV_PROCESSING)report.store(PLZ_DV_IDLE);
}
static void expireAnalyzerLocked(){
    if(sequence && sequence->analyzer && WireClock::now()>=sequence->deadline)
        endSequence(SequenceState::Expired);
}
SequenceReport sequenceReport(){
    std::lock_guard<std::mutex> guard(probeLock);
    expireAnalyzerLocked();
    return measurements;
}
void stopSequence(){
    std::lock_guard<std::mutex> guard(probeLock);
    endSequence(SequenceState::Cancelled);
}
#include "dv_bridge.hpp"
static bool startSequenceLocked(const Sink& connected,unsigned hz,unsigned activeVic,const plz_output_sample *mode){
    if(bridge)return false;
    expireAnalyzerLocked();
    if(barsRunning.load() || report.load()==PLZ_DV_PROCESSING || sequence || wire.state==WireState::Submitted)return false;
    if(mode && (wire.waiting() || !tileMap.load() || !wireEligible(connected,*mode) ||
                connected.status!=SinkStatus::Standard || !videoOutUhd(activeVic)))return false;
    clearWireLocked(WireState::Idle);
    measurements={};
    try {
        auto test=std::make_shared<Sequence>();
        test->hz=hz;
        if(connected.status==SinkStatus::Standard && !connected.edid.empty()){
            test->sink=connected;
            test->activeVic=activeVic;
            if(mode){
                test->timing=*mode;
                test->analyzer=measurements.analyzer=true;
                test->deadline=WireClock::now()+std::chrono::seconds(60);
                analyzerArmed.store(true);
            }
        }else{
            // A virtual TV for an offline console, independent of saved EDIDs.
            measurements.virtualSink=true;
            test->sink.status=SinkStatus::Standard;
            test->sink.uhd60=true;
            for(unsigned vic:{16,31,32,33,34,93,94,95,96,97})test->sink.modes[vic]=true;
        }
        sequence=std::move(test);
    } catch(const std::bad_alloc&){measurements.state=SequenceState::NoMemory;return false;}
    awaitingFlip=observed=0;
    reference.reset();
    tiled.store(0);
    measurements.state=SequenceState::Sampling;
    report.store(PLZ_DV_ARMED);
    return true;
}
void startSequence(const Sink& connected,unsigned hz,unsigned activeVic){
    std::lock_guard<std::mutex> guard(probeLock);
    startSequenceLocked(connected,hz,activeVic,nullptr);
}
bool armAnalyzerSequence(const Sink& connected,const plz_output_sample& mode){
    std::lock_guard<std::mutex> guard(probeLock);
    return startSequenceLocked(connected,0,plz_output_vic(&mode),&mode);
}
bool armWire(const Sink& connected,const plz_output_sample& mode){
    std::lock_guard<std::mutex> guard(probeLock);
    if(bridge)return false;
    if(barsRunning.load() || !wireEligible(connected,mode) || !tileMap.load() || sequence || report.load()==PLZ_DV_PROCESSING ||
       wire.state==WireState::Submitted || wire.waiting())return false;
    try {probeSink=connected;} catch(const std::bad_alloc&){return false;}
    if(measurements.analyzer)measurements={};
    probeActiveVic=plz_output_vic(&mode);
    probeHz=0;
    awaitingFlip=observed=0;
    reference.reset();
    tiled.store(0);
    wireMode=mode;
    wireDeadline=WireClock::now()+std::chrono::seconds(60);
    clearWireLocked(WireState::Armed);
    report.store(PLZ_DV_ARMED);
    return true;
}
static uint64_t prepareSample(const std::shared_ptr<Sequence>& run,const void *raw,const uint16_t *yuv,
                              int w,int h,int64_t time,int profile,plz_dv_dispatch dispatch,void *owner){
    auto fail=[](SequenceState state){
        std::lock_guard<std::mutex> guard(probeLock);
        endSequence(state);
        report.store(PLZ_DV_IDLE);
        return uint64_t(0);
    };
    try {
        if(!yuv)return fail(SequenceState::NoMemory);
        // A new decoder can start at a larger PTS. Don't join its samples
        // to a previous movie, even when both links use the same VIC.
        if(run->sourceProfile && *run->sourceProfile!=profile)
            return fail(SequenceState::Discontinuity);
        run->sourceProfile=profile;
        StandardDvMetadata m;
        if(!raw || !authored(static_cast<const AVDOVIMetadata*>(raw),m,profile))
            return fail(SequenceState::Unsupported);
        unsigned vic=0;
        for(unsigned v:{93,94,95,96,97,32,33,34,31,16}){
            if(run->hz && run->hz!=nominalHz(v))continue;
            if(!run->hz && run->activeVic && v!=run->activeVic)continue;
            if(signal(run->sink,v,w,w==3840?2160:1080)){vic=v;break;}
        }
        if(!vic)return fail(SequenceState::Unsupported);
        auto& stream=run->stream;
        const auto epoch=stream.epoch();
        std::shared_ptr<const uint16_t> borrowed(std::shared_ptr<const uint16_t>{},yuv);
        if(!stream.enqueue(epoch,std::move(m),borrowed,size_t(w)*h*3/2,w,h,time,dispatch,owner))
            return fail(SequenceState::Discontinuity);
        auto frame=stream.acquire(epoch,time,run->sink,vic);
        if(!frame || !VendorImages(frame->infoframes).valid(vic))return fail(SequenceState::Unsupported);
        // verify() in acquire checked the three copies of each embedded bit.
        // Hash only the packet-bearing pixels to keep sampling inexpensive.
        auto crc=rgbCrc(frame->raster.get(),frame->packets*StandardDvPacketBatch::kPixelsPerPacket);
        Buffer pixels{nullptr,std::free};
        uint32_t rasterCrc=0;
        if(run->analyzer){
            auto map=tileMap.load();
            if(!map || frame->width!=3840 || frame->height!=2160)return fail(SequenceState::Unsupported);
            size_t words=plz_tiled_words(frame->width,frame->height);
            pixels.reset(static_cast<uint32_t*>(std::calloc(words,sizeof(uint32_t))));
            if(!pixels)return fail(SequenceState::NoMemory);
            if(!plz_tile_carrier(map,frame->raster.get(),frame->width,frame->height,pixels.get(),words) ||
               !plz_verify_tiles(map,frame->raster.get(),frame->width,frame->height,pixels.get(),words))
                return fail(SequenceState::Unsupported);
            rasterCrc=rgbCrc(frame->raster.get(),size_t(frame->width)*frame->height);
        }
        std::lock_guard<std::mutex> guard(probeLock);
        expireAnalyzerLocked();
        if(sequence!=run){report.store(PLZ_DV_IDLE);return 0;}
        if(!++probeSerial)++probeSerial;
        run->token=probeSerial;
        run->ticket=frame->ticket;
        run->next={time,0,crc,unsigned(frame->packets),frame->metadataId,profile?unsigned(profile):7u,rasterCrc};
        run->pixels=std::move(pixels);
        run->submitted=false;
        run->waited=0;
        measurements.vic=vic;
        report.store(PLZ_DV_IDLE);
        pendingSample.store(true);
        return run->token;
    } catch(const std::bad_alloc&){return fail(SequenceState::NoMemory);}
}
}
extern "C" int pleazyng_dv_wire_copy(uint64_t token,int64_t pts,const plz_output_sample *before,
        int width,int height,size_t bytes,int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t)){
    using namespace plzdv;
    std::lock_guard<std::mutex> guard(probeLock);
    updateWireLocked();
    expireAnalyzerLocked();
    if(token && sequence && sequence->analyzer && token==sequence->token && pendingSample.load()){
        auto& run=*sequence;
        if(run.submitted || !run.pixels || !before || !copy || pts!=run.next.pts ||
           !run.timing || !plz_same_timing(&*run.timing,before) || !wireEligible(run.sink,*before) ||
           width!=3840 || height!=2160 || bytes!=plz_tiled_words(width,height)*sizeof(uint32_t) ||
           !wireSinkLocked(readEdid,run.sink)){
            endSequence(SequenceState::DisplayChanged);
            return 0;
        }
        copy(run.pixels.get(),bytes);
        run.pixels.reset();
        run.submitted=true;
        return 1;
    }
    if(!token || wire.state!=WireState::Ready || token!=wire.token)return 0;
    if(token!=awaitingFlip || pts!=probeTime || !before || !copy || !wirePixels ||
       !wireEligible(probeSink,*before) || !plz_same_timing(&wireMode,before) ||
       width!=int(before->width) || height!=int(before->height) ||
       !bytes || bytes!=plz_tiled_words(width,height)*sizeof(uint32_t) || !wireSinkLocked(readEdid,probeSink)){
        clearWireLocked(WireState::Refused);
        return 0;
    }
    copy(wirePixels.get(),bytes);
    wirePixels.reset();
    wire.state=WireState::Submitted;
    wireWaiting.store(false);
    return 1;
}
extern "C" void pleazyng_dv_sequence_flip(uint64_t token,int64_t pts,uint64_t marker,
        const plz_output_sample *before,const plz_output_sample *after,int (*readEdid)(uint8_t*)){
    using namespace plzdv;
    if(token || wireWaiting.load() || analyzerArmed.load()){
        std::lock_guard<std::mutex> guard(probeLock);
        updateWireLocked();
        expireAnalyzerLocked();
        if(wire.state==WireState::Submitted && wire.token==token){
            wire.marker=marker;
            wire.state=marker && pts==probeTime && before && after &&
                plz_same_timing(&wireMode,before) && plz_same_timing(before,after) &&
                wireSinkLocked(readEdid,probeSink)?WireState::Retired:WireState::Changed;
            return;
        }
    }
    if(!pendingSample.load())return;
    std::lock_guard<std::mutex> guard(probeLock);
    if(!sequence || !pendingSample.load())return;
    auto& run=*sequence;
    if(!token || token!=run.token){
        if(++run.waited>=120)endSequence(SequenceState::MissedFlip);
        return;
    }
    if(!marker || pts!=run.next.pts || (run.analyzer && !run.submitted) ||
       (measurements.count && marker<=measurements.samples[measurements.count-1].marker)){
        endSequence(SequenceState::MissedFlip);return;
    }
    if(!measurements.virtualSink){
        uint8_t reply[PLZ_VIDEOOUT_EDID_BYTES]={};
        try {
            if(!readEdid || readEdid(reply)!=PLZ_EDID_READ ||
               parseVideoOutEdid(reply,sizeof(reply)).edid!=run.sink.edid){
                endSequence(SequenceState::DisplayChanged);return;
            }
        } catch(const std::bad_alloc&){endSequence(SequenceState::NoMemory);return;}
        // Two individually stable flips can straddle a link change, even
        // when VIC and EDID stay identical (e.g. 23.976 to 24 Hz).
        if(before && after && plz_same_timing(before,after) && plz_output_vic(after)==measurements.vic &&
           (!run.timing || plz_same_timing(&*run.timing,before))){
            if(!run.timing)run.timing=*after;
            ++measurements.stableTiming;
        }else if(run.activeVic && !run.hz){endSequence(SequenceState::DisplayChanged);return;}
    }
    if(!run.stream.complete(run.ticket,true)){endSequence(SequenceState::Discontinuity);return;}
    pendingSample.store(false);
    run.next.marker=marker;
    measurements.samples[measurements.count++]=run.next;
    if(measurements.count==measurements.samples.size())endSequence(SequenceState::Complete);
    else report.store(PLZ_DV_ARMED);
}
namespace plzdv {

void requestProbe(const Sink& connected,unsigned hz,std::optional<unsigned> activeVic){
    std::lock_guard<std::mutex> guard(probeLock);
    if(bridge)return;
    if(barsRunning.load() || report.load()==PLZ_DV_PROCESSING || wire.state==WireState::Submitted)return;
    clearWireLocked(WireState::Idle);
    endSequence(SequenceState::Cancelled);
    awaitingFlip=0;
    observed=0;
    reference.reset();
    tiled.store(0);
    probeSink=connected;probeHz=hz;probeActiveVic=hz?std::nullopt:activeVic;
    report.store(PLZ_DV_ARMED);
}
}
extern "C" void pleazyng_dv_set_tilemap(const plz_tile_row *map){
    plzdv::tileMap.store(plz_tile_map_valid(map)?map:nullptr);
}
extern "C" int pleazyng_dv_tiled(){return plzdv::tiled.load();}
extern "C" void pleazyng_dv_request(){plzdv::requestProbe({});}
extern "C" int pleazyng_dv_claim(){
    if(plzdv::report.load()!=PLZ_DV_ARMED)return 0;
    std::lock_guard<std::mutex> guard(plzdv::probeLock);
    plzdv::updateWireLocked();
    plzdv::expireAnalyzerLocked();
    plzdv::expireBridgeLocked();
    uint64_t armed=PLZ_DV_ARMED;
    if(!plzdv::report.compare_exchange_strong(armed,PLZ_DV_PROCESSING))return 0;
    plzdv::claimedSequence=plzdv::sequence;
    plzdv::claimedBridge=plzdv::bridge;
    return 1;
}
extern "C" plz_dv_report pleazyng_dv_status(){
    auto value=plzdv::report.load();
    return {int(value&255),int((value>>8)&65535),int((value>>24)&65535),int((value>>40)&255),int((value>>48)&255)};
}
extern "C" void pleazyng_dv_observe_flip(uint64_t token,int64_t pts){
    using namespace plzdv;
    std::lock_guard<std::mutex> guard(probeLock);
    if(token && token==awaitingFlip && pts==probeTime){
        if(wire.state!=WireState::Submitted || wire.token!=token)observed=token;
        awaitingFlip=0;
    }
}
extern "C" void pleazyng_dv_revoke(uint64_t token){
    using namespace plzdv;
    std::lock_guard<std::mutex> guard(probeLock);
    if(token==awaitingFlip)awaitingFlip=0;
    if(token && wire.token==token && (wire.waiting() || wire.state==WireState::Submitted))
        clearWireLocked(WireState::Refused);
    if(token && sequence && sequence->token==token)endSequence(SequenceState::Discontinuity);
    if(token && bridge && token==bridge->newest)endBridgeLocked(BridgeState::Stopped);
}
extern "C" int pleazyng_dv_observed(){return pleazyng_dv_observed_token()!=0;}
extern "C" uint64_t pleazyng_dv_observed_token(){
    std::lock_guard<std::mutex> guard(plzdv::probeLock);
    return plzdv::observed;
}
extern "C" uint64_t pleazyng_dv_finish(const void *raw,const uint16_t *yuv,int w,int h,int64_t time){
    return pleazyng_dv_finish_profile(raw,yuv,w,h,time,0);
}
extern "C" uint64_t pleazyng_dv_finish_profile(const void *raw,const uint16_t *yuv,int w,int h,
                                                int64_t time,int profile){
    return pleazyng_dv_finish_sliced(raw,yuv,w,h,time,profile,nullptr,nullptr);
}
extern "C" uint64_t pleazyng_dv_finish_sliced(const void *raw,const uint16_t *yuv,int w,int h,
                                               int64_t time,int profile,plz_dv_dispatch dispatch,void *owner){
    using namespace plzdv;
    std::shared_ptr<Sequence> run;
    std::shared_ptr<BridgeSession> live;
    {
        std::lock_guard<std::mutex> guard(probeLock);
        live=std::move(claimedBridge);
        run=std::move(claimedSequence);
        if(run && run!=sequence){report.store(PLZ_DV_IDLE);return 0;}
    }
    if(live)return prepareBridge(live,raw,yuv,w,h,time,profile,dispatch,owner);
    if(run)return prepareSample(run,raw,yuv,w,h,time,profile,dispatch,owner);
    StandardDvMetadata m;
    if(!raw){report.store(PLZ_DV_NO_PAIR);return 0;}
    if(!yuv){report.store(PLZ_DV_NO_MEMORY);return 0;}
    try {
        if(!authored(static_cast<const AVDOVIMetadata*>(raw),m,profile)){report.store(PLZ_DV_UNSUPPORTED_METADATA);return 0;}
        Sink connected;
        unsigned hz;
        std::optional<unsigned> activeVic;
        {
            std::lock_guard<std::mutex> guard(probeLock);
            connected=probeSink;hz=probeHz;activeVic=probeActiveVic;
        }
        // Auto follows a known progressive output exactly. If the display
        // cannot take that mode, retain only the packed frame test.
        for(unsigned vic:{93,94,95,96,97,32,33,34,31,16}){
            if((activeVic && *activeVic!=vic) || (hz && nominalHz(vic)!=hz))continue;
            if(!signal(connected,vic,w,w==3840?2160:1080))continue;
            Stream probe;
            // The caller keeps its allocation through this synchronous test.
            std::shared_ptr<const uint16_t> borrowed(std::shared_ptr<const uint16_t>{},yuv);
            if(!probe.enqueue(probe.epoch(),m,borrowed,size_t(w)*h*3/2,w,h,time,dispatch,owner))break;
            auto frame=probe.acquire(probe.epoch(),time,connected,vic);
            if(!frame)break; // Use the carrier path for a specific error code.
            // Verify before giving an analyzer test access to any bytes.
            Buffer dest{nullptr,std::free};
            if(auto map=tileMap.load()){
                size_t words=plz_tiled_words(frame->width,frame->height);
                dest.reset(static_cast<uint32_t*>(std::calloc(words,sizeof(uint32_t))));
                if(!dest){report.store(PLZ_DV_NO_MEMORY);return 0;}
                if(!plz_tile_carrier(map,frame->raster.get(),frame->width,frame->height,dest.get(),words) ||
                   !plz_verify_tiles(map,frame->raster.get(),frame->width,frame->height,dest.get(),words)){
                    report.store(PLZ_DV_INVALID_FRAME);return 0;
                }
                tiled.store(1);
            }
            auto crc=rgbCrc(frame->raster.get(),size_t(frame->width)*frame->height);
            probe.complete(frame->ticket,false);
            std::lock_guard<std::mutex> guard(probeLock);
            if(!++probeSerial)++probeSerial;
            awaitingFlip=probeSerial;probeTime=time;
            reference=ProbeReference{crc,time,vic};
            updateWireLocked();
            if(wire.state==WireState::Armed && dest){
                wirePixels=std::move(dest);
                wire.state=WireState::Ready;
                wire.token=awaitingFlip;
            }
            report.store(PLZ_DV_PACKED|(uint64_t(frame->width)<<8)|(uint64_t(frame->height)<<24)|
                         (uint64_t(frame->packets)<<40)|(uint64_t(vic)<<48));
            return awaitingFlip;
        }
        Transport tx;
        int state=tx.prepare(m,yuv,size_t(w)*h*3/2,w,h,time);
        if(state!=PLZ_DV_PACKED){report.store(state);return 0;}
        if(!verify(tx)){report.store(PLZ_DV_INVALID_FRAME);return 0;}
        report.store(PLZ_DV_PACKED|(uint64_t(tx.width)<<8)|(uint64_t(tx.height)<<24)|(uint64_t(tx.pending->count)<<40));
    } catch(const std::bad_alloc&){report.store(PLZ_DV_NO_MEMORY);}
    return 0;
}

#include "dv_bars.hpp"

extern "C" void pleazyng_dv_close_videoout(){
    plzdv::cancelBars();
    plzdv::stopBridge();
    plzdv::icc::videoOwner.modeset();
}
