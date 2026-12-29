"""Install client composition after mpv's paired decoder on both TV targets."""
from pathlib import Path
import shutil
import json


def integrate(tree):
    def replace(file, before, after):
        path = tree / file
        source = path.read_text()
        if source.count(before) != 1:
            raise ValueError(f"Unexpected TV mpv anchor in {file}: {before}")
        path.write_text(source.replace(before, after))

    source = Path(__file__).parent
    kernel = (source / "dv_compose.cl").read_text()
    (tree / 'player/dv_kernel.h').write_text("static const char *pz_kernel = " + json.dumps(kernel) + ";\n")
    shutil.copyfile(source.parent.parent / 'shared/tv_mpv/opencl_devices.h', tree / 'player/opencl_devices.h')
    shutil.copyfile(source.parent.parent / "native/video/hdr10plus_meter.h", tree / "player/hdr10plus_meter.h")
    for name in ('dv_workers.h', 'hdr10plus_frame.h', 'dv_compose.h', 'dv_opencl.h', 'opencl_blend.h', 'dv_frame.h', 'hdr_transfer.h'):
        shutil.copyfile(Path(__file__).with_name(name), tree / 'player' / name)
    replace('options/options.h', '    int video_sync;', '''    int pleazyng_dv;
    int video_sync;''')
    replace('options/options.c', '    {"video-sync", OPT_CHOICE(video_sync,', '''    {"pleazyng-dv", OPT_CHOICE(pleazyng_dv, {"off",0}, {"compose",1}, {"base",2})},
    {"video-sync", OPT_CHOICE(video_sync,''')
    replace('player/core.h', 'typedef struct MPContext {', '''typedef struct MPContext {
    struct pz_gpu *pz_gpu;
    struct pz_pool *pz_workers;
    int pz_late, pz_plus_late, pz_plus_frames;
    int64_t pz_plus_retry;
    bool pz_degraded;
    int pz_fel_frames, pz_reshaped_frames, pz_base_frames, pz_gpu_frames;''')
    replace('player/video.c', '#include "screenshot.h"', '''#include "screenshot.h"
#include "demux/stheader.h"
#include "dv_frame.h"
#include "hdr10plus_frame.h"

__attribute__((visibility("default"))) int mpv_pleazyng_dv_abi(void);
int mpv_pleazyng_dv_abi(void) { return 1; }''')
    replace('player/video.c', '        vo_chain_uninit(mpctx->vo_chain);', """        pz_gpu_destroy(&mpctx->pz_gpu);
        pz_pool_close(&mpctx->pz_workers);
        mpctx->pz_late = 0;
        mpctx->pz_plus_late = mpctx->pz_plus_frames = 0;
        mpctx->pz_plus_retry = 0;
        mpctx->pz_degraded = false;
        mpctx->pz_fel_frames = mpctx->pz_reshaped_frames = mpctx->pz_base_frames = mpctx->pz_gpu_frames = 0;
        vo_chain_uninit(mpctx->vo_chain);""")
    replace('player/video.c', '    mpctx->next_frames[mpctx->num_next_frames++] = frame;', '''    struct track *track = mpctx->current_track[0][STREAM_VIDEO];
    int mode = mpctx->video_out->opts->pleazyng_dv;
    if (mode && track && track->stream && track->stream->codec) {
        int profile = track->stream->codec->dv_profile;
        if (profile == 7 || profile == 8) {
            bool enabled = mode == 1 && !mpctx->pz_degraded;
            int64_t start = mp_time_ns();
            enum pz_picture path = pz_convert_frame(&frame, profile, enabled, &mpctx->pz_gpu, &mpctx->pz_workers);
            double fps = frame->nominal_fps;
            if (!(fps >= 1 && fps <= 240)) fps = 24;
            double budget = .85e9 / (fps * mpctx->opts->playback_speed);
            // Exclude kernel compilation and the first device allocation.
            if (path != PZ_BASE && (mpctx->pz_fel_frames || mpctx->pz_reshaped_frames)) {
                double cost = (mp_time_ns() - start) * 1e-9 * fps * mpctx->opts->playback_speed;
                mpctx->pz_late = cost > 0.85 ? mpctx->pz_late + 1 : MPMAX(0, mpctx->pz_late - 1);
                if (mpctx->pz_late >= 3) {
                    MP_WARN(mpctx, "TV DV composition behind playback, using compatible base layer.\\n");
                    mpctx->pz_degraded = true;
                    pz_gpu_destroy(&mpctx->pz_gpu);
                }
            }
            // Metadata has lower priority than reconstruction. Never let its
            // cost trip the FEL fallback or run on an opaque NDL surface.
            int64_t now = mp_time_ns();
            if (now >= mpctx->pz_plus_retry && now - start < budget &&
                pz_attach_hdr_plus(frame, &mpctx->pz_workers)) {
                if (mpctx->pz_plus_frames < INT_MAX) ++mpctx->pz_plus_frames;
                mpctx->pz_plus_late = mp_time_ns() - start > budget ? mpctx->pz_plus_late + 1 : 0;
                if (mpctx->pz_plus_late >= 3) {
                    mpctx->pz_plus_late = 0;
                    mpctx->pz_plus_retry = mp_time_ns() + 5000000000LL;
                }
            }
            if (mpctx->pz_gpu) mpctx->pz_gpu_frames = mpctx->pz_gpu->frames;
            int *counter = path == PZ_FEL ? &mpctx->pz_fel_frames :
                           path == PZ_RESHAPED ? &mpctx->pz_reshaped_frames : &mpctx->pz_base_frames;
            if (*counter < INT_MAX) ++*counter;
        }
    }
    mpctx->next_frames[mpctx->num_next_frames++] = frame;''')
    # Explicit base and LG compressed sessions must not wait on the
    # software EL decoder. Also unblock malformed sources with no EL output.
    replace('player/loadfile.c', '        track ? sh_stream_dependent_sibling(track->stream) : NULL);',
            '''        track && mpctx->video_out && mpctx->video_out->opts->pleazyng_dv == 1
            ? sh_stream_dependent_sibling(track->stream) : NULL);''')
    replace('filters/f_enhancement_pair.c', '(p->num_bl_pending >= QUEUE_MAX && p->el_seen)',
            'p->num_bl_pending >= QUEUE_MAX')
    replace('player/command.c', 'static int mp_property_mistimed_frame_count(', '''static int mp_property_pz_frames(void *ctx, struct m_property *prop, int action, void *arg)
{
    MPContext *mpctx = ctx;
    int value = !strcmp(prop->name, "pleazyng-dv-degraded") ? mpctx->pz_degraded :
                !strcmp(prop->name, "pleazyng-hdr10plus-frames") ? mpctx->pz_plus_frames :
                !strcmp(prop->name, "pleazyng-gpu-frames") ? mpctx->pz_gpu_frames :
                !strcmp(prop->name, "pleazyng-fel-frames") ? mpctx->pz_fel_frames :
                !strcmp(prop->name, "pleazyng-reshaped-frames") ? mpctx->pz_reshaped_frames :
                mpctx->pz_base_frames;
    return m_property_int_ro(action, arg, value);
}

static int mp_property_mistimed_frame_count(''')
    replace('player/command.c', '    {"video-frame-info", mp_property_video_frame_info},', '''    {"pleazyng-dv-degraded", mp_property_pz_frames},
    {"pleazyng-hdr10plus-frames", mp_property_pz_frames},
    {"pleazyng-gpu-frames", mp_property_pz_frames},
    {"pleazyng-fel-frames", mp_property_pz_frames},
    {"pleazyng-reshaped-frames", mp_property_pz_frames},
    {"pleazyng-base-frames", mp_property_pz_frames},
    {"video-frame-info", mp_property_video_frame_info},''')
