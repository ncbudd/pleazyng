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
         """    if (v->hevc.reserved) par = v->bsf->par_out;
    const AVCodec *codec = avcodec_find_decoder(par->codec_id);""")
    edit("video.c", 'snprintf(v->description, sizeof(v->description), T("%s %dx%d, %.3g fps, software"),',
         '''snprintf(v->hevc.reserved ? v->retry_description : v->description,
             sizeof(v->description), T("%s %dx%d, %.3g fps, software"),''')
    edit("video.c", "    return v->shown.plz.used ?",
         """    if (__atomic_load_n(&v->retried_hevc, __ATOMIC_ACQUIRE)) return v->retry_description;
    return v->shown.plz.used ?""")
    # The last few reordered pictures can arrive in separate bursts. Share
    # a single deadline across the drain, including time spent queuing.
    edit("video.c", """    VideoFrame f;
    while (R_SUCCEEDED(videoDecoderGetFrame(&v->decoder, &f, timeout_ns))) {
        timeout_ns = 0;""", """    VideoFrame f;
    unsigned stale = 0;
    int64_t preroll_ns = INT64_MIN;
    u64 budget = v->hevc.reserved && v->hevc.count ? timeout_ns : 0;
    u64 start = budget ? armGetSystemTick() : 0;
    for (;;) {
        if (v->hevc.reserved && interrupted(v)) return false;
        if (budget) {
            u64 elapsed = armTicksToNs(armGetSystemTick() - start);
            bool more = v->hevc.pending || v->hevc.last_output_ns < v->submitted_max_ns;
            timeout_ns = more && elapsed < budget ? budget - elapsed : 0;
        }
        if (R_FAILED(videoDecoderGetFrame(&v->decoder, &f, timeout_ns))) break;
        timeout_ns = 0;
        if (v->hevc.reserved && (!v->hevc.count || f.timestamp_ns > v->submitted_max_ns ||
            (f.timestamp_ns < v->skip_until_ns && (f.timestamp_ns <= preroll_ns ||
             plzHevcMissedPicture(&v->hevc, f.timestamp_ns, v->skip_until_ns, v->time_base))))) {
            videoDecoderReleaseFrame(&v->decoder, &f);
            if (++stale >= PLZ_HEVC_TRIAL_PACKETS) {
                v->hevc.replay_needed = true;
                break;
            }
            continue;
        }""")
    # Seek preroll confirms decoder progress even though no slot is queued.
    edit("video.c", "        if (f.timestamp_ns < v->skip_until_ns || f.timestamp_ns > v->submitted_max_ns) {",
         """        if (v->hevc.reserved && f.timestamp_ns < v->skip_until_ns) {
            preroll_ns = f.timestamp_ns;
            v->hevc.since_output = 0;
        }
        if (f.timestamp_ns < v->skip_until_ns || f.timestamp_ns > v->submitted_max_ns) {""")
    edit("video.c", "        Slot *s = waitForSlot(v);\n        if (!s) {\n            videoDecoderReleaseFrame",
         """        if (v->hevc.reserved &&
            plzHevcMissedPicture(&v->hevc, f.timestamp_ns, v->skip_until_ns, v->time_base)) {
            videoDecoderReleaseFrame(&v->decoder, &f);
            v->hevc.replay_needed = true;
            break;
        }
        Slot *s = waitForSlot(v);
        if (!s) {
            videoDecoderReleaseFrame""")
    # Queued pictures can outlive the decoder that produced them.
    edit("video.c", "    bool tried_wide, wide_room;", "    bool tried_wide, wide_room, hardware;")
    edit("video.c", "        v->count++;\n        v->stats.decoded++;", """        v->slots[(v->head + v->count) % VIDEO_QUEUE].hardware = v->decoder_open;
        v->count++;
        v->stats.decoded++;""")
    edit("video.c", "            if (v->decoder_open) ++v->stats.hevc_hw;",
         "            if (v->shown.hardware) ++v->stats.hevc_hw;")
    edit("video.c", "        if (R_FAILED(rc))\n            continue;\n        if (!commitSlot(v, ms))", """        if (R_FAILED(rc)) {
            if (!v->hevc.reserved) continue;
            v->hevc.replay_needed = true;
            break;
        }
        if (v->hevc.reserved) plzHevcCopied(&v->hevc, s->pts_ns, v->time_base);
        if (!commitSlot(v, ms))""")
    edit("video.c", "static bool submit(Video *v, const AVPacket *p, bool last)", """
static bool openSoftware(Video *, AVStream *, double, char *, size_t);

// Resume after the last queued hardware picture. Replay access units in
// decode order. This works without seeking the input or duplicating audio.
static bool retryHevc(Video *v, const AVPacket *extra, bool last)
{
    char message[sizeof(v->error)];
    videoDecoderClose(&v->decoder);
    pthread_mutex_lock(&v->lock);
    v->decoder_open = false;
    pthread_mutex_unlock(&v->lock);
    if (!v->hevc.pending && v->hevc.last_output_ns < INT64_MAX)
        v->skip_until_ns = v->hevc.last_output_ns + 1;
    bool ok = openSoftware(v, v->fmt->streams[v->stream], v->hevc.fps, message, sizeof(message));
    if (!ok) fail(v, message);
    else __atomic_store_n(&v->retried_hevc, true, __ATOMIC_RELEASE);
    for (unsigned i = 0; ok && !interrupted(v) && i < v->hevc.count; ++i)
        ok = submitSoftware(v, v->hevc.packets[i], last && !extra && i+1 == v->hevc.count);
    if (interrupted(v)) ok = false;
    if (ok && extra) ok = submitSoftware(v, extra, last);
    plzHevcRelease(&v->hevc);
    return ok;
}

static bool submit(Video *v, const AVPacket *p, bool last)""")
    # Only accepted packets can account for hardware output. Until then
    # the caller owns the packet and supplies it once as the replay tail.
    edit("video.c", """    if (ns > v->submitted_max_ns)
        v->submitted_max_ns = ns;""", """    if (!v->hevc.reserved && ns > v->submitted_max_ns)
        v->submitted_max_ns = ns;""")
    edit("video.c", "        Result rc = videoDecoderSubmit(", """        if (v->hevc.replay_needed) return retryHevc(v, p, last);
        Result rc = videoDecoderSubmit(""")
    edit("video.c", """        if (R_SUCCEEDED(rc))
            return true;
        if (rc != KERNELRESULT(TimedOut)""", """        if (R_SUCCEEDED(rc)) {
            if (v->hevc.reserved) {
                if (ns > v->submitted_max_ns) v->submitted_max_ns = ns;
                if (!plzHevcHold(&v->hevc, p)) return retryHevc(v, p, last);
            }
            return true;
        }
        if (rc != KERNELRESULT(TimedOut)""")
    edit("video.c", "            char message[96];\n            snprintf(message, sizeof(message), T(\"The video decoder refused",
         """            if (v->hevc.reserved) return retryHevc(v, p, last);
            char message[96];
            snprintf(message, sizeof(message), T("The video decoder refused""")
    edit("video.c", "    if (!interrupted(v))\n        fail(v, T(\"The video decoder stopped",
         """    if (v->hevc.reserved && !interrupted(v)) return retryHevc(v, p, last);
    if (!interrupted(v))
        fail(v, T("The video decoder stopped""")
    edit("video.c", "    return ok && takeFrames(v, TAIL_TIMEOUT_NS);", """    if (!ok || !takeFrames(v, TAIL_TIMEOUT_NS)) return false;
    if (v->hevc.reserved && v->hevc.count && (v->hevc.pending || v->hevc.replay_needed ||
        v->hevc.last_output_ns < v->submitted_max_ns)) return retryHevc(v, NULL, true);
    return true;""")
    edit("video.c", "        videoDecoderFlush(&v->decoder);", """        plzHevcClear(&v->hevc);
        videoDecoderFlush(&v->decoder);""")
    edit("video.c", "    if (v->budget) { plz_video_release(v->budget); v->budget = 0; }", "")
    edit("video.c", "    avcodec_free_context(&v->software);", """    plzHevcRelease(&v->hevc);
    if (v->budget) plz_video_release(v->budget);
    avcodec_free_context(&v->software);""")
