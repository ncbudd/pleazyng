// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside embedded. FFmpeg owns the D3D11VA device and its surface pool.
// The compositor consumes planar ten-bit codes. Preserve the decoded frame's
// timestamp, RPU and chroma location when unpacking a transferred P010 surface.
struct Hardware {
    AVFrame *surface=av_frame_alloc();
    AVFrame *planar=av_frame_alloc();
    ~Hardware(){av_frame_free(&surface);av_frame_free(&planar);}
    static bool supported(const AVCodec *decoder) {
        if(!decoder || (decoder->id!=AV_CODEC_ID_HEVC && decoder->id!=AV_CODEC_ID_H264 && decoder->id!=AV_CODEC_ID_VP9))return false;
        for(int i=0;;i++) {
            auto cfg=avcodec_get_hw_config(decoder,i);
            if(!cfg)return false;
            if(cfg->device_type==AV_HWDEVICE_TYPE_D3D11VA && cfg->pix_fmt==AV_PIX_FMT_D3D11 &&
               (cfg->methods&AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX))return true;
        }
    }
    static AVPixelFormat choose(AVCodecContext*,const AVPixelFormat *list) {
        AVPixelFormat fallback=AV_PIX_FMT_NONE;
        for(;*list!=AV_PIX_FMT_NONE;list++) {
            if(*list==AV_PIX_FMT_D3D11)return *list;
            if(*list==AV_PIX_FMT_YUV420P10LE||*list==AV_PIX_FMT_YUV420P)fallback=*list;
        }
        return fallback;
    }
    static bool setup(AVCodecContext *context,const AVCodec *decoder) {
        if(!supported(decoder))return false;
        AVBufferRef *device=nullptr;
        if(av_hwdevice_ctx_create(&device,AV_HWDEVICE_TYPE_D3D11VA,nullptr,nullptr,0)<0)return false;
        context->hw_device_ctx=device;
        context->get_format=choose;
        // Frame threads would reserve a second large batch of decode surfaces.
        context->thread_count=1;
        return true;
    }
    static void unpack(AVFrame *src,AVFrame *dst) {
        const int w=src->width,h=src->height;
        require(src->format==AV_PIX_FMT_P010LE && w>=2 && h>=2 && !((w|h)&1) &&
                w<=3840 && h<=2160 && src->data[0] && src->data[1] &&
                src->linesize[0]>=2*w && src->linesize[1]>=2*w &&
                dst->format==AV_PIX_FMT_YUV420P10LE && dst->width==w && dst->height==h);
        for(int y=0;y<h;y++) {
            auto row=plz_row(src,0,y),out=plz_row(dst,0,y);
            int x=0;
            for(;x+8<=w;x+=8)
                _mm_storeu_si128((__m128i*)(out+x),_mm_srli_epi16(_mm_loadu_si128((const __m128i*)(row+x)),6));
            for(;x<w;x++)out[x]=row[x]>>6;
        }
        for(int y=0;y<h/2;y++) {
            auto row=plz_row(src,1,y),u=plz_row(dst,1,y),v=plz_row(dst,2,y);
            int x=0;
            for(;x+8<=w/2;x+=8) {
                auto lo=_mm_loadu_si128((const __m128i*)(row+2*x));
                auto hi=_mm_loadu_si128((const __m128i*)(row+2*x+8));
                auto mask=_mm_set1_epi32(1023);
                _mm_storeu_si128((__m128i*)(u+x),_mm_packs_epi32(
                    _mm_and_si128(_mm_srli_epi32(lo,6),mask),_mm_and_si128(_mm_srli_epi32(hi,6),mask)));
                _mm_storeu_si128((__m128i*)(v+x),_mm_packs_epi32(_mm_srli_epi32(lo,22),_mm_srli_epi32(hi,22)));
            }
            for(;x<w/2;x++){u[x]=row[2*x]>>6;v[x]=row[2*x+1]>>6;}
        }
    }
    static void copyNV12(const AVFrame *src,uint8_t *out) {
        int w=src->width,h=src->height;
        require(src->format==AV_PIX_FMT_NV12 && w>=2 && h>=2 && !((w|h)&1) &&
                w<=3840 && h<=2160 && src->data[0] && src->data[1] &&
                src->linesize[0]>=w && src->linesize[1]>=w);
        for(int p=0;p<2;p++)for(int y=0;y<(h>>p);y++) {
            memcpy(out,src->data[p]+ptrdiff_t(y)*src->linesize[p],w);out+=w;
        }
    }
    AVFrame *download(AVFrame *frame,bool motion=false) {
        require(surface&&planar&&frame->format==AV_PIX_FMT_D3D11);
        av_frame_unref(surface);
        surface->format=motion?AV_PIX_FMT_NV12:AV_PIX_FMT_P010LE;
        require(av_hwframe_transfer_data(surface,frame,0)>=0 &&
                surface->width==frame->width && surface->height==frame->height);
        if(motion)return surface;
        av_frame_unref(planar);
        planar->width=frame->width;planar->height=frame->height;
        planar->format=AV_PIX_FMT_YUV420P10LE;
        require(av_frame_get_buffer(planar,32)>=0&&av_frame_copy_props(planar,frame)>=0);
        unpack(surface,planar);
        av_frame_unref(surface);
        return planar;
    }
};
