// SPDX-License-Identifier: GPL-3.0-or-later
#include "video_budget.h"
#include "pane_audio.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    PlzVideoBudget b = {0, 100};
    assert(plz_budget_take(&b, 60) && b.used == 60);
    assert(!plz_budget_take(&b, 41) && b.used == 60);
    assert(plz_budget_take(&b, 40) && b.used == 100);
    plz_budget_give(&b, 70);
    assert(b.used == 30);
    assert(plz_video_estimate(3840, 2160, 0) > plz_video_estimate(3840, 2160, 1));
    assert(plz_video_estimate(1920, 1080, 1) > 0);
    assert(plz_video_estimate(0, 2160, 1) == 0);
    // Four UHD panes plus a main UHD stream fit, while an impossible request does not.
    PlzVideoBudget device = {0, PLZ_VIDEO_BUDGET};
    assert(plz_budget_take(&device, plz_video_estimate(3840, 2160, 0)));
    for (int i = 0; i < 3; ++i)
        assert(plz_budget_take(&device, plz_video_estimate(3840, 2160, 1)));
    assert(!plz_budget_take(&device, UINT64_C(1) << 40));
    uint64_t clock = 0, start = 0;
    assert(plz_pane_audio_sync(-1, 1000, 100, 0, &clock, &start) == 0);
    assert(plz_pane_audio_sync(1000000000, 500000000, 2000, 100, &clock, &start) == 1);
    assert(clock == 1000000000 && start == 2000);
    assert(plz_pane_audio_sync(500000000, 1000000000, 2000, 100, &clock, &start) == 1);
    assert(clock == 500000000);
    assert(plz_pane_audio_sync(5000000000000LL, 1000, 3000, 100, &clock, &start) == 0);
    assert(plz_pane_audio_sync(5000000000000LL, 1000, 100 + PLZ_AUDIO_SYNC_TIMEOUT_NS + 1, 100, &clock, &start) == -1);
    puts("Video budget admission and pane audio synchronization passed");
    return 0;
}
