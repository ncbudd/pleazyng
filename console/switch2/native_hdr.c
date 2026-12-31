// SPDX-License-Identifier: GPL-3.0-or-later
// Reverse-engineered Switch 2 HDR output path. VI2 commands 104 and 105
// report the active HDR output and paper white. GSV pixel_format 4 is
// RGB10A2_PQ; the EGL surface still presents its bytes as RGBA8, so the final
// shader packs three 10-bit PQ channels into each pixel. Image creation is
// wrapped because EGL asks GSV for its swapchain images; changing the swap
// interval makes EGL recreate them with the selected format.
#if defined(__SWITCH2__) || defined(PLZ_HDR_HOST_TEST)
#if defined(__SWITCH2__)
#define _POSIX_C_SOURCE 200809L
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include <switch.h>
#include <switch2/services/gsv.h>
#include <switch2/services/vi2.h>
#endif

#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "hdr_policy.h"
#include "native_hdr.h"

#ifndef KAIVIDEO_VERSION
#define KAIVIDEO_VERSION "dev"
#else
typedef int plz_native_hdr_dummy;
#endif

#define HDR_TRIAL_FRAMES 30
#define HDR_CONTENT_HOLD_NS 2000000000ULL
#define HDR_IMAGE_PIXEL_FORMAT_RGB10A2_PQ 4u
#define HDR_STATUS_COMMAND 104u
#define HDR_PAPER_WHITE_COMMAND 105u
#define HDR_STATUS_IS_HDR 2ull

typedef enum {
    HDR_SKIP_THIS_RUN,  // The previous run stopped before its trial finished.
    HDR_NO_HDR_YET,
    HDR_ON_TRIAL,
    HDR_FINE,
} HdrState;

static char g_trial_path[768];
static HdrState g_state = HDR_NO_HDR_YET;
static bool g_initialized, g_enabled = true, g_render_ready;
static bool g_content;
static unsigned g_trial_frames, g_swaps, g_swap_failures;
static unsigned g_composited;
static bool g_restore_pending, g_grid_started;
static uint64_t g_grid_last;
static PlzHdrGridStats g_grid, g_sampled_grid;
static unsigned g_swap_streak;
static int g_wanted;
static int g_screen_hdr;
static int g_present_refused;
static int g_render_failed;
static float g_peak, g_white = PLZ_HDR_SDR_WHITE;
static uint64_t g_content_until, g_last_query;

static uint64_t now_ns(void) {
    return armTicksToNs(armGetSystemTick());
}

static bool trial_failed(void) {
    FILE *f = fopen(g_trial_path, "rb");
    if (!f)
        return false;
    char build[96] = {0};
    size_t n = fread(build, 1, sizeof(build) - 1, f);
    fclose(f);
    return n > 0 && !strcmp(build, KAIVIDEO_VERSION);
}

static bool begin_trial(void) {
    FILE *f = fopen(g_trial_path, "wb");
    if (!f)
        return false;
    fputs(KAIVIDEO_VERSION, f);
    bool ok = fflush(f) == 0;
    if (ok)
        ok = fsync(fileno(f)) == 0;
    if (fclose(f) != 0)
        ok = false;
    if (!ok)
        remove(g_trial_path);
    return ok;
}

static void end_trial(void) {
    remove(g_trial_path);
}

static void query_display(void) {
    float peak = 0.0f, white = 0.0f;
    NWindow *window = nwindowGetDefault();
    Vi2Display *display = NULL;
    if (window && R_SUCCEEDED(nwindowGetVi2Display(window, &display)) && display) {
        struct {
            u64 format;
            u16 peak, unknown[3];
        } status = {0};
        u16 paper = 0;
        Result rc = tipcDispatchInOut(vi2GetServiceSession(), HDR_STATUS_COMMAND, display->name, status);
        if (R_SUCCEEDED(rc) && status.format == HDR_STATUS_IS_HDR &&
            R_SUCCEEDED(tipcDispatchInOut(vi2GetServiceSession(), HDR_PAPER_WHITE_COMMAND, display->name, paper)) &&
            paper && status.peak > paper) {
            peak = (float)status.peak;
            white = (float)paper;
        }
    }
    g_peak = peak;
    g_white = white > 0.0f ? white : PLZ_HDR_SDR_WHITE;
}

static void replace_images(bool hdr) {
    g_swap_streak = 0;
    __atomic_store_n(&g_wanted, hdr ? 1 : 0, __ATOMIC_RELEASE);
    glFinish();
    EGLDisplay display = eglGetCurrentDisplay();
    bool changed = false;
    if (display != EGL_NO_DISPLAY) {
        // Always restore interval 1, even when the first change failed.
        // Creating an image alone does not confirm EGL accepted the chain.
        bool reset = eglSwapInterval(display, 0);
        bool restored = eglSwapInterval(display, 1);
        changed = reset && restored;
    }
    if (hdr && !changed)
        __atomic_store_n(&g_present_refused, 1, __ATOMIC_RELEASE);
    g_restore_pending = !hdr && !changed;
    if (!hdr && changed)
        __atomic_store_n(&g_screen_hdr, 0, __ATOMIC_RELEASE);
}

void plzHdrInit(const char *config_folder) {
    memset(g_trial_path, 0, sizeof(g_trial_path));
    if (config_folder && config_folder[0])
        snprintf(g_trial_path, sizeof(g_trial_path), "%s/hdr.trial", config_folder);
    g_state = HDR_NO_HDR_YET;
    if (trial_failed()) {
        remove(g_trial_path);
        g_state = HDR_SKIP_THIS_RUN;
    }
    g_content = false;
    g_content_until = 0;
    g_last_query = 0;
    g_trial_frames = 0;
    g_swap_streak = 0;
    g_restore_pending = false;
    g_wanted = 0;
    g_screen_hdr = 0;
    g_present_refused = 0;
    g_render_failed = 0;
    g_peak = 0.0f;
    g_white = PLZ_HDR_SDR_WHITE;
    g_render_ready = false;
    g_enabled = true;
    g_initialized = true;
}

void plzHdrSetEnabled(bool enabled) {
    g_enabled = enabled;
    if (!enabled) {
        g_content = false;
        if (g_state == HDR_ON_TRIAL) {
            end_trial();
            g_state = HDR_NO_HDR_YET;
            g_trial_frames = 0;
        }
    }
}

void plzHdrShutdown(void) {
    // A normal exit before the 30-frame trial completes is not a crash.
    // Remove the marker so the next launch can try HDR instead of treating
    // the previous run as a failed trial.
    if (g_state == HDR_ON_TRIAL) {
        end_trial();
        g_state = HDR_NO_HDR_YET;
        g_trial_frames = 0;
    }
}

void plzHdrSetRenderReady(bool ready) {
    g_render_ready = ready;
}

void plzHdrNoteContent(bool hdr) {
    if (!hdr || !g_enabled) {
        g_content = false;
        g_content_until = 0;
        return;
    }
    g_content = true;
    g_content_until = now_ns() + HDR_CONTENT_HOLD_NS;
}

void plzHdrStartSession(void) {
    g_swaps = g_swap_failures = 0;
    g_grid_started = false;
    g_grid = g_sampled_grid = (PlzHdrGridStats){0};
    g_composited = 0;
}

unsigned plzHdrSwaps(void) { return g_swaps; }
unsigned plzHdrSwapFailures(void) { return g_swap_failures; }

void plzHdrComposited(unsigned panes) {
    g_composited = panes;
}

static void grid_gap(uint64_t now) {
    // Include the leading and trailing edge, even if no more swaps arrive.
    // Round up so a gap just over the 250 ms limit cannot pass.
    uint64_t gap = now < g_grid_last ? UINT32_MAX : (now - g_grid_last + 999999) / 1000000;
    if (gap > g_grid.longestGapMs)
        g_grid.longestGapMs = gap > UINT32_MAX ? UINT32_MAX : (unsigned)gap;
}

void plzHdrGridSample(void) {
    uint64_t now = now_ns();
    if (!g_grid_started) {
        g_grid_started = true;
        g_grid_last = now;
    } else {
        grid_gap(now);
    }
    g_sampled_grid = g_grid;
}

PlzHdrGridStats plzHdrGridStats(void) { return g_sampled_grid; }

void plzHdrSwap(bool success) {
    // Ignore UI-only swaps during the content hold interval.
    if (!g_composited)
        return;
    unsigned panes = g_composited;
    g_composited = 0;
    if (plz_hdr_swap_failed(&g_swap_streak, success))
        __atomic_store_n(&g_present_refused, 1, __ATOMIC_RELEASE);
    if (!success || !plzHdrActive()) {
        ++g_swap_failures;
        g_trial_frames = 0;
        return;
    }
    ++g_swaps;
    if (panes == 4 && g_grid_started) {
        uint64_t now = now_ns();
        grid_gap(now);
        ++g_grid.swaps;
        g_grid_last = now;
    }
    if (g_state != HDR_ON_TRIAL)
        return;
    if (++g_trial_frames >= HDR_TRIAL_FRAMES) {
        end_trial();
        g_state = HDR_FINE;
        g_trial_frames = 0;
    }
}

void plzHdrRenderFailed(void) {
    // Retire this presentation once. The following EGL swap may succeed
    // on the replacement SDR surface and must not count toward HDR.
    g_composited = 0;
    ++g_swap_failures;
    __atomic_store_n(&g_render_failed, 1, __ATOMIC_RELEASE);
    if (g_state == HDR_ON_TRIAL)
        end_trial();
    g_state = HDR_SKIP_THIS_RUN;
    g_trial_frames = 0;
    g_content = false;
    replace_images(false);
}

void plzHdrPoll(int width, int height) {
    (void)width;
    (void)height;
    if (!g_initialized)
        return;
    uint64_t now = now_ns();
    if (!g_last_query || now - g_last_query >= 1000000000ULL) {
        query_display();
        g_last_query = now;
    }
    int refused = __atomic_exchange_n(&g_present_refused, 0, __ATOMIC_ACQ_REL);
    if (refused) {
        // Leave the trial marker so the next launch skips HDR once and then
        // retries, avoiding a crash loop from a refused HDR presentation.
        g_state = HDR_SKIP_THIS_RUN;
        g_trial_frames = 0;
        g_content = false;
        g_render_ready = false;
        replace_images(false);
        return;
    }
    // A missing display or rejected interval can also interrupt the
    // return to SDR. Retry even when the compositor is disabled.
    if (g_restore_pending) {
        replace_images(false);
        return;
    }
    if (__atomic_load_n(&g_render_failed, __ATOMIC_ACQUIRE))
        return;

    bool content = g_content && now < g_content_until;
    bool display_ok = g_peak > 0.0f && g_white > 0.0f;
    bool desired = g_enabled && g_render_ready && display_ok && content && g_state != HDR_SKIP_THIS_RUN;
    if (desired && g_state == HDR_NO_HDR_YET) {
        if (begin_trial()) {
            g_state = HDR_ON_TRIAL;
            g_trial_frames = 0;
        } else {
            g_state = HDR_SKIP_THIS_RUN;
            desired = false;
        }
    }
    if (!desired && g_state == HDR_ON_TRIAL) {
        end_trial();
        g_state = HDR_NO_HDR_YET;
        g_trial_frames = 0;
    }
    bool want_hdr = desired && (g_state == HDR_ON_TRIAL || g_state == HDR_FINE);
    if (want_hdr != (__atomic_load_n(&g_wanted, __ATOMIC_ACQUIRE) != 0) ||
        want_hdr != (__atomic_load_n(&g_screen_hdr, __ATOMIC_ACQUIRE) != 0)) {
        replace_images(want_hdr);
        if (want_hdr && (__atomic_exchange_n(&g_present_refused, 0, __ATOMIC_ACQ_REL) ||
                         !__atomic_load_n(&g_screen_hdr, __ATOMIC_ACQUIRE))) {
            // EGL or GSV rejected the HDR surface. Keep the trial file so the
            // next launch starts in SDR, and use SDR for this session.
            g_state = HDR_SKIP_THIS_RUN;
            replace_images(false);
        }
    }
}

bool plzHdrActive(void) {
    if (!g_initialized || !g_enabled || !g_render_ready || g_restore_pending ||
        __atomic_load_n(&g_render_failed, __ATOMIC_ACQUIRE) || __atomic_load_n(&g_present_refused, __ATOMIC_ACQUIRE))
        return false;
    if (!__atomic_load_n(&g_screen_hdr, __ATOMIC_ACQUIRE))
        return false;
    return g_state == HDR_ON_TRIAL || g_state == HDR_FINE;
}

float plzHdrPeak(void) {
    return g_peak;
}

float plzHdrWhite(void) {
    return g_white;
}

Result __real_gsvCreateImage(const GsvImageLayout *layout, u32 memory_id, u32 *out_image_id);

Result __wrap_gsvCreateImage(const GsvImageLayout *layout, u32 memory_id, u32 *out_image_id) {
    if (__atomic_load_n(&g_wanted, __ATOMIC_ACQUIRE) && layout) {
        GsvImageLayout hdr = *layout;
        hdr.pixel_format = HDR_IMAGE_PIXEL_FORMAT_RGB10A2_PQ;
        Result rc = __real_gsvCreateImage(&hdr, memory_id, out_image_id);
        if (R_SUCCEEDED(rc)) {
            __atomic_store_n(&g_screen_hdr, 1, __ATOMIC_RELEASE);
            return rc;
        }
        // A later allocation in this swapchain must not hide a mixed format.
        __atomic_store_n(&g_present_refused, 1, __ATOMIC_RELEASE);
        __atomic_store_n(&g_screen_hdr, 0, __ATOMIC_RELEASE);
    }
    return __real_gsvCreateImage(layout, memory_id, out_image_id);
}

Result __real_vi2PresentLayer(Vi2Layer *layer, u8 slot, u32 image_id, const Vi2PresentOptions *options,
                              const Vi2Dependency *producer, u64 *out_slots, Vi2Dependency *out_release);

Result __wrap_vi2PresentLayer(Vi2Layer *layer, u8 slot, u32 image_id, const Vi2PresentOptions *options,
                              const Vi2Dependency *producer, u64 *out_slots, Vi2Dependency *out_release) {
    Result rc = __real_vi2PresentLayer(layer, slot, image_id, options, producer, out_slots, out_release);
    if (R_FAILED(rc) && __atomic_load_n(&g_wanted, __ATOMIC_ACQUIRE))
        __atomic_store_n(&g_present_refused, (int)rc, __ATOMIC_RELEASE);
    return rc;
}

#else
typedef int plz_native_hdr_dummy;
#endif
