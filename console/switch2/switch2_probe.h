// SPDX-License-Identifier: GPL-3.0-or-later
// Switch 2 probe logic, host-verifiable. The kaiHEN build in
// switch2_probe.cpp calls these; the tests share them without the SDK.
#pragma once
#include "console_caps.hpp"

#if defined(__SWITCH2__)
#include <switch.h>
#include <switch2/services/vi2.h>
#include <switch2/video/decoder.h>
#endif

namespace plz::console::switch2probe {

inline ProbeResult probeSwitch2(bool onConsole){
    ProbeResult r=expectedSwitch2();
    (void)onConsole;
#if defined(__SWITCH2__)
    {
        NWindow *window=nwindowGetDefault();
        Vi2Display *display=nullptr;
        if(window && R_SUCCEEDED(nwindowGetVi2Display(window,&display)) && display){
            struct { u64 format; u16 peak, unknown[3]; } status={0};
            u16 white=0;
            Result hrc=tipcDispatchInOut(vi2GetServiceSession(),104,display->name,status);
            Result wrc=R_SUCCEEDED(hrc)?tipcDispatchInOut(vi2GetServiceSession(),105,display->name,white):hrc;
            if(R_SUCCEEDED(hrc)&&R_SUCCEEDED(wrc))
                r.detail+="hdrStatus="+std::to_string(status.format)+",peak="+std::to_string(status.peak)+
                          ",white="+std::to_string(white)+"; ";
            else
                r.detail+="hdrStatusErr="+std::to_string(hrc)+"/"+std::to_string(wrc)+"; ";
        }else r.detail+="hdrDisplay=none; ";
    }
    const bool root=R_SUCCEEDED(gsvInitialize());
    if(root && R_SUCCEEDED(viddecInitialize())){
        Dimensions fourK{3840,2160,30};
        for(size_t i=0;i<static_cast<size_t>(Codec::Count);++i){
            Codec c=static_cast<Codec>(i);
            if(!Switch2Viddec::hasHardware(c)){
                r.detail+="hevc=no SDK work-size entry; ";
                continue;
            }
            VideoDecoder decoder{};
            VideoDecoderConfig config{};
            switch(c){
                case Codec::H264:config.codec=ViddecCodec_H264;break;
                case Codec::Vp9:config.codec=ViddecCodec_Vp9;break;
                case Codec::Av1:config.codec=ViddecCodec_Av1;break;
                case Codec::Vp8:config.codec=ViddecCodec_Vp8;break;
                default:continue;
            }
            config.width=fourK.width;config.height=fourK.height;
            config.frame_rate=fourK.fps;
            config.image_count=VIDEO_DECODER_DEFAULT_IMAGES;
            config.tiling=c==Codec::Av1?ViddecTilingMode_BlockLinear
                                       :ViddecTilingMode_PitchLinear;
            static constexpr uint8_t emptySps[]={0,0,0,1,0x67,0x42,0,0,0,0,0,0,0};
            config.codec_config=emptySps;
            config.codec_config_size=sizeof(emptySps);
            Result rc=videoDecoderCreate(&decoder,&config);
            bool created=R_SUCCEEDED(rc);
            if(created)videoDecoderClose(&decoder);
            r.detail+=std::string(codecName(c))+
                      (created?" hw4k30=ok":" hw4k30=fail");
            r.detail+=" rc=0x"+std::to_string(rc)+"; ";
        }
        bool created=false;
        VideoDecoder decoder{};
        VideoDecoderConfig config{};
        config.codec=ViddecCodec_Av1;config.width=3840;config.height=2160;
        config.frame_rate=60;config.image_count=VIDEO_DECODER_DEFAULT_IMAGES;
        config.tiling=ViddecTilingMode_BlockLinear;
        static constexpr uint8_t emptySps[]={0,0,0,1,0x67,0x42,0,0,0,0,0,0,0};
        config.codec_config=emptySps;config.codec_config_size=sizeof(emptySps);
        Result rc60=videoDecoderCreate(&decoder,&config);
        created=R_SUCCEEDED(rc60);
        if(created)videoDecoderClose(&decoder);
        r.pixelRateFits4k60=false;
        r.detail+=created?"4k60=accepted":"4k60=rejected";
        r.detail+=" rc=0x"+std::to_string(rc60)+"; ";
        // HEVC is codec slot 2, absent from ViddecCodec and the work-size
        // table. Probe it directly so a console run captures the GSV1 gate's
        // exact result without replacing the CPU decoder.
        static const uint8_t hevcConfig[64]={
            0,0,0,1,0x40,1,0x0c,1,0,0,0,1,0x42,1,1,1,0,0,0,1,0x44,1,0xc0
        };
        VideoDecoder hevc{};
        Result hopen=viddecOpenDecoder(&hevc.decoder);
        hevc.decoder_open=R_SUCCEEDED(hopen);
        Result hinit=hopen;
        if(R_SUCCEEDED(hopen)){
            constexpr u64 hevcWorkSize=320ull*1024*1024;
            hevc.work_size=hevcWorkSize;
            hevc.work=std::aligned_alloc(0x1000,hevcWorkSize);
            if(hevc.work){
                armDCacheFlush(hevc.work,hevcWorkSize);
                ViddecDecoderConfig hc{};
                hc.codec=static_cast<ViddecCodec>(2);
                hc.input_format=3;
                hc.output_format=ViddecOutputFormat_Nv12;
                hc.output_mode=1;
                hc.width=3840;hc.height=2160;hc.frame_rate=30;
                hc.max_input_size=3840ull*2160*3/2;
                hinit=viddecDecoderInitialize(&hevc.decoder,&hc,hevc.work,hevcWorkSize,hevcConfig,sizeof(hevcConfig));
            }else hinit=MAKERESULT(Module_Libnx,LibnxError_OutOfMemory);
        }
        // Wait for transfer memory to be returned before releasing it.
        videoDecoderClose(&hevc);
        viddecExit();
        r.detail+="hevcRaw codec=2 init="+std::to_string(hinit)+" open="+std::to_string(hopen)+"; ";
    }else r.detail+="gsv/viddec initialize failed";
    if(root)gsvExit();
#endif
    return r;
}

} // namespace plz::console::switch2probe
