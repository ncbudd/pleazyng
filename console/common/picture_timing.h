// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

// Count source pictures only. A burst of catch-up frames must not hide a
// stall between slow UI polls. The owner publishes this with the frame count.
typedef struct {
    uint64_t lastUs;
    unsigned pictures, stalls;
} PlzPictureTiming;

static inline void plz_picture_at(PlzPictureTiming *t, uint64_t nowUs) {
    if (t->pictures && (nowUs < t->lastUs || nowUs - t->lastUs > 250000))
        ++t->stalls;
    ++t->pictures;
    t->lastUs = nowUs;
}
