// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Same little-endian access-unit batches as server/cmd/steam-player/console_video.go.
// The player must decode all intermediate reference pictures before acknowledging a batch.
#include <libavcodec/avcodec.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#define PLZ_BATCH_MAX ((8u<<20)+4)
typedef struct {
    AVCodecContext *codec;
    AVPacket *packet;
    AVFrame *current,*latest;
} PlzAVC;
static void plz_avc_close(PlzAVC *s) {
    avcodec_free_context(&s->codec);av_packet_free(&s->packet);
    av_frame_free(&s->current);av_frame_free(&s->latest);
}
static int plz_avc_decode(PlzAVC *s,const uint8_t *p,size_t left,uint64_t count) {
    if(!p||!count||count>6||left>PLZ_BATCH_MAX)return 0;
    if(!s->codec) {
        const AVCodec *codec=avcodec_find_decoder(AV_CODEC_ID_H264);
        if(!codec||!(s->codec=avcodec_alloc_context3(codec)))return 0;
        s->codec->thread_count=3;s->codec->thread_type=FF_THREAD_SLICE;
        s->codec->flags|=AV_CODEC_FLAG_LOW_DELAY;s->codec->max_pixels=4096*2160;
        s->packet=av_packet_alloc();s->current=av_frame_alloc();s->latest=av_frame_alloc();
        if(!s->packet||!s->current||!s->latest||avcodec_open2(s->codec,codec,NULL)<0) {
            plz_avc_close(s);return 0;
        }
    }
    av_frame_unref(s->latest);
    for(uint64_t i=0;i<count;i++) {
        if(left<8)return 0;
        uint32_t len=p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24);
        p+=4;left-=4;
        if(len<4||len>left||(memcmp(p,"\0\0\1",3)&&memcmp(p,"\0\0\0\1",4)))return 0;
        if(av_new_packet(s->packet,(int)len)<0)return 0;
        memcpy(s->packet->data,p,len);p+=len;left-=len;
        int rc=avcodec_send_packet(s->codec,s->packet);av_packet_unref(s->packet);
        if(rc<0)return 0;
        while((rc=avcodec_receive_frame(s->codec,s->current))==0) {
            AVFrame *f=s->current;
            if(f->width<2||f->width>4096||f->height<2||f->height>2160||((f->width|f->height)&1)||
               (f->format!=AV_PIX_FMT_YUV420P&&f->format!=AV_PIX_FMT_YUVJ420P)||
               f->decode_error_flags||(f->flags&AV_FRAME_FLAG_CORRUPT)||
               f->color_trc==AVCOL_TRC_SMPTE2084||f->color_trc==AVCOL_TRC_ARIB_STD_B67)return 0;
            av_frame_unref(s->latest);av_frame_move_ref(s->latest,f);
        }
        if(rc!=AVERROR(EAGAIN))return 0;
    }
    return !left && s->latest->data[0]!=NULL;
}
static uint8_t plz_rgb8(int x){return (uint8_t)(x<0?0:x>65280?255:(x+128)>>8);}
// BGRA for WriteableBitmap and RGBA for the Switch 2 GPU. No resizing.
static void plz_game_pixels(const AVFrame *f,uint8_t *out,int bgr) {
    int full=f->color_range==AVCOL_RANGE_JPEG || f->format==AV_PIX_FMT_YUVJ420P;
    int sd=f->colorspace==AVCOL_SPC_BT470BG||f->colorspace==AVCOL_SPC_SMPTE170M;
    for(int y=0;y<f->height;++y) {
        const uint8_t *row=f->data[0]+(ptrdiff_t)y*f->linesize[0];
        const uint8_t *u=f->data[1]+(ptrdiff_t)(y/2)*f->linesize[1];
        const uint8_t *v=f->data[2]+(ptrdiff_t)(y/2)*f->linesize[2];
        for(int x=0;x<f->width;x+=2) {
            int cb=u[x/2]-128,cr=v[x/2]-128;
            int red=cr*(full?(sd?359:403):(sd?409:459));
            int green=-cb*(full?(sd?88:48):(sd?100:55))-cr*(full?(sd?183:120):(sd?208:136));
            int blue=cb*(full?(sd?454:475):(sd?516:541));
            for(int i=0;i<2;i++,out+=4) {
                int luma=full?row[x+i]*256:(row[x+i]-16)*298;
                out[bgr?2:0]=plz_rgb8(luma+red);out[1]=plz_rgb8(luma+green);
                out[bgr?0:2]=plz_rgb8(luma+blue);out[3]=255;
            }
        }
    }
}
