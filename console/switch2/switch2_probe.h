// SPDX-License-Identifier: GPL-3.0-or-later
// Switch 2 probe logic, host-verifiable. The kaiHEN build in
// switch2_probe.cpp calls these; the tests share them without the SDK.
#pragma once
#include "console_caps.hpp"

namespace plz::console::switch2probe {

#if defined(__SWITCH2__)
#include <switch2/video/decoder.h>
#endif

inline ProbeResult probeSwitch2(bool onConsole){
    ProbeResult r=expectedSwitch2();
    (void)onConsole;
#if defined(__SWITCH2__)
    if(gsvInitialize()==0 && viddecInitialize()==0){
        Dimensions fourK{3840,2160,30};
        for(size_t i=0;i<static_cast<size_t>(Codec::Count);++i){
            Codec c=static_cast<Codec>(i);
            if(!Switch2Viddec::hasHardware(c)){
                r.detail+="hevc no-hardware; ";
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
        r.detail+=" rc=0x"+std::to_string(rc60);
    }else r.detail="gsv/viddec initialize failed";
#endif
    return r;
}

} // namespace plz::console::switch2probe
