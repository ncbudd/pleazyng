// SPDX-License-Identifier: GPL-3.0-or-later
// Switch 2 probe logic, host-verifiable. The kaiHEN build in
// switch2_probe.cpp calls these; the tests share them without the SDK.
#pragma once
#include "console_caps.hpp"

#if defined(__SWITCH2__)
#include <switch.h>
#include <switch2/services/vi2.h>
#include <switch2/video/decoder.h>
#include <switch/kernel/tmem.h>
#include <switch/services/set.h>
#endif

namespace plz::console::switch2probe {

#if defined(__SWITCH2__)
static inline Result probeCreatorCodec2(TipcService *creator){
    Handle dh=INVALID_HANDLE;
    Result rc=tipcDispatch(creator,1,
        .out_handle_attrs={SfOutHandleAttr_HipcMove},
        .out_handles=&dh);
    if(R_FAILED(rc)||dh==INVALID_HANDLE)
        return R_FAILED(rc)?rc:MAKERESULT(Module_Libnx,LibnxError_BadInput);
    TipcService dec{};
    tipcCreate(&dec,dh);
    constexpr u64 wsize=320ull*1024*1024;
    void *work=std::aligned_alloc(0x1000,wsize);
    Result r201=MAKERESULT(Module_Libnx,LibnxError_OutOfMemory);
    if(work){
        armDCacheFlush(work,wsize);
        TransferMemory tmem{};
        Result rt=tmemCreateFromMemory(&tmem,work,wsize,Perm_None);
        if(R_SUCCEEDED(rt)){
            struct { u64 work_size; u32 codec,input_format,output_format,output_mode; } in={
                wsize,2,3,(u32)ViddecOutputFormat_Nv12,1
            };
            r201=tipcDispatchIn(&dec,201,in,
                .in_num_handles=1,
                .in_handles={tmem.handle});
            tmemCloseHandle(&tmem);
        }else r201=rt;
        if(R_SUCCEEDED(r201))tipcDispatchWithoutResult(&dec,115);
        if(R_FAILED(r201))std::free(work);
    }
    tipcClose(&dec);
    return r201;
}
#endif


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
    if(root){
        SetSysFirmwareVersion fw{};
        if(R_SUCCEEDED(setsysInitialize())){
            if(R_SUCCEEDED(setsysGetFirmwareVersion(&fw))){
                size_t n=0;
                while(n<sizeof(fw.display_version)&&fw.display_version[n])++n;
                r.detail+="fw="+std::string(fw.display_version,n)+"|"+fw.platform+"; ";
            }
            setsysExit();
        }
        // Root commands 904/921/922 are the ForSystem video decoder path.
        // Probe whether an application can acquire it, what the u32 argument
        // means, and whether its decoder accepts codec slot 2 (HEVC).
        u64 program_id=0;
        svcGetInfo(&program_id, InfoType_ProgramId, CUR_PROCESS_HANDLE, 0);
        const u32 program_low=static_cast<u32>(program_id);
        const u32 aruid_low=static_cast<u32>(appletGetAppletResourceUserId());
        const u32 forSystemArgs[]={0,1,2,3,4,0xFFFFFFFFu,program_low,aruid_low};
        for(u32 arg:forSystemArgs){
            Result r901=gsvCheckVideoDecoderAccess();
            Result r904=r901, r201=r901;
            Handle h=INVALID_HANDLE;
            if(R_SUCCEEDED(r901)){
                u32 in=arg;
                r904=tipcDispatchIn(gsvGetServiceSession(),904,in,
                    .out_handle_attrs={SfOutHandleAttr_HipcMove},
                    .out_handles=&h);
            }
            if(R_SUCCEEDED(r904)&&h!=INVALID_HANDLE){
                TipcService creator{}, dec{};
                tipcCreate(&creator,h);
                Handle dh=INVALID_HANDLE;
                Result ropen=tipcDispatch(&creator,1,
                    .out_handle_attrs={SfOutHandleAttr_HipcMove},
                    .out_handles=&dh);
                if(R_SUCCEEDED(ropen)&&dh!=INVALID_HANDLE){
                    tipcCreate(&dec,dh);
                    constexpr u64 wsize=320ull*1024*1024;
                    void *work=std::aligned_alloc(0x1000,wsize);
                    if(work){
                        armDCacheFlush(work,wsize);
                        TransferMemory tmem{};
                        Result rt=tmemCreateFromMemory(&tmem,work,wsize,Perm_None);
                        if(R_SUCCEEDED(rt)){
                            struct { u64 work_size; u32 codec,input_format,output_format,output_mode; } in={
                                wsize,2,3,(u32)ViddecOutputFormat_Nv12,1
                            };
                            r201=tipcDispatchIn(&dec,201,in,
                                .in_num_handles=1,
                                .in_handles={tmem.handle});
                            tmemCloseHandle(&tmem);
                        }else r201=rt;
                        if(R_SUCCEEDED(r201))tipcDispatchWithoutResult(&dec,115);
                        if(R_FAILED(r201))std::free(work);
                    }else r201=MAKERESULT(Module_Libnx,LibnxError_OutOfMemory);
                    tipcClose(&dec);
                }else r201=ropen;
                tipcClose(&creator);
            }else{
                if(R_SUCCEEDED(r904))r904=MAKERESULT(Module_Libnx,LibnxError_BadInput);
                r201=r904;
            }
            if(R_SUCCEEDED(r901))gsvReleaseVideoDecoderAccess();
            r.detail+="gsv904["+std::to_string(arg)+"]="+std::to_string(r904)+
                      ",h265="+std::to_string(r201)+"; ";
        }
        if(R_SUCCEEDED(gsvCheckVideoDecoderAccess())){
            {
                TipcService creator{};
                Result r906=gsvOpenVideoDecoderCreator(true,VIDDEC_LIBRARY_VERSION,&creator);
                Result h=MAKERESULT(Module_Libnx,LibnxError_BadInput);
                if(R_SUCCEEDED(r906)){h=probeCreatorCodec2(&creator);tipcClose(&creator);}
                r.detail+="gsv906unlimited="+std::to_string(r906)+",h265="+std::to_string(h)+"; ";
            }
            for(u8 flag=0;flag<=1;++flag){
                u8 in=flag;Handle h=INVALID_HANDLE;
                Result r905=tipcDispatchIn(gsvGetServiceSession(),905,in,
                    .out_handle_attrs={SfOutHandleAttr_HipcMove},
                    .out_handles=&h);
                Result h265=MAKERESULT(Module_Libnx,LibnxError_BadInput);
                if(R_SUCCEEDED(r905)&&h!=INVALID_HANDLE){
                    TipcService creator{};tipcCreate(&creator,h);
                    h265=probeCreatorCodec2(&creator);tipcClose(&creator);
                }
                r.detail+="gsv905["+std::to_string((int)flag)+"]="+std::to_string(r905)+
                          ",h265="+std::to_string(h265)+"; ";
            }
            {
                Handle h=INVALID_HANDLE;
                Result r902=tipcDispatch(gsvGetServiceSession(),902,
                    .out_handle_attrs={SfOutHandleAttr_HipcMove},
                    .out_handles=&h);
                Result h265=MAKERESULT(Module_Libnx,LibnxError_BadInput);
                if(R_SUCCEEDED(r902)&&h!=INVALID_HANDLE){
                    TipcService creator{};tipcCreate(&creator,h);
                    h265=probeCreatorCodec2(&creator);tipcClose(&creator);
                }
                r.detail+="gsv902="+std::to_string(r902)+",h265="+std::to_string(h265)+"; ";
            }
            gsvReleaseVideoDecoderAccess();
        }
        if(R_SUCCEEDED(viddecInitialize())){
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
        gsvExit();
    }
#endif
    return r;
}

} // namespace plz::console::switch2probe
