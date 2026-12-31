// SPDX-License-Identifier: GPL-3.0-or-later
// Host check for the shared Switch 2 HDR curve and RGB10A2 packing math.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include "hdr_policy.h"

static int near(float a, float b, float eps) { return fabsf(a - b) <= eps; }

int main(void) {
    unsigned streak = 0;
    if (plz_hdr_swap_failed(&streak, 0) || plz_hdr_swap_failed(&streak, 1) ||
        plz_hdr_swap_failed(&streak, 0) || !plz_hdr_swap_failed(&streak, 0) ||
        !plz_hdr_swap_failed(&streak, 0) || plz_hdr_swap_failed(&streak, 1)) return 20;
    for (int i=0;i<=1023;++i) {
        float pq = i / 1023.0f;
        float roundtrip = plz_hdr_nits_to_pq(plz_hdr_pq_to_nits(pq));
        uint32_t word = plz_hdr_pack_rgb10(roundtrip, 1.0f-pq, pq);
        if ((word & 1023u) != (unsigned)i || ((word >> 10) & 1023u) != 1023u-i ||
            ((word >> 20) & 1023u) != (unsigned)i || word >> 30 != 3u) return 21;
    }
    if (!near(plz_hdr_nits_to_pq(10000.0f), 1.0f, 1e-6f)) return 1;
    if (!near(plz_hdr_nits_to_pq(0.0f), 0.0f, 1e-6f)) return 1;
    if (!near(plz_hdr_pq_to_nits(plz_hdr_nits_to_pq(203.0f)), 203.0f, 0.05f)) return 2;
    if (!near(plz_hdr_pq_to_nits(plz_hdr_nits_to_pq(1000.0f)), 1000.0f, 0.5f)) return 3;

    float c[3];
    plz_hdr_tone_curve(1000.0f, 2000.0f, c);
    if (!near(c[0], plz_hdr_nits_to_pq(1000.0f), 1e-6f) || !near(c[1], 1.0f, 1e-6f) ||
        !near(c[2], 1.0f, 1e-6f)) return 4;
    plz_hdr_tone_curve(1000.0f, 500.0f, c);
    if (!near(c[0], plz_hdr_nits_to_pq(1000.0f), 1e-6f) || c[1] <= 0.0f || c[1] >= 1.0f) return 5;

    // RGB10A2 little-endian word: R low 10, G next 10, B high 10, alpha 3.
    uint32_t p = plz_hdr_pack_rgb10(1.0f, 512.0f / 1023.0f, 1.0f / 1023.0f);
    if ((p & 0x3ffu) != 1023u) return 6;
    if (((p >> 10) & 0x3ffu) != 512u) return 7;
    if (((p >> 20) & 0x3ffu) != 1u) return 8;
    if ((p >> 30) != 3u) return 9;
    uint32_t q = plz_hdr_pack_rgb10(0.0f, 0.0f, 1.0f / 1023.0f);
    if (q != 0xc0100000u) return 10;
    puts("HDR policy checks passed");
    return 0;
}
