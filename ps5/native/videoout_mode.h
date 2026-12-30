// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

// libSceVideoOut on Prospero. See QUALIFICATION.md for measured ABI sources.
// These are tokens returned by GetCurrentOutputMode_, not ConfigureOutput modes.
typedef struct {
    uint32_t size;
    uint8_t encoding, range, colorimetry, depth;
    uint64_t refresh, resolution, reserved;
} plz_output_mode;

enum {
    PLZ_VO_ABSENT=1,
    PLZ_VO_LAYOUT=2,
    PLZ_VO_NO_PORT=3,
    PLZ_VO_CAPABILITY_BT2020_PQ=0x80
};
typedef struct {
    plz_output_mode mode;
    uint64_t capabilities, outputRefresh, portRefresh, flags;
    uint32_t dynamicRange, width, height;
    int32_t modeRc, capsRc, outputRc, portRc;
} plz_output_sample;
typedef struct {
    plz_output_sample before, after;
    uint64_t token, marker;
} plz_probe_link;
typedef struct {
    plz_output_sample active, settled;
    plz_probe_link probe;
    unsigned requestedRefresh, flips;
    int32_t configureRc;
    int requested;
} plz_link_report;

static inline unsigned plz_refresh_millihz(uint64_t token){
    switch(token){
    case 1:return 23976;
    case 2:return 50000;
    case 3:return 59940;
    case 4:return 24000;
    case 6:return 29970;
    case 13:return 119880;
    default:return 0;
    }
}

// Use only timings for which the main bus and the player's own port agree.
// A resolution query alone can describe a scaled framebuffer. Neither a
// 1080i raster nor a VRR/120 Hz output is an eligible 1080p60/2160p60 link.
static inline unsigned plz_output_vic(const plz_output_sample *s){
    if(s->modeRc || s->portRc || s->outputRc || s->mode.size!=sizeof(s->mode) ||
       s->portRefresh!=s->mode.refresh ||
       (s->outputRefresh && s->outputRefresh!=s->mode.refresh))return 0;
    int uhd=s->mode.resolution==12 && s->width==3840 && s->height==2160;
    if(!uhd && !(s->mode.resolution==11 && s->width==1920 && s->height==1080))return 0;
    switch(s->mode.refresh){
    case 1:case 4:return uhd?93:32;
    case 2:return uhd?96:31;
    case 3:return uhd?97:16;
    case 6:return uhd?95:34;
    default:return 0;
    }
}

static inline int plz_same_timing(const plz_output_sample *a,const plz_output_sample *b){
    unsigned vic=plz_output_vic(a);
    return vic && vic==plz_output_vic(b) && a->mode.refresh==b->mode.refresh &&
           a->mode.encoding==b->mode.encoding && a->mode.depth==b->mode.depth &&
           a->mode.range==b->mode.range && a->mode.colorimetry==b->mode.colorimetry &&
           a->dynamicRange==b->dynamicRange && a->flags==b->flags;
}

#ifdef __cplusplus
extern "C" {
#endif
plz_link_report pleazyng_videoout_link(void);
#ifdef __cplusplus
}
#endif
