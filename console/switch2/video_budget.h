// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

#define PLZ_VIDEO_BUDGET (UINT64_C(2560) * 1024 * 1024)

typedef struct {
    uint64_t used, limit;
} PlzVideoBudget;

static inline int plz_budget_take(PlzVideoBudget *b, uint64_t bytes) {
    if (bytes > b->limit - b->used) return 0;
    b->used += bytes;
    return 1;
}
static inline void plz_budget_give(PlzVideoBudget *b, uint64_t bytes) {
    b->used = bytes <= b->used ? b->used - bytes : 0;
}
// Queue/shown buffers may widen for packed ten-bit FEL, and each video may
// keep a motion snapshot and midpoint. Include a conservative decoder
// allocation so opening panes stops before memory is exhausted.
static inline uint64_t plz_video_estimate(int w, int h, int pane) {
    if (w < 2 || h < 2) return 0;
    uint64_t pixels = (uint64_t)w * h;
    uint64_t buffers = pixels * (UINT64_C(12) + 3); // four wide slots + motion
    if (!pane) buffers += pixels * 3;              // preview can inherit a wide slot
    uint64_t codec = pixels >= UINT64_C(3840) * 2160 ? (UINT64_C(256) << 20) :
                     pixels >= UINT64_C(1920) * 1080 ? (UINT64_C(64) << 20) : (UINT64_C(24) << 20);
    return buffers + codec;
}

int plz_video_reserve(uint64_t bytes);
void plz_video_release(uint64_t bytes);
uint64_t plz_video_estimate_shared(int w, int h, int pane);
