// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

#define PLZ_MOTION_MIN_GAP_NS 5000000LL
#define PLZ_MOTION_MARGIN_NS 2000000LL

typedef struct {
    unsigned backoff, misses;
} PlzMotionPacer;

static inline void plz_motion_reset(PlzMotionPacer *p) {
    p->backoff = 0;
    p->misses = 0;
}

/* Pick the closest 60 Hz refresh instead of waiting until the midpoint
   has passed. At 30 fps the next refresh would already be the next original.
   Keep the budget relative to the actual next source timestamp. */
static inline int64_t plz_motion_window(int64_t shown_pts, int64_t next_pts, int64_t media_ns) {
    if (next_pts <= shown_pts || media_ns < shown_pts || media_ns >= next_pts) return 0;
    uint64_t delta = (uint64_t)next_pts - (uint64_t)shown_pts;
    if (delta < 30000000 || delta > 52000000) return 0;
    int64_t midpoint = shown_pts + (int64_t)(delta / 2);
    if (midpoint - media_ns > 1000000000LL / 120) return 0;
    int64_t gap = next_pts - media_ns;
    return gap >= PLZ_MOTION_MIN_GAP_NS ? gap : 0;
}

/* Call once per source frame, even while waiting out a backoff. */
static inline void plz_motion_frame(PlzMotionPacer *p) {
    if (p->backoff) --p->backoff;
}

/* Call after a midpoint attempt. Returns 1 when the result beat its deadline.
   A miss starts a short backoff and only reaches the old 120-frame pause after
   repeated misses, so one expensive scene does not disable smoothing for five
   seconds. */
static inline int plz_motion_complete(PlzMotionPacer *p, int64_t gap_ns, int64_t elapsed_ns) {
    if (gap_ns <= PLZ_MOTION_MARGIN_NS || elapsed_ns < 0 || elapsed_ns >= gap_ns - PLZ_MOTION_MARGIN_NS) {
        if (p->misses < 6) ++p->misses;
        unsigned shift = p->misses > 6 ? 5 : p->misses ? p->misses - 1 : 0;
        unsigned wait = 4u << shift;
        p->backoff = wait > 120 ? 120 : wait;
        return 0;
    }
    p->backoff = 0;
    p->misses = 0;
    return 1;
}
