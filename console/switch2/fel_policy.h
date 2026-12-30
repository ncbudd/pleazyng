// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

enum {
    PLZ_FEL_PROCESS,
    PLZ_FEL_SKIP,
    PLZ_FEL_SUSPEND,
};

typedef struct {
    unsigned skipped;
    int suspended;
} PlzFelPacer;

static inline void plz_fel_pacer_reset(PlzFelPacer *p) {
    p->skipped = 0;
    p->suspended = 0;
}

// A profile 5 picture without its mapping can show green or purple output, so
// it is always processed even when late. Other profiles can show the compatible
// base picture for a late frame and resume the enhanced path as soon as the
// clock is no longer a frame behind. A long overbudget run stops decoding the
// enhancement layer until a seek re-arms it instead of spending CPU on frames
// that cannot reach the display in time.
static inline int plz_fel_decide(PlzFelPacer *p, int profile, int64_t clock_ns,
                                 int64_t pts_ns, int64_t frame_ns, int64_t no_clock) {
    if (p->suspended) return PLZ_FEL_SUSPEND;
    if (profile == 5 || clock_ns == no_clock || frame_ns <= 0 || clock_ns <= pts_ns) {
        p->skipped = 0;
        return PLZ_FEL_PROCESS;
    }
    if (clock_ns - pts_ns > frame_ns) {
        if (++p->skipped >= 16) {
            p->suspended = 1;
            return PLZ_FEL_SUSPEND;
        }
        return PLZ_FEL_SKIP;
    }
    p->skipped = 0;
    return PLZ_FEL_PROCESS;
}
