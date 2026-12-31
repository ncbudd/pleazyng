# SPDX-License-Identifier: GPL-3.0-or-later
"""Apply the HEVC service path after the player and HDR overlays."""
from pathlib import Path
from shutil import copy


def prepare_hevc(src, edit):
    copy(Path(__file__).with_name("hevc_service.h"), src)
    edit("../ffmpeg/Dockerfile", "--enable-bsf=h264_mp4toannexb,",
         "--enable-bsf=h264_mp4toannexb,hevc_mp4toannexb,")
    edit("video.c", '#include "swframe.h"', '#include "swframe.h"\n#include "hevc_service.h"')
    edit("video.c", "    bool decoder_open;", """    bool decoder_open;
    PlzHevcTrial hevc;
    char retry_description[96];
    bool retried_hevc;""")
    edit("video.c", '    case AV_CODEC_ID_H264: codec = ViddecCodec_H264;',
         '''    case AV_CODEC_ID_HEVC: codec = PLZ_HEVC_SLOT; filter = "hevc_mp4toannexb"; break;
    case AV_CODEC_ID_H264: codec = ViddecCodec_H264;''')
    for member in ("codec_config", "codec_config_size"):
        edit("video.c", f".{member} = v->bsf && codec == ViddecCodec_H264 ?",
             f".{member} = v->bsf && (codec == ViddecCodec_H264 || codec == PLZ_HEVC_SLOT) ?")
    edit("video.c", "    Result rc = videoDecoderCreate(&v->decoder, &config);", """    Result rc = codec == PLZ_HEVC_SLOT
        ? plzHevcOpen(&v->decoder, &config, &v->hevc)
        : videoDecoderCreate(&v->decoder, &config);""")
    edit("video.c", "    case SWFRAME_SOFTWARE:", """    case SWFRAME_SOFTWARE:
        if (plzHevcEligible(par, fps, v->dv_profile)) {
            char reason[160];
            v->hevc.fps = fps;
            if (openHardware(v, st, fps, reason, sizeof(reason))) return true;
            av_bsf_free(&v->bsf);
        }""")
    # A retry after submission keeps the bitstream filter and its Annex B
    # parameters. Never feed filtered packets to an hvcC-configured decoder.
    edit("video.c", "    const AVCodec *codec = avcodec_find_decoder(par->codec_id);",
         """    if (v->hevc.pending) par = v->bsf->par_out;
    const AVCodec *codec = avcodec_find_decoder(par->codec_id);""")
    edit("video.c", 'snprintf(v->description, sizeof(v->description), T("%s %dx%d, %.3g fps, software"),',
         '''snprintf(v->hevc.pending ? v->retry_description : v->description,
             sizeof(v->description), T("%s %dx%d, %.3g fps, software"),''')
    edit("video.c", "    return v->shown.plz.used ?",
         """    if (__atomic_load_n(&v->retried_hevc, __ATOMIC_ACQUIRE)) return v->retry_description;
    return v->shown.plz.used ?""")
    edit("video.c", "        if (!commitSlot(v, ms))", """        if (v->hevc.pending) {
            plzHevcClear(&v->hevc);
            v->hevc.pending = false;
        }
        if (!commitSlot(v, ms))""")
    edit("video.c", "static bool submit(Video *v, const AVPacket *p, bool last)", """
static bool openSoftware(Video *, AVStream *, double, char *, size_t);

// Before the first copied picture, replay the retained access units in
// decode order. This works without seeking the input or duplicating audio.
static bool retryHevc(Video *v, const AVPacket *extra, bool last)
{
    char message[sizeof(v->error)];
    videoDecoderClose(&v->decoder);
    pthread_mutex_lock(&v->lock);
    v->decoder_open = false;
    pthread_mutex_unlock(&v->lock);
    bool ok = openSoftware(v, v->fmt->streams[v->stream], v->hevc.fps, message, sizeof(message));
    if (!ok) fail(v, message);
    else __atomic_store_n(&v->retried_hevc, true, __ATOMIC_RELEASE);
    for (unsigned i = 0; ok && i < v->hevc.count; ++i)
        ok = submitSoftware(v, v->hevc.packets[i], last && !extra && i+1 == v->hevc.count);
    if (ok && extra) ok = submitSoftware(v, extra, last);
    plzHevcRelease(&v->hevc);
    return ok;
}

static bool submit(Video *v, const AVPacket *p, bool last)""")
    edit("video.c", "    for (int tries = 0; tries < SUBMIT_TRIES; tries++) {", """    if (v->hevc.pending) {
        if (!takeFrames(v, 0)) return false;
        if (v->hevc.pending && !plzHevcHold(&v->hevc, p)) return retryHevc(v, p, last);
    }
    for (int tries = 0; tries < SUBMIT_TRIES; tries++) {""")
    edit("video.c", "            char message[96];\n            snprintf(message, sizeof(message), T(\"The video decoder refused",
         """            if (v->hevc.pending) return retryHevc(v, NULL, last);
            char message[96];
            snprintf(message, sizeof(message), T("The video decoder refused""")
    edit("video.c", "    if (!interrupted(v))\n        fail(v, T(\"The video decoder stopped",
         """    if (v->hevc.pending && !interrupted(v)) return retryHevc(v, NULL, last);
    if (!interrupted(v))
        fail(v, T("The video decoder stopped""")
    edit("video.c", "    return ok && takeFrames(v, TAIL_TIMEOUT_NS);", """    if (!ok || !takeFrames(v, TAIL_TIMEOUT_NS)) return false;
    if (v->hevc.pending && v->hevc.count) return retryHevc(v, NULL, true);
    return true;""")
    edit("video.c", "        videoDecoderFlush(&v->decoder);", """        plzHevcClear(&v->hevc);
        videoDecoderFlush(&v->decoder);""")
    edit("video.c", "    if (v->budget) { plz_video_release(v->budget); v->budget = 0; }", "")
    edit("video.c", "    avcodec_free_context(&v->software);", """    plzHevcRelease(&v->hevc);
    if (v->budget) plz_video_release(v->budget);
    avcodec_free_context(&v->software);""")
