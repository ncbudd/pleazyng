// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_output.hpp"
#include <cassert>
#include <cstdio>
#ifdef PLZ_COMPARE_LINUX
#include "../../linux/runner/mpv/standard_dv_carrier.h"
#endif

int main(){
    using namespace plzdv;
    StandardDvMetadata m;
    m.opponent_to_rgb_q13={9574,0,13802,9574,-1540,-5348,9574,17610,0};
    m.rgb_to_lms_q14={7222,8771,390,2654,12430,1300,0,422,15962};
    m.source_min_pq=16;m.source_max_pq=3079;m.source_diagonal=42;
    m.level1={50,2999,1200};
    m.active_area=std::array<uint16_t,4>{0,0,12,12};
    m.level2={{3079,2010,2012,2120,2000,2022,UINT16_MAX},{2099,2030,2020,2080,2040,1980,5}};
    constexpr int w=3840,h=2160,pixels=w*h;
    std::vector<uint16_t> yuv(pixels*3/2);
    for(size_t i=0;i<yuv.size();i++)yuv[i]=(i*47+i/659+23)%4096;
    Transport tx;
    auto pack=[&]{return tx.prepare(m,yuv.data(),yuv.size(),w,h,4294967298LL);};
    assert(pack()==PLZ_DV_PACKED && tx.pending->count==2 && verify(tx));
    assert(tx.pts==4294967298LL && tx.width==w && tx.height==h);
    for(int i=0;i<pixels;i++){
        auto value=tx.raster.get()[i];
        assert(((value>>4&0xff0)|(value&15))==yuv[i]);
    }
#ifdef PLZ_COMPARE_LINUX
    mpv::StandardDvMetadata ref;
    ref.opponent_to_rgb_q13=m.opponent_to_rgb_q13;ref.rgb_to_lms_q14=m.rgb_to_lms_q14;
    ref.source_min_pq=m.source_min_pq;ref.source_max_pq=m.source_max_pq;ref.source_diagonal=m.source_diagonal;
    ref.level1=m.level1;ref.level2=m.level2;ref.active_area=m.active_area;
    auto batch=mpv::PrepareStandardDvPackets(ref,{},true,w,h);
    assert(batch && batch->packets==tx.pending->packets);
    std::vector<uint32_t> prior(pixels);
    std::vector<uint16_t> chroma(pixels*2);
    for(int c=0;c<2;c++)for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        auto in=yuv.data()+pixels+c*(pixels/4)+x/2;
        int row=std::clamp(y/2+((y&1)?1:-1),0,h/2-1);
        chroma[c*pixels+y*w+x]=(3*in[(y/2)*(w/2)]+in[row*(w/2)]+2)/4;
    }
    std::array<mpv::StandardDvPlane,3> planes={{{yuv.data(),w,pixels},{chroma.data(),w,pixels},{chroma.data()+pixels,w,pixels}}};
    assert(mpv::PackStandardDvCarrier(planes,w,h,*batch,prior.data(),w,pixels));
    assert(std::equal(prior.begin(),prior.end(),tx.raster.get()));
    puts("Linux and PS5 carriers match for every packed 4K pixel");
#endif
    tx.raster.get()[4096]^=16;assert(!verify(tx));
    yuv.back()=4096;assert(pack()==PLZ_DV_INVALID_FRAME && !tx.pending && !tx.raster);
    yuv.back()=0;
    assert(tx.prepare(m,yuv.data(),yuv.size()-1,w,h,0)==PLZ_DV_INVALID_FRAME);
    m.level2[0]=m.level2[1];assert(pack()==PLZ_DV_UNSUPPORTED_METADATA);
    m.level2.clear();
    assert(pleazyng_dv_status().state==PLZ_DV_IDLE);
    pleazyng_dv_request();assert(pleazyng_dv_claim() && !pleazyng_dv_claim());
    pleazyng_dv_finish(nullptr,yuv.data(),w,h,100);assert(pleazyng_dv_status().state==PLZ_DV_NO_PAIR);
#if LIBAVUTIL_VERSION_MAJOR >= 59
    struct {
        AVDOVIMetadata md;
        AVDOVIRpuDataHeader head;
        AVDOVIColorMetadata color;
        AVDOVIDmData blocks[4];
    } fixture{};
    auto &md=fixture.md;
    md.header_offset=offsetof(decltype(fixture),head);md.color_offset=offsetof(decltype(fixture),color);
    md.ext_block_offset=offsetof(decltype(fixture),blocks);md.ext_block_size=sizeof(AVDOVIDmData);md.num_ext_blocks=3;
    fixture.head.vdr_bit_depth=12;fixture.head.bl_bit_depth=fixture.head.el_bit_depth=10;
    auto &c=fixture.color;
    c.signal_bit_depth=12;c.signal_full_range_flag=1;c.signal_eotf=UINT16_MAX;
    for(int i=0;i<9;i++){
        c.ycc_to_rgb_matrix[i]={m.opponent_to_rgb_q13[i],8192};c.rgb_to_lms_matrix[i]={m.rgb_to_lms_q14[i],16384};
        if(i<3)c.ycc_to_rgb_offset[i]={1,i?2:16};
    }
    c.source_min_pq=m.source_min_pq;c.source_max_pq=m.source_max_pq;
    fixture.blocks[0].level=1;fixture.blocks[0].l1={50,2999,1200};
    fixture.blocks[1].level=5;fixture.blocks[1].l5={0,0,12,12};
    fixture.blocks[2].level=254;
    pleazyng_dv_request();assert(pleazyng_dv_claim());pleazyng_dv_finish(&md,yuv.data(),w,h,100);
    auto result=pleazyng_dv_status();
    assert(result.state==PLZ_DV_PACKED && result.width==w && result.height==h && result.packets==1);
    fixture.blocks[2].level=8;assert(!authored(&md,m));
    fixture.blocks[2].level=1;assert(!authored(&md,m));
    fixture.blocks[2].level=254;fixture.head.disable_residual_flag=1;assert(!authored(&md,m));
    puts("FFmpeg display metadata validation and full-size carrier readback passed");
#endif
    puts("4K Standard DV carrier, metadata repetition and rejection tests passed");
}
