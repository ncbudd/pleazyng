// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

enum { PLZ_PIXEL_QUALITY=5 };

// Shared by the C decoder and C++ diagnostics. All times are microseconds.
typedef struct {
    int width,height,quality;
    int64_t latest,interval,frames,late,maximum,total,budget,aborted;
    int graph_width,graph_height;
    int64_t skipped;
    int64_t gpu_applied,cpu_applied,unavailable;
    int64_t pixel_recovery,pixel_recovery_late;
} plz_anvil_stats;

// One foreground decoder, sampled once per original picture. Generated
// midpoints, pane decoders and queued copies never advance the source clock.
typedef struct {
    int width,height;
    int64_t first,last,first_pts,last_pts,frames,fel,midpoints,corrections,breaks,longest;
} plz_source_stats;

static inline void plz_source_tick(plz_source_stats *s,int w,int h,int64_t pts,
                                   int64_t now,int fel,int midpoint,int correction){
    if(!s->frames){
        s->width=w;s->height=h;s->first=now;s->first_pts=pts;
    }else{
        int64_t gap=now-s->last;
        if(gap>s->longest)s->longest=gap;
        if(w!=s->width || h!=s->height || gap<0 || gap>250000 ||
           pts<=s->last_pts || (uint64_t)pts-(uint64_t)s->last_pts>250000)++s->breaks;
    }
    if(pts==INT64_MIN)++s->breaks;
    s->last=now;s->last_pts=pts;
    ++s->frames;s->fel+=!!fel;s->midpoints+=!!midpoint;s->corrections+=!!correction;
}
