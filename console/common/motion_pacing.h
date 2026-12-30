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

/* Only split a 24-30 fps gap once the next source frame is still far enough
   away that producing a midpoint does not delay the frame itself. */
static inline int64_t plz_motion_window(int64_t shown_pts, int64_t next_pts, int64_t media_ns) {
    int64_t delta = next_pts - shown_pts;
    if (delta < 30000000LL || delta > 52000000LL) return 0;
    if (media_ns < shown_pts + delta / 2) return 0;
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
    if (gap_ns <= 0 || elapsed_ns + PLZ_MOTION_MARGIN_NS >= gap_ns) {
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
