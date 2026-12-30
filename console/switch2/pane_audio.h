// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

#define PLZ_AUDIO_SYNC_LIMIT_NS 1500000000LL
#define PLZ_AUDIO_SYNC_TIMEOUT_NS 5000000000ULL

// Follow the pane's audible clock while it is plausible, even across a seek
// or a buffer-size jump that exceeds the old +/-400 ms window. Return -1 when
// no usable audio clock arrives before the timeout, so the main stream can be
// restored. 1 = video clock resynchronized, 0 = keep waiting.
static inline int plz_pane_audio_sync(int64_t heard, uint64_t video_clock_ns,
                                      uint64_t now_ns, uint64_t started_ns,
                                      uint64_t *new_clock, uint64_t *new_started) {
    if (heard < 0) return now_ns > started_ns + PLZ_AUDIO_SYNC_TIMEOUT_NS ? -1 : 0;
    int64_t drift = heard - (int64_t)video_clock_ns;
    if (drift >= -PLZ_AUDIO_SYNC_LIMIT_NS && drift <= PLZ_AUDIO_SYNC_LIMIT_NS) {
        *new_clock = (uint64_t)heard;
        *new_started = now_ns;
        return 1;
    }
    return now_ns > started_ns + PLZ_AUDIO_SYNC_TIMEOUT_NS ? -1 : 0;
}
