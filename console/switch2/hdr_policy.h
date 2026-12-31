// SPDX-License-Identifier: GPL-3.0-or-later
// Shared PQ/tone-mapping and RGB10A2 packing math for Switch 2 native HDR.
// Pure C so the host checks and the player shaders use the same constants.
#pragma once
#include <math.h>
#include <stdint.h>

// A failed EGL swap need not generate a VI2 refusal. Tolerate a single
// transient miss, then retire the HDR surface at the next render boundary.
static inline int plz_hdr_swap_failed(unsigned *streak, int success) {
    if (success) *streak = 0;
    else if (*streak < 2) ++*streak;
    return *streak >= 2;
}

#define PLZ_HDR_M1 0.1593017578125f
#define PLZ_HDR_M2 78.84375f
#define PLZ_HDR_C1 0.8359375f
#define PLZ_HDR_C2 18.8515625f
#define PLZ_HDR_C3 18.6875f
#define PLZ_HDR_SDR_WHITE 203.0f

static inline float plz_hdr_clamp(float v, float lo, float hi) {
    return v < lo ? lo : v > hi ? hi : v;
}

static inline float plz_hdr_nits_to_pq(float nits) {
    float l = powf(plz_hdr_clamp(nits / 10000.0f, 0.0f, 1.0f), PLZ_HDR_M1);
    return powf((PLZ_HDR_C1 + PLZ_HDR_C2 * l) / (1.0f + PLZ_HDR_C3 * l), PLZ_HDR_M2);
}

static inline float plz_hdr_pq_to_nits(float pq) {
    float p = powf(plz_hdr_clamp(pq, 0.0f, 1.0f), 1.0f / PLZ_HDR_M2);
    float q = (p - PLZ_HDR_C1) / (PLZ_HDR_C2 - PLZ_HDR_C3 * p);
    return 10000.0f * powf(q > 0.0f ? q : 0.0f, 1.0f / PLZ_HDR_M1);
}

// BT.2390-style spline from the source peak to the display peak, matching
// hdr.c's SDR curve. curve = { source PQ, target peak as a fraction of it, knee }.
static inline void plz_hdr_tone_curve(float source_peak, float display_peak, float curve[3]) {
    source_peak = plz_hdr_clamp(source_peak, PLZ_HDR_SDR_WHITE, 10000.0f);
    if (!(display_peak > 0.0f))
        display_peak = source_peak;
    display_peak = plz_hdr_clamp(display_peak, PLZ_HDR_SDR_WHITE, source_peak);
    float source_pq = plz_hdr_nits_to_pq(source_peak);
    float max_lum = plz_hdr_clamp(plz_hdr_nits_to_pq(display_peak) / source_pq, 0.0f, 1.0f);
    curve[0] = source_pq;
    curve[1] = max_lum;
    curve[2] = 1.5f * max_lum - 0.5f;
}

// Packs PQ-encoded 10-bit R, G and B into the little-endian RGB10A2 word
// scanned out for GSV pixel_format 4: R bits 0-9, G bits 10-19, B bits 20-29,
// alpha bits 30-31 (always 3). The EGL surface presents these bytes as RGBA8.
static inline uint32_t plz_hdr_pack_rgb10(float r, float g, float b) {
    uint32_t nr = (uint32_t)(plz_hdr_clamp(r, 0.0f, 1.0f) * 1023.0f + 0.5f);
    uint32_t ng = (uint32_t)(plz_hdr_clamp(g, 0.0f, 1.0f) * 1023.0f + 0.5f);
    uint32_t nb = (uint32_t)(plz_hdr_clamp(b, 0.0f, 1.0f) * 1023.0f + 0.5f);
    return (nr & 0x3ffu) | ((ng & 0x3ffu) << 10) | ((nb & 0x3ffu) << 20) | 0xc0000000u;
}

