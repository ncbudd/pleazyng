// SPDX-License-Identifier: GPL-3.0-or-later
#include "motion_pacing.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const int64_t fps = 41666667;
    // Centres of a 24 fps interval are split only with enough room before next.
    assert(plz_motion_window(0, fps, fps/2) == fps - fps/2);
    assert(plz_motion_window(0, fps, fps/2 - 1) == fps - fps/2 + 1);
    assert(plz_motion_window(0, fps, fps/2 - 8333334) == 0);
    assert(plz_motion_window(0, fps, fps/2 - 8333333) == fps - fps/2 + 8333333);
    assert(plz_motion_window(INT64_MIN, INT64_MAX, 0) == 0);
    assert(plz_motion_window(INT64_MAX, INT64_MIN, 0) == 0);
    assert(plz_motion_window(INT64_MAX-fps, INT64_MAX, INT64_MAX-16000000) == 16000000);
    // A presenter sampling slightly before the ideal time must still have
    // one opportunity at 30 fps, even with a fractional source rate.
    for (int rate = 24; rate <= 30; ++rate) {
        int64_t period = 1001000000LL / rate;
        for (int jitter = -1000000; jitter <= 1000000; jitter += 100000) {
            int64_t tick = 1000000000LL / 60 + jitter;
            assert(plz_motion_window(0, period, tick) == period - tick);
        }
    }
    assert(plz_motion_window(0, fps, fps - 4999999) == 0);
    assert(plz_motion_window(0, 29999999, 20000000) == 0);
    assert(plz_motion_window(0, 52000001, 30000000) == 0);
    PlzMotionPacer p = {0};
    assert(!plz_motion_complete(&p, 20000000, 19000000)); // 19+2 >= 20 misses
    assert(p.backoff == 4 && p.misses == 1);
    for (int i = 0; i < 4; ++i) plz_motion_frame(&p);
    assert(p.backoff == 0);
    assert(!plz_motion_complete(&p, 20000000, 18000000));
    assert(p.backoff == 8 && p.misses == 2);
    for (unsigned expected = 16; expected <= 64; expected *= 2) {
        assert(!plz_motion_complete(&p, 20000000, 19000000));
        assert(p.backoff == expected);
    }
    assert(!plz_motion_complete(&p, 20000000, 19000000) && p.backoff == 120);
    assert(!plz_motion_complete(&p, 20000000, 19000000) && p.backoff == 120);
    assert(plz_motion_complete(&p, 20000000, 10000000));
    assert(p.backoff == 0 && p.misses == 0);
    plz_motion_complete(&p, 20000000, 19000000);
    plz_motion_reset(&p);
    assert(p.backoff == 0 && p.misses == 0);
    assert(!plz_motion_complete(&p, 20000000, INT64_MAX));
    assert(!plz_motion_complete(&p, 20000000, -1));
    puts("Motion frame pacing windows, exponential backoff and recovery passed");
    return 0;
}
