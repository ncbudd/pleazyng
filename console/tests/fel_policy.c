// SPDX-License-Identifier: GPL-3.0-or-later
#include "fel_policy.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const int64_t fps = 41666667, pts = 1000000000, noclk = INT64_MIN;
    PlzFelPacer p = {0};
    assert(plz_fel_decide(&p, 7, noclk, pts, fps, noclk) == PLZ_FEL_PROCESS);
    assert(plz_fel_decide(&p, 7, pts, pts, fps, noclk) == PLZ_FEL_PROCESS);
    assert(plz_fel_decide(&p, 7, pts + fps, pts, fps, noclk) == PLZ_FEL_PROCESS);
    assert(plz_fel_decide(&p, 7, pts + fps + 1, pts, fps, noclk) == PLZ_FEL_SKIP);
    assert(p.skipped == 1);
    // Profile 5 is always mapped even when far behind, and clears skip state.
    assert(plz_fel_decide(&p, 5, pts + 10*fps, pts, fps, noclk) == PLZ_FEL_PROCESS);
    assert(p.skipped == 0);
    // A late frame lowers the path; an on-time frame restores it without a seek.
    assert(plz_fel_decide(&p, 8, pts + fps + 1, pts, fps, noclk) == PLZ_FEL_SKIP);
    assert(plz_fel_decide(&p, 8, pts + fps, pts, fps, noclk) == PLZ_FEL_PROCESS);
    assert(p.skipped == 0);
    // Sustained lateness eventually suspends the enhancement decoder.
    for (unsigned i = 1; i < 16; ++i)
        assert(plz_fel_decide(&p, 7, pts + 2*fps, pts, fps, noclk) == PLZ_FEL_SKIP);
    assert(plz_fel_decide(&p, 7, pts + 2*fps, pts, fps, noclk) == PLZ_FEL_SUSPEND);
    assert(plz_fel_decide(&p, 7, pts, pts, fps, noclk) == PLZ_FEL_SUSPEND);
    // Exercise 30 minutes of 24 fps timestamps with repeated overloads.
    for (int i = 0; i < 43200; ++i) {
        int64_t t = pts + i*fps;
        int phase = i % 240;
        if (phase == 0) {
            for (int j = 0; j < 16; ++j)
                plz_fel_decide(&p, 7, t + 2*fps, t, fps, noclk);
            assert(p.suspended);
        }
        plz_fel_observe_base(&p, phase == 20 ? noclk : t, t, noclk);
        assert(plz_fel_resume(&p, phase % 12 == 0) == (phase == 48));
        assert(p.suspended == (phase < 48));
        if (!p.suspended) assert(plz_fel_decide(&p, 7, t, t, fps, noclk) == PLZ_FEL_PROCESS);
    }
    assert(plz_fel_decide(&p, 7, INT64_MAX, INT64_MIN+1, fps, noclk) == PLZ_FEL_SKIP);
    for (int j=0; j<15; ++j) plz_fel_decide(&p,7,pts+2*fps,pts,fps,noclk);
    assert(p.suspended);
    // A seek re-arms the enhanced path.
    plz_fel_pacer_reset(&p);
    assert(plz_fel_decide(&p, 7, pts, pts, fps, noclk) == PLZ_FEL_PROCESS);
    puts("FEL frame pacing preserves Profile 5, skips late frames, recovers and re-arms on seek");
    return 0;
}
