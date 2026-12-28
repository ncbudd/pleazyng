// SPDX-License-Identifier: GPL-3.0-or-later
#include <jni.h>
#include <memory>
#include <new>
#include "../../../../../native/video/hdr10plus.h"
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/mem.h>
}

namespace {
struct Analyzer {
    AVCodecContext* ctx = nullptr;
    AVPacket* packet = av_packet_alloc();
    AVFrame* frame = av_frame_alloc();
    ~Analyzer() { av_frame_free(&frame); av_packet_free(&packet); avcodec_free_context(&ctx); }
    bool init(JNIEnv* env,jbyteArray csd) {
        const AVCodec* hevc=avcodec_find_decoder_by_name("hevc");
        if (!packet || !frame || !hevc || !(ctx=avcodec_alloc_context3(hevc))) return false;
        const int n=env->GetArrayLength(csd);
        if (n<1 || n>1024*1024) return false;
        ctx->extradata=static_cast<uint8_t*>(av_mallocz(n+AV_INPUT_BUFFER_PADDING_SIZE));
        if (!ctx->extradata) return false;
        env->GetByteArrayRegion(csd,0,n,reinterpret_cast<jbyte*>(ctx->extradata));
        if (env->ExceptionCheck()) return false;
        ctx->extradata_size=n;
        ctx->thread_count=3;
        // Single-slice HEVC cannot reliably keep a slice pool busy. Overlap
        // decode with measurement. The serial follows the picture through
        // frame threading and the extractor drains delayed frames at EOF.
        ctx->thread_type=FF_THREAD_FRAME;
        // Limit the side decoder before allocating reference frames.
        ctx->max_pixels=4096*2304;
        return avcodec_open2(ctx,hevc,nullptr)>=0;
    }
};
}

#define JNI_METHOD(name) Java_com_edde746_plezy_exoplayer_Hdr10PlusAnalyzer_##name
extern "C" JNIEXPORT jlong JNICALL JNI_METHOD(create)(JNIEnv* env,jobject,jbyteArray init) {
    auto state=std::unique_ptr<Analyzer>(new(std::nothrow) Analyzer());
    if (!state || !init || !state->init(env,init)) return 0;
    return reinterpret_cast<jlong>(state.release());
}
extern "C" JNIEXPORT void JNICALL JNI_METHOD(destroy)(JNIEnv*,jobject,jlong ptr) {
    delete reinterpret_cast<Analyzer*>(ptr);
}
extern "C" JNIEXPORT jboolean JNICALL JNI_METHOD(send)(JNIEnv* env,jobject,jlong ptr,jbyteArray data,jlong serial) {
    auto s=reinterpret_cast<Analyzer*>(ptr);
    if (!s) return false;
    if (!data) return avcodec_send_packet(s->ctx,nullptr)>=0;
    int n=env->GetArrayLength(data);
    if (n<=0 || n>16*1024*1024) return false;
    av_packet_unref(s->packet);
    if (av_new_packet(s->packet,n)<0) return false;
    env->GetByteArrayRegion(data,0,n,reinterpret_cast<jbyte*>(s->packet->data));
    if (env->ExceptionCheck()) return false;
    s->packet->pts=serial;
    return avcodec_send_packet(s->ctx,s->packet)>=0;
}
extern "C" JNIEXPORT jbyteArray JNICALL JNI_METHOD(receive)(JNIEnv* env,jobject,jlong ptr) {
    auto s=reinterpret_cast<Analyzer*>(ptr);
    if (!s) return nullptr;
    auto f=s->frame;
    int rc=avcodec_receive_frame(s->ctx,f);
    if (rc==AVERROR(EAGAIN) || rc==AVERROR_EOF) return env->NewByteArray(0);
    if (rc<0) return nullptr;
    // Any authored dynamic data wins. An unsupported picture stops analysis
    // for the whole format, leaving the original access units untouched.
    if (f->pts<0 || f->decode_error_flags || (f->flags & AV_FRAME_FLAG_CORRUPT) ||
        f->format!=AV_PIX_FMT_YUV420P10LE || f->color_trc!=AVCOL_TRC_SMPTE2084 ||
        f->color_primaries!=AVCOL_PRI_BT2020 || f->colorspace!=AVCOL_SPC_BT2020_NCL ||
        f->color_range==AVCOL_RANGE_JPEG || av_frame_get_side_data(f,AV_FRAME_DATA_DYNAMIC_HDR_PLUS)) return nullptr;
    pleazyng::hdr::Statistics stats{};
    if (!pleazyng::hdr::measure(f->data,f->linesize,f->width,f->height,stats)) return nullptr;
    try {
        auto nal=pleazyng::hdr::prefixSei(stats);
        jbyte serial[8];
        for (int i=0;i<8;++i) serial[i]=jbyte(uint64_t(f->pts)>>(56-i*8));
        av_frame_unref(f);
        auto result=env->NewByteArray(jsize(8+nal.size()));
        if (result) {
            env->SetByteArrayRegion(result,0,8,serial);
            env->SetByteArrayRegion(result,8,jsize(nal.size()),reinterpret_cast<const jbyte*>(nal.data()));
        }
        return result;
    } catch (...) { return nullptr; }
}
