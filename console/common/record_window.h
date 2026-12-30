// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

// One local, in-memory timer. Use absolute seconds across waits so a late
// wakeup can only shorten the requested recording, never move it later.
typedef struct {
    int64_t armed, start, end;
} PlzRecordWindow;

static inline int plz_delay_minutes(const char *text, unsigned *out) {
    if (!text || !*text) return 0;
    unsigned value = 0;
    for (unsigned i = 0; text[i]; ++i) {
        if (i >= 4 || text[i] < '0' || text[i] > '9') return 0;
        value = value * 10 + (unsigned)(text[i] - '0');
    }
    if (value > 1440) return 0;
    *out = value;
    return 1;
}

static inline int plz_record_plan(PlzRecordWindow *w, int64_t now, unsigned delay, unsigned duration) {
    if (delay > 86400 || !duration || duration > 14400 || now < 0 ||
        now > INT64_MAX - delay - duration) return 0;
    w->armed = now;
    w->start = now + delay;
    w->end = w->start + duration;
    return 1;
}

// Negative = countdown, positive = capture budget, zero = expired or invalid.
static inline int plz_record_phase(const PlzRecordWindow *w, int64_t now) {
    if (now < w->armed || now >= w->end) return 0;
    return (int)(now < w->start ? now - w->start : w->end - now);
}
