// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// Use the same service request as switch2_probe. The SDK's high-level
// constructor has no work-size entry for HEVC. A service refusal is final.
#define PLZ_HEVC_SLOT ((ViddecCodec)2)
#define PLZ_HEVC_WORK (320ull << 20)
#define PLZ_HEVC_REPLAY (16u << 20)
#define PLZ_HEVC_TRIAL_PACKETS 24
#define PLZ_HEVC_HISTORY 256

typedef struct {
    AVPacket *packets[PLZ_HEVC_HISTORY];
    unsigned count, bytes, since_output;
    int64_t last_output_ns;
    uint64_t reserved;
    double fps;
    bool pending, replay_needed;
    bool fallback_access, fallback_creator_open, owns_gsv;
    TipcService fallback_creator;
} PlzHevcTrial;

static void plzHevcClear(PlzHevcTrial *t)
{
    while (t->count) av_packet_free(&t->packets[--t->count]);
    t->bytes = t->since_output = 0;
    t->pending = true;
    t->replay_needed = false;
}

// The decoder returns pictures in presentation order. Check the retained
// access units before a later picture can advance the replay cutoff or
// discard the preceding GOP. Packet order and nominal FPS are unreliable
// for B pictures and variable frame rates.
static bool plzHevcMissedPicture(const PlzHevcTrial *t, int64_t pts_ns, int64_t skip_until_ns,
                                 AVRational time_base)
{
    if (!t->pending && pts_ns <= t->last_output_ns) return true;
    bool matched = false;
    for (unsigned i = 0; i < t->count; ++i) {
        const AVPacket *p = t->packets[i];
        if (p->flags & AV_PKT_FLAG_DISCARD) continue;
        // Match the timestamp actually passed to videoDecoderSubmit.
        // DTS can identify an output but cannot predict presentation order.
        int64_t ts = p->pts != AV_NOPTS_VALUE ? p->pts : p->dts != AV_NOPTS_VALUE ? p->dts : 0;
        int64_t expected = av_rescale_q(ts, time_base, (AVRational){1, 1000000000});
        if (expected == pts_ns) matched = true;
        if (p->pts != AV_NOPTS_VALUE && expected >= skip_until_ns && expected < pts_ns &&
            (t->pending || expected > t->last_output_ns)) return true;
    }
    return !matched;
}

// Keep the previous keyframe until the next one reaches the presentation
// queue. Earlier B pictures can still be in flight when its packet arrives.
static void plzHevcCopied(PlzHevcTrial *t, int64_t pts_ns, AVRational time_base)
{
    t->last_output_ns = pts_ns;
    t->pending = false;
    t->since_output = 0;
    for (unsigned i = t->count; i > 1; --i) {
        AVPacket *key = t->packets[i-1];
        if (!(key->flags & AV_PKT_FLAG_KEY) || key->pts == AV_NOPTS_VALUE ||
            av_rescale_q(key->pts, time_base, (AVRational){1, 1000000000}) > pts_ns) continue;
        for (unsigned j = 0; j < i-1; ++j) {
            t->bytes -= t->packets[j]->size;
            av_packet_free(&t->packets[j]);
        }
        t->count -= i-1;
        memmove(t->packets, t->packets+i-1, t->count * sizeof(*t->packets));
        break;
    }
}

static bool plzHevcHold(PlzHevcTrial *t, const AVPacket *p)
{
    if (t->since_output >= PLZ_HEVC_TRIAL_PACKETS || t->count == PLZ_HEVC_HISTORY ||
        p->size <= 0 ||
        (unsigned)p->size > PLZ_HEVC_REPLAY - t->bytes) return false;
    AVPacket *copy = av_packet_clone(p);
    if (!copy) return false;
    t->packets[t->count++] = copy;
    t->bytes += p->size;
    ++t->since_output;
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
    if (t->fallback_creator_open) {
        tipcClose(&t->fallback_creator);
        t->fallback_creator_open = false;
    }
    if (t->fallback_access) {
        gsvReleaseVideoDecoderAccess();
        t->fallback_access = false;
    }
    if (t->owns_gsv) {
        gsvExit();
        t->owns_gsv = false;
    }
    if (t->reserved) plz_video_release(t->reserved);
    t->reserved = 0;
    t->pending = false;
}

// Open a decoder session through an already-created creator and initialize it.
// On failure the session is closed so the caller can try the next creator.
static Result plzHevcTryCreator(VideoDecoder *d, TipcService *creator,
                                const ViddecDecoderConfig *request,
                                const void *extra, size_t extra_size)
{
    (void)creator;
    (void)extra;
    (void)extra_size;
    Handle dh = INVALID_HANDLE;
    Result rc = tipcDispatch(creator, 1,
        .out_handle_attrs = { SfOutHandleAttr_HipcMove },
        .out_handles = &dh);
    if (R_FAILED(rc) || dh == INVALID_HANDLE)
        return R_FAILED(rc) ? rc : MAKERESULT(Module_Libnx, LibnxError_BadInput);
    tipcCreate(&d->decoder.s, dh);
    d->decoder_open = true;
    rc = viddecDecoderInitialize(&d->decoder, request, d->work, d->work_size, extra, extra_size);
    if (R_SUCCEEDED(rc)) return 0;
    viddecDecoderClose(&d->decoder);
    d->decoder_open = false;
    memset(&d->decoder, 0, sizeof(d->decoder));
    return rc;
}

// Alternate GSV creator routes for a codec the normal creator refuses:
// - 904 InitializeVideoDecoderContextForSystem with candidate u32 inputs;
// - 906 OpenVideoDecoderCreator with resolution_unlimited=true;
// - 905 InitializeVideoDecoderContext2 with u8 0 and 1;
// - 902 InitializeVideoDecoderContext (no input).
// Every returned creator uses the ordinary decoder session commands.
static Result plzHevcTryAlternateCreators(VideoDecoder *d, const ViddecDecoderConfig *request,
                                          const void *extra, size_t extra_size,
                                          PlzHevcTrial *trial)
{
    Result rc = gsvCheckVideoDecoderAccess();
    if (R_FAILED(rc)) return rc;
    trial->fallback_access = true;
    Result last = MAKERESULT(Module_Libnx, LibnxError_NotInitialized);

    u64 program_id = 0;
    svcGetInfo(&program_id, InfoType_ProgramId, CUR_PROCESS_HANDLE, 0);
    const u32 args[] = {0, 1, 2, 3, 4, 0xFFFFFFFFu, (u32)program_id,
                        (u32)appletGetAppletResourceUserId()};
    for (size_t ai = 0; ai < sizeof(args) / sizeof(args[0]); ++ai) {
        u32 in = args[ai];
        (void)in;
        Handle h = INVALID_HANDLE;
        Result r = tipcDispatchIn(gsvGetServiceSession(), 904, in,
            .out_handle_attrs = { SfOutHandleAttr_HipcMove },
            .out_handles = &h);
        if (R_SUCCEEDED(r) && h != INVALID_HANDLE) {
            TipcService creator;
            tipcCreate(&creator, h);
            r = plzHevcTryCreator(d, &creator, request, extra, extra_size);
            if (R_SUCCEEDED(r)) {
                trial->fallback_creator = creator;
                trial->fallback_creator_open = true;
                return 0;
            }
            tipcClose(&creator);
        }
        last = R_SUCCEEDED(r) ? MAKERESULT(Module_Libnx, LibnxError_BadInput) : r;
    }

    {
        TipcService creator;
        Result r = gsvOpenVideoDecoderCreator(true, VIDDEC_LIBRARY_VERSION, &creator);
        if (R_SUCCEEDED(r)) {
            r = plzHevcTryCreator(d, &creator, request, extra, extra_size);
            if (R_SUCCEEDED(r)) {
                trial->fallback_creator = creator;
                trial->fallback_creator_open = true;
                return 0;
            }
            tipcClose(&creator);
        }
        last = R_SUCCEEDED(r) ? MAKERESULT(Module_Libnx, LibnxError_BadInput) : r;
    }

    for (u8 flag = 0; flag <= 1; ++flag) {
        u8 in = flag;
        (void)in;
        Handle h = INVALID_HANDLE;
        Result r = tipcDispatchIn(gsvGetServiceSession(), 905, in,
            .out_handle_attrs = { SfOutHandleAttr_HipcMove },
            .out_handles = &h);
        if (R_SUCCEEDED(r) && h != INVALID_HANDLE) {
            TipcService creator;
            tipcCreate(&creator, h);
            r = plzHevcTryCreator(d, &creator, request, extra, extra_size);
            if (R_SUCCEEDED(r)) {
                trial->fallback_creator = creator;
                trial->fallback_creator_open = true;
                return 0;
            }
            tipcClose(&creator);
        }
        last = R_SUCCEEDED(r) ? MAKERESULT(Module_Libnx, LibnxError_BadInput) : r;
    }

    {
        Handle h = INVALID_HANDLE;
        Result r = tipcDispatch(gsvGetServiceSession(), 902,
            .out_handle_attrs = { SfOutHandleAttr_HipcMove },
            .out_handles = &h);
        if (R_SUCCEEDED(r) && h != INVALID_HANDLE) {
            TipcService creator;
            tipcCreate(&creator, h);
            r = plzHevcTryCreator(d, &creator, request, extra, extra_size);
            if (R_SUCCEEDED(r)) {
                trial->fallback_creator = creator;
                trial->fallback_creator_open = true;
                return 0;
            }
            tipcClose(&creator);
        }
        last = R_SUCCEEDED(r) ? MAKERESULT(Module_Libnx, LibnxError_BadInput) : r;
    }

    gsvReleaseVideoDecoderAccess();
    trial->fallback_access = false;
    return last;
}

// Try the public creator path first. If codec slot 2 is refused, close that
// creator and retry through the GSV ForSystem creator (command 904). Every
// decoder operation after the creator handle is the ordinary viddec session.
static Result plzHevcStartDecoder(VideoDecoder *d, const ViddecDecoderConfig *request,
                                  const void *extra, size_t extra_size, PlzHevcTrial *trial)
{
    (void)extra;
    (void)extra_size;
    Result rc = viddecInitialize();
    if (R_SUCCEEDED(rc)) {
        d->viddec_initialized = true;
        rc = viddecOpenDecoder(&d->decoder);
        if (R_SUCCEEDED(rc)) d->decoder_open = true;
    }
    if (R_SUCCEEDED(rc))
        rc = viddecDecoderInitialize(&d->decoder, request, d->work, d->work_size, extra, extra_size);
    if (R_SUCCEEDED(rc)) return 0;

    if (d->decoder_open) {
        viddecDecoderClose(&d->decoder);
        d->decoder_open = false;
    }
    if (d->viddec_initialized) {
        viddecExit();
        d->viddec_initialized = false;
    }
    memset(&d->decoder, 0, sizeof(d->decoder));

    // Keep the GSV root open until plzHevcRelease(), after the alternate
    // creator and decoder have both closed; videoDecoderClose() would
    // otherwise drop the root first because d->viddec_initialized is false.
    trial->owns_gsv = true;
    d->gsv_initialized = false;
    return plzHevcTryAlternateCreators(d, request, extra, extra_size, trial);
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
    rc = plzHevcStartDecoder(d, &request, extra, cfg->codec_config_size, trial);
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
