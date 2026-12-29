// SPDX-License-Identifier: GPL-3.0-or-later
#include <jni.h>
#include <unistd.h>

#include <memory>
#include <new>

#include "../../../../../native/video/hdr10plus_parallel.h"
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/mem.h>
}

namespace {
struct Analyzer {
  pleazyng::hdr::PictureAnalyzer analyzer;
  AVCodecContext* ctx = nullptr;
  AVPacket* packet = av_packet_alloc();
  AVFrame* frame = av_frame_alloc();
  ~Analyzer() {
    av_frame_free(&frame);
    av_packet_free(&packet);
    avcodec_free_context(&ctx);
  }
  bool init(JNIEnv* env, jbyteArray csd) {
    const AVCodec* hevc = avcodec_find_decoder_by_name("hevc");
    if (!packet || !frame || !hevc || !(ctx = avcodec_alloc_context3(hevc))) return false;
    const int n = env->GetArrayLength(csd);
    if (n < 1 || n > 1024 * 1024) return false;
    ctx->extradata = static_cast<uint8_t*>(av_mallocz(n + AV_INPUT_BUFFER_PADDING_SIZE));
    if (!ctx->extradata) return false;
    env->GetByteArrayRegion(csd, 0, n, reinterpret_cast<jbyte*>(ctx->extradata));
    if (env->ExceptionCheck()) return false;
    ctx->extradata_size = n;
    // Reserve cores for measurement, presentation and audio. Two extra
    // UHD reference buffers alone cost ~48 MiB, so keep the smaller
    // pool on 32-bit and low-memory devices or if sizing is unavailable.
    const long pages = sysconf(_SC_PHYS_PAGES), pageSize = sysconf(_SC_PAGESIZE);
    const bool large =
        sizeof(void*) >= 8 && pages > 0 && pageSize > 0 && uint64_t(pages) * uint64_t(pageSize) >= (uint64_t(6) << 30);
    ctx->thread_count = large && std::thread::hardware_concurrency() >= 8 ? 5 : 3;
    // Single-slice HEVC cannot reliably keep a slice pool busy. Overlap
    // decode with measurement. The serial follows the picture through
    // frame threading and the extractor drains delayed frames at EOF.
    ctx->thread_type = FF_THREAD_FRAME;
    // Limit the side decoder before allocating reference frames.
    ctx->max_pixels = 4096 * 2304;
    return avcodec_open2(ctx, hevc, nullptr) >= 0;
  }
};
static jbyteArray response(JNIEnv* env, int64_t id, const pleazyng::hdr::Statistics& stats) {
  try {
    auto nal = pleazyng::hdr::prefixSei(stats);
    jbyte serial[8];
    for (int i = 0; i < 8; ++i) serial[i] = jbyte(uint64_t(id) >> (56 - i * 8));
    auto result = env->NewByteArray(jsize(8 + nal.size()));
    if (result) {
      env->SetByteArrayRegion(result, 0, 8, serial);
      env->SetByteArrayRegion(result, 8, jsize(nal.size()), reinterpret_cast<const jbyte*>(nal.data()));
    }
    return result;
  } catch (...) {
    return nullptr;
  }
}
}  // namespace

#define JNI_METHOD(name) Java_com_edde746_plezy_exoplayer_HdrAnalysisDecoder_##name
extern "C" JNIEXPORT jlong JNICALL JNI_METHOD(create)(JNIEnv* env, jobject, jbyteArray init) {
  auto state = std::unique_ptr<Analyzer>(new (std::nothrow) Analyzer());
  if (!state || (init && !state->init(env, init))) return 0;
  return reinterpret_cast<jlong>(state.release());
}
extern "C" JNIEXPORT void JNICALL JNI_METHOD(destroy)(JNIEnv*, jobject, jlong ptr) {
  delete reinterpret_cast<Analyzer*>(ptr);
}
extern "C" JNIEXPORT jboolean JNICALL JNI_METHOD(send)(JNIEnv* env, jobject, jlong ptr, jbyteArray data, jlong serial) {
  auto s = reinterpret_cast<Analyzer*>(ptr);
  if (!s) return false;
  if (!data) return avcodec_send_packet(s->ctx, nullptr) >= 0;
  int n = env->GetArrayLength(data);
  if (n <= 0 || n > 16 * 1024 * 1024) return false;
  av_packet_unref(s->packet);
  if (av_new_packet(s->packet, n) < 0) return false;
  env->GetByteArrayRegion(data, 0, n, reinterpret_cast<jbyte*>(s->packet->data));
  if (env->ExceptionCheck()) return false;
  s->packet->pts = serial;
  return avcodec_send_packet(s->ctx, s->packet) >= 0;
}
extern "C" JNIEXPORT jbyteArray JNICALL JNI_METHOD(receive)(JNIEnv* env, jobject, jlong ptr) {
  auto s = reinterpret_cast<Analyzer*>(ptr);
  if (!s) return nullptr;
  auto f = s->frame;
  int rc = avcodec_receive_frame(s->ctx, f);
  if (rc == AVERROR(EAGAIN) || rc == AVERROR_EOF) return env->NewByteArray(0);
  if (rc < 0) return nullptr;
  // Any authored dynamic data wins. An unsupported picture stops analysis
  // for the whole format, leaving the original access units untouched.
  if (f->pts < 0 || f->decode_error_flags || (f->flags & AV_FRAME_FLAG_CORRUPT) ||
      f->format != AV_PIX_FMT_YUV420P10LE || f->color_trc != AVCOL_TRC_SMPTE2084 ||
      f->color_primaries != AVCOL_PRI_BT2020 || f->colorspace != AVCOL_SPC_BT2020_NCL ||
      f->color_range == AVCOL_RANGE_JPEG || av_frame_get_side_data(f, AV_FRAME_DATA_DYNAMIC_HDR_PLUS))
    return nullptr;
  pleazyng::hdr::Statistics stats{};
  if (!s->analyzer.process(f->data, f->linesize, f->width, f->height, stats)) return nullptr;
  const auto id = f->pts;
  av_frame_unref(f);
  return response(env, id, stats);
}

// Only direct, bounded P010 planes from MediaCodec.getOutputImage. Keep
// ownership with the image and finish reading before the codec releases it.
extern "C" JNIEXPORT jbyteArray JNICALL JNI_METHOD(analyzeP010)(
    JNIEnv* env, jobject, jlong ptr, jlong id, jintArray size, jobjectArray buffers, jintArray strides) {
  if (!size || env->GetArrayLength(size) != 2) return nullptr;
  jint dimensions[2];
  env->GetIntArrayRegion(size, 0, 2, dimensions);
  if (env->ExceptionCheck()) return nullptr;
  const int w = dimensions[0], h = dimensions[1];
  if (id <= 0 || !buffers || !strides || w < 2 || h < 2 || w > 4096 || h > 2304 || ((w | h) & 1) ||
      env->GetArrayLength(buffers) != 3 || env->GetArrayLength(strides) != 3)
    return nullptr;
  jint pitch[3];
  env->GetIntArrayRegion(strides, 0, 3, pitch);
  if (env->ExceptionCheck()) return nullptr;
  const uint8_t* planes[3];
  for (int c = 0; c < 3; ++c) {
    jobject b = env->GetObjectArrayElement(buffers, c);
    if (!b || pitch[c] < 2 * w || pitch[c] > 65536 || (pitch[c] & 1)) return nullptr;
    int rows = c ? h / 2 : h;
    int bytes = c ? 2 * w - 2 : 2 * w;
    if (env->GetDirectBufferCapacity(b) < jlong(rows - 1) * pitch[c] + bytes) return nullptr;
    planes[c] = static_cast<const uint8_t*>(env->GetDirectBufferAddress(b));
    if (!planes[c]) return nullptr;
  }
  pleazyng::hdr::Statistics stats{};
  auto state = reinterpret_cast<Analyzer*>(ptr);
  bool ok = state ? state->analyzer.process<true>(planes, pitch, w, h, stats)
                  : pleazyng::hdr::measure<true>(planes, pitch, w, h, stats);
  if (!ok) return nullptr;
  return response(env, id, stats);
}
