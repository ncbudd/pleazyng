// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// Use the same service request as switch2_probe. The SDK's high-level
// constructor has no work-size entry for HEVC. A service refusal is final.
#define PLZ_HEVC_SLOT ((ViddecCodec)2)
#define PLZ_HEVC_WORK (320ull << 20)
#define PLZ_HEVC_REPLAY (16u << 20)
#define PLZ_HEVC_TRIAL_PACKETS 24

typedef struct {
    AVPacket *packets[PLZ_HEVC_TRIAL_PACKETS];
    unsigned count, bytes;
    uint64_t reserved;
    double fps;
    bool pending;
} PlzHevcTrial;

static void plzHevcClear(PlzHevcTrial *t)
{
    while (t->count) av_packet_free(&t->packets[--t->count]);
    t->bytes = 0;
}

static bool plzHevcHold(PlzHevcTrial *t, const AVPacket *p)
{
    if (t->count == PLZ_HEVC_TRIAL_PACKETS || p->size <= 0 ||
        (unsigned)p->size > PLZ_HEVC_REPLAY - t->bytes) return false;
    AVPacket *copy = av_packet_clone(p);
    if (!copy) return false;
    t->packets[t->count++] = copy;
    t->bytes += p->size;
    return true;
}

static bool plzHevcEligible(const AVCodecParameters *par, double fps, int dv)
{
    // The service outputs NV12. Preserve wide samples, layered streams and
    // unknown pixel formats in the software pipeline.
    return par->codec_id == AV_CODEC_ID_HEVC && !dv && par->format == AV_PIX_FMT_YUV420P &&
        par->profile == AV_PROFILE_HEVC_MAIN && par->width > 0 && par->height > 0 &&
        !((par->width | par->height) & 1) && par->width <= 3840 && par->height <= 2160 &&
        par->color_trc != AVCOL_TRC_SMPTE2084 && par->color_trc != AVCOL_TRC_ARIB_STD_B67 &&
        fps >= 1 && fps <= VIDEO_DECODER_MAX_FRAME_RATE &&
        (uint64_t)par->width * par->height * (unsigned)(fps + 0.5) <= VIDEO_DECODER_PIXEL_RATE;
}

static void plzHevcRelease(PlzHevcTrial *t)
{
    plzHevcClear(t);
    if (t->reserved) plz_video_release(t->reserved);
    t->reserved = 0;
    t->pending = false;
}

// Populate the SDK's public VideoDecoder owner so submit, synchronization,
// frame copies, flush and close use the normal SDK paths. In particular,
// videoDecoderClose waits for the service to return transfer memory.
static Result plzHevcOpen(VideoDecoder *d, const VideoDecoderConfig *cfg, PlzHevcTrial *trial)
{
    const Result invalid = MAKERESULT(Module_Libnx, LibnxError_BadInput);
    const Result oom = MAKERESULT(Module_Libnx, LibnxError_OutOfMemory);
    const unsigned char *extra = cfg->codec_config;
    if (!extra || cfg->codec_config_size < 5 || cfg->codec_config_size > (1u << 20) || extra[0] || extra[1] ||
        !(extra[2] == 1 || (!extra[2] && extra[3] == 1))) return invalid;

    *d = (VideoDecoder){0};
    Result rc = gsvInitialize();
    if (R_FAILED(rc)) return rc;
    d->gsv_initialized = true;
    if (R_FAILED(rc = nvInitialize())) goto failed;
    d->nv_initialized = true;
    if (R_FAILED(rc = gsvOpenSync(&d->sync))) goto failed;
    d->sync_open = true;
    if (R_FAILED(rc = viddecInitialize())) goto failed;
    d->viddec_initialized = true;
    if (R_FAILED(rc = viddecOpenDecoder(&d->decoder))) goto failed;
    d->decoder_open = true;
    d->tiling = ViddecTilingMode_PitchLinear;
    GsvDecodeImagePreference pref;
    if (R_FAILED(rc = viddecMakeImagePreference(&pref, cfg->width, cfg->height,
                                                ViddecOutputFormat_Nv12, d->tiling))) goto failed;
    u64 size = 0, alignment = 0;
    if (R_FAILED(rc = viddecGetImagePoolSize(&pref, 1, &size, &alignment))) goto failed;
    rc = invalid;
    if (!size || size > (64ull << 20) || !alignment || (alignment & (alignment - 1)) ||
        size % alignment) goto failed;
    const uint64_t reserve = PLZ_HEVC_WORK + PLZ_HEVC_REPLAY + size * VIDEO_DECODER_DEFAULT_IMAGES;
    rc = oom;
    if (!plz_video_reserve(reserve)) goto failed;
    trial->reserved = reserve;
    d->work_size = PLZ_HEVC_WORK;
    d->work = aligned_alloc(4096, d->work_size);
    if (!d->work) goto failed;
    armDCacheFlush(d->work, d->work_size);
    ViddecDecoderConfig request = {
        .codec = PLZ_HEVC_SLOT, .input_format = cfg->width >= 1920 || cfg->height >= 1080 ? 3 : 1,
        .output_format = ViddecOutputFormat_Nv12, .output_mode = 1, .width = cfg->width,
        .height = cfg->height, .frame_rate = cfg->frame_rate, .max_input_size = cfg->max_sample_size
    };
    rc = viddecDecoderInitialize(&d->decoder, &request, d->work, d->work_size, extra, cfg->codec_config_size);
    if (R_FAILED(rc)) goto failed;
    for (u32 i = 0; i < VIDEO_DECODER_DEFAULT_IMAGES; ++i) {
        VideoDecoderImage *image = &d->images[i];
        image->backing_size = size;
        image->backing = aligned_alloc(alignment, size);
        rc = oom;
        if (!image->backing) goto failed;
        memset(image->backing, 0, size);
        armDCacheFlush(image->backing, size);
        rc = viddecImagePoolCreate(&image->pool, &pref, 1, image->backing, size);
        if (R_FAILED(rc)) {
            free(image->backing);
            image->backing = NULL;
            goto failed;
        }
        ++d->image_count;
        u32 id = viddecImagePoolGetImageId(&image->pool, 0);
        if (R_FAILED(rc = gsvGetCpuImageDescriptor(id, &image->descriptor))) goto failed;
        rc = invalid;
        if (image->descriptor.type != GsvCpuImageType_Nv12PitchLinear &&
            image->descriptor.type != GsvCpuImageType_Nv12PitchLinearAlt) goto failed;
        if (R_FAILED(rc = viddecDecoderRegisterImage(&d->decoder, i, id))) goto failed;
    }
    if (R_FAILED(rc = viddecDecoderStart(&d->decoder))) goto failed;
    d->started = true;
    trial->pending = true;
    return 0;

failed:
    videoDecoderClose(d);
    plzHevcRelease(trial);
    return rc;
}
