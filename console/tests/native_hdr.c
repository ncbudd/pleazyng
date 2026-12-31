// SPDX-License-Identifier: GPL-3.0-or-later
// Run the player's trial, image and presentation wrappers with a simulated
// display. The separate Mesa fixture exercises the actual compositor.
#define _POSIX_C_SOURCE 200809L
#define PLZ_HDR_HOST_TEST 1
#include <assert.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
typedef int Result, NWindow, Vi2Layer, Vi2Dependency, Vi2PresentOptions, EGLDisplay;
typedef struct { int name; } Vi2Display;
typedef struct { int pixel_format; } GsvImageLayout;
#define R_FAILED(rc) ((rc) != 0)
#define R_SUCCEEDED(rc) ((rc) == 0)
#define EGL_NO_DISPLAY 0

static int current_format, present_result;
static int display_ready = 1, fail_interval = -1, intervals[2];
static u64 ticks = 1;
static u16 peak = 1000;
static u64 armGetSystemTick(void) { return ticks; }
static u64 armTicksToNs(u64 t) { return t; }
static NWindow *nwindowGetDefault(void) { static NWindow w; return &w; }
static Result nwindowGetVi2Display(NWindow *w, Vi2Display **out) {
    static Vi2Display display;
    assert(w == nwindowGetDefault());
    *out = &display;
    return 0;
}
static Result query(int command, void *data, size_t size) {
    if (command == 104) {
        const u64 hdr = 2;
        assert(size == 16);
        memcpy(data, &hdr, sizeof(hdr));
        memcpy((u8 *)data + sizeof(hdr), &peak, sizeof(peak));
    } else {
        assert(command == 105 && size == sizeof(u16));
        *(u16 *)data = 203;
    }
    return 0;
}
#define tipcDispatchInOut(session, command, name, data) query(command, &(data), sizeof(data))
static void glFinish(void) {}
static EGLDisplay eglGetCurrentDisplay(void) { return display_ready; }
static int eglSwapInterval(EGLDisplay display, int interval);

#include "../switch2/native_hdr.c"

Result __real_gsvCreateImage(const GsvImageLayout *layout, u32 memory, u32 *image) {
    current_format = layout->pixel_format;
    *image = memory;
    return 0;
}
static int eglSwapInterval(EGLDisplay display, int interval) {
    assert(display == 1);
    ++intervals[interval];
    if (interval) {
        GsvImageLayout layout = {0};
        u32 image;
        assert(!__wrap_gsvCreateImage(&layout, 1, &image));
    }
    // Some images may already have been created when EGL returns false.
    if (interval == fail_interval) {
        fail_interval = -1;
        return 0;
    }
    return 1;
}
Result __real_vi2PresentLayer(Vi2Layer *layer, u8 slot, u32 image, const Vi2PresentOptions *opts,
                              const Vi2Dependency *producer, u64 *slots, Vi2Dependency *release) {
    (void)layer; (void)slot; (void)image; (void)opts; (void)producer; (void)slots; (void)release;
    return present_result;
}

static void start(void) {
    plzHdrInit(".");
    plzHdrStartSession();
    plzHdrSetRenderReady(true);
    plzHdrNoteContent(true);
    plzHdrPoll(1920, 1080);
}
static int marker(void) { return access("hdr.trial", F_OK) == 0; }

int main(void) {
    char folder[] = "native-hdr-XXXXXX";
    assert(mkdtemp(folder) && chdir(folder) == 0);
    start();
    assert(plzHdrActive() && current_format == 4 && marker());
    plzHdrSwap(true);
    assert(!plzHdrSwaps());
    for (int i = 0; i < 29; i++) {
        plzHdrComposited(1);
        plzHdrSwap(true);
    }
    assert(marker() && plzHdrSwaps() == 29);
    plzHdrRenderFailed();
    plzHdrSwap(true);
    assert(!plzHdrActive() && !marker() && current_format == 0);
    assert(plzHdrSwapFailures() == 1 && plzHdrSwaps() == 29);
    plzHdrNoteContent(true);
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive());

    start();
    for (int i = 0; i < 30; i++) {
        plzHdrComposited(1);
        plzHdrSwap(true);
    }
    assert(!marker() && plzHdrSwaps() == 30 && !plzHdrSwapFailures());
    // Swaps while the user assembles the grid precede the common window.
    plzHdrComposited(4);
    plzHdrSwap(true);
    plzHdrGridSample();
    assert(!plzHdrGridStats().swaps);
    ticks += 40000000;
    plzHdrComposited(4);
    plzHdrSwap(true);
    plzHdrSwap(true); // UI only
    ticks += 200000000;
    plzHdrComposited(3);
    plzHdrSwap(true);
    plzHdrGridSample();
    assert(plzHdrGridStats().swaps == 1 && plzHdrGridStats().longestGapMs == 200);
    ticks += 50000001;
    plzHdrComposited(4);
    plzHdrSwap(false);
    plzHdrGridSample();
    assert(plzHdrGridStats().swaps == 1 && plzHdrGridStats().longestGapMs == 251);
    plzHdrComposited(4);
    plzHdrSwap(true);
    assert(plzHdrGridStats().swaps == 1); // frozen until the next sample
    plzHdrGridSample();
    assert(plzHdrGridStats().swaps == 2 && plzHdrGridStats().longestGapMs == 251);
    plzHdrStartSession();
    assert(!plzHdrGridStats().swaps && !plzHdrGridStats().longestGapMs);
    peak = 203;
    ticks += 1000000000;
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive() && current_format == 0);
    plzHdrShutdown();

    peak = 1000;
    start();
    present_result = 7;
    plzHdrGridSample();
    plzHdrComposited(4);
    assert(__wrap_vi2PresentLayer(NULL, 0, 1, NULL, NULL, NULL, NULL) == 7);
    plzHdrSwap(true);
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive() && marker() && current_format == 0);
    plzHdrGridSample();
    assert(!plzHdrGridStats().swaps);
    assert(plzHdrSwapFailures() == 1 && !plzHdrSwaps());
    plzHdrShutdown();
    start();
    assert(!plzHdrActive() && !marker());
    plzHdrShutdown();
    start();
    assert(plzHdrActive() && marker());
    plzHdrShutdown();
    assert(!marker());
    for (int i = 0; i < 2; ++i) {
        intervals[0] = intervals[1] = 0;
        fail_interval = i;
        start();
        assert(!plzHdrActive() && marker() && current_format == 0);
        plzHdrPoll(1920, 1080); // No redundant replacement after successful recovery.
        assert(intervals[0] == 2 && intervals[1] == 2);
        plzHdrShutdown();
        start();
        assert(!plzHdrActive() && !marker());
        plzHdrShutdown();
    }
    start();
    assert(plzHdrActive() && current_format == 4);
    plzHdrNoteContent(false);
    fail_interval = 1;
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive() && !marker());
    int calls = intervals[1];
    plzHdrNoteContent(true);
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive() && current_format == 0 && intervals[1] == calls + 1);
    plzHdrPoll(1920, 1080);
    assert(plzHdrActive() && current_format == 4 && marker());
    display_ready = 0;
    plzHdrRenderFailed();
    assert(!plzHdrActive() && current_format == 4 && !marker());
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive() && current_format == 4);
    display_ready = 1;
    plzHdrPoll(1920, 1080);
    assert(!plzHdrActive() && current_format == 0);
    assert(plzHdrSwapFailures() == 1 && !plzHdrSwaps());
    plzHdrShutdown();
    assert(chdir("..") == 0 && rmdir(folder) == 0);
    puts("Switch 2 HDR trial, EGL recovery, compositor failure, display change and VI2 refusal passed");
}
