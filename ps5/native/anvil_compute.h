// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "playback_stats.h"
#include <stddef.h>
#include <stdint.h>

// SESSION_READY_LATE is a prepare-only result. No input was borrowed or
// work submitted, but the requested session is cached for the next pair.
enum {PLZ_REFINE_UNAVAILABLE,PLZ_REFINE_APPLIED,PLZ_REFINE_DEADLINE,PLZ_REFINE_SESSION_READY_LATE};

// Bound to a decoder while motion smoothing is enabled. Input and output are
// either reusable host spans or borrowed arena ranges until end_frame.
// An outstanding fence prevents the next borrower from touching the arena.
// The clock and deadline use the same monotonic microseconds as the decoder.
// The first convolution can consume aligned fixed-point 4:2:0 pairs. These
// values also occupy the input format bits of the first dispatch.
enum { PLZ_PAIR_RGB=0, PLZ_PAIR_601=16, PLZ_PAIR_709=32 };
// The final projection may return one signed byte per Y/U/V sample.
// A scaled correction is in [-64,64]. -128 marks an invalid prediction.
enum { PLZ_DELTA=64, PLZ_FULL=128, PLZ_TEN=256 };
typedef struct plz_compute {
    int quality,width,height;
    float *input,*output;
    size_t input_bytes,output_bytes;
    void *context;
    int (*run)(struct plz_compute *,int64_t deadline,int64_t (*now)(void));
    void *owner;
    int (*prepare)(struct plz_compute *,int quality,int width,int height,
                   int64_t deadline,int64_t (*now)(void));
    void (*release)(struct plz_compute *);
    void (*end_frame)(struct plz_compute *);
    int accepts_yuv, pair_format;
    int accepts_delta, delta_flags;
} plz_compute;

// input_bytes is always the capacity of the ordinary RGB fallback.
static inline size_t plz_input_span(size_t capacity,int format){
    return format==PLZ_PAIR_RGB?capacity:capacity/24*((format&PLZ_TEN)?7:6);
}

static inline size_t plz_pair_bytes(const plz_compute *c){
    return plz_input_span(c->input_bytes,c->pair_format);
}

static inline size_t plz_result_bytes(const plz_compute *c){
    return (c->delta_flags&PLZ_DELTA)?c->output_bytes/8:c->output_bytes;
}

// These bind a per-decoder span to the process-owned PS5 compute runtime.
// Binding is lazy: a missing or unsupported runtime leaves CPU ANVIL active.
#ifdef __cplusplus
extern "C" {
#endif
int plz_agc_compute_attach(plz_compute *compute);
void plz_agc_compute_detach(plz_compute *compute);
#ifdef __cplusplus
}
#endif

// Each output row holds even R/G/B spans followed by odd R/G/B spans.
// A SIMD load then covers one sample from each adjacent 2x2 chroma block.
static inline size_t plz_rgb_index(int width,int x,int y,int channel){
    return ((size_t)y*6+(x&1)*3+channel)*(width/2)+x/2;
}

static inline int plz_compute_matches(const plz_compute *c,int quality,int w,int h){
    return c && c->run && c->quality==quality && c->width==w && c->height==h &&
           w>=16 && h>=16 && w<=4096 && h<=2160 && !((w|h)&15) &&
           c->input && c->output && c->input!=c->output &&
           c->input_bytes==(size_t)w*h*6*sizeof(float) &&
           c->output_bytes==(size_t)w*h*3*sizeof(float);
}
