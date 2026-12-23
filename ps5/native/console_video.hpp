// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cstdint>
#include <cstring>
#include <vector>
extern "C" {
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
}

namespace plz {
class ConsoleVideo {
    AVCodecContext *ctx=nullptr;
    AVPacket *packet=nullptr;
    AVFrame *decoded=nullptr,*latest=nullptr;
    SwsContext *scale=nullptr;
    bool open(){
        auto codec=avcodec_find_decoder(AV_CODEC_ID_H264);
        if(!codec || !(ctx=avcodec_alloc_context3(codec)))return false;
        ctx->thread_count=3;
        ctx->thread_type=FF_THREAD_SLICE;
        ctx->flags|=AV_CODEC_FLAG_LOW_DELAY;
        ctx->max_pixels=1920*1088;
        packet=av_packet_alloc();decoded=av_frame_alloc();latest=av_frame_alloc();
        return packet && decoded && latest && avcodec_open2(ctx,codec,nullptr)>=0;
    }
public:
    ConsoleVideo()=default;
    ConsoleVideo(const ConsoleVideo&)=delete;
    ConsoleVideo& operator=(const ConsoleVideo&)=delete;
    ~ConsoleVideo(){close();}
    void close(){
        av_frame_free(&latest);av_frame_free(&decoded);av_packet_free(&packet);
        avcodec_free_context(&ctx);sws_freeContext(scale);scale=nullptr;
    }
    // A batch carries one to six consecutive, little-endian length-prefixed
    // Annex B access units. Decode every reference and convert only the newest
    // picture. On error the owning session closes before sending another ACK.
    bool receive(const char *raw,size_t size,uint64_t count,std::vector<uint32_t>& pixels,int& w,int& h){
        if(!raw || count<1 || count>6 || size>(8u<<20)+4)return false;
        if(!ctx && !open()){close();return false;}
        av_frame_unref(latest);
        for(uint64_t i=0;i<count;i++){
            if(size<4)return false;
            uint32_t n;std::memcpy(&n,raw,4);raw+=4;size-=4;
            if(n<4 || n>size || (std::memcmp(raw,"\0\0\1",3) && std::memcmp(raw,"\0\0\0\1",4)))return false;
            if(av_new_packet(packet,int(n))<0)return false;
            std::memcpy(packet->data,raw,n);raw+=n;size-=n;
            int rc=avcodec_send_packet(ctx,packet);av_packet_unref(packet);
            if(rc<0)return false;
            while((rc=avcodec_receive_frame(ctx,decoded))==0){
                if(decoded->width<1 || decoded->height<1 || decoded->width>1920 || decoded->height>1088 ||
                   decoded->decode_error_flags || (decoded->flags&AV_FRAME_FLAG_CORRUPT))return false;
                av_frame_unref(latest);av_frame_move_ref(latest,decoded);
            }
            if(rc!=AVERROR(EAGAIN))return false;
        }
        if(size || !latest->data[0])return false;
        w=latest->width;h=latest->height;
        scale=sws_getCachedContext(scale,w,h,AVPixelFormat(latest->format),w,h,AV_PIX_FMT_RGBA,
                                   SWS_FAST_BILINEAR,nullptr,nullptr,nullptr);
        if(!scale)return false;
        pixels.resize(size_t(w)*h+16);
        uint8_t *planes[]={reinterpret_cast<uint8_t*>(pixels.data()),nullptr,nullptr,nullptr};
        int strides[]={w*4,0,0,0};
        if(sws_scale(scale,latest->data,latest->linesize,0,h,planes,strides)!=h)return false;
        pixels.resize(size_t(w)*h);return true;
    }
};
}
