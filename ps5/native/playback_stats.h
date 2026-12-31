// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

enum { PLZ_PIXEL_QUALITY=5, PLZ_ANVIL_COMPACT_QUALITY=6 };

// Shared by the C decoder and C++ diagnostics. All times are microseconds.
typedef struct {
    int width,height,quality;
    int64_t latest,interval,frames,late,maximum,total,budget,aborted;
    int graph_width,graph_height;
    int64_t skipped;
    int64_t gpu_applied,cpu_applied,unavailable;
    int64_t pixel_recovery,pixel_recovery_late;
} plz_anvil_stats;

// Count delivered picture intervals in successive wall-clock windows.
// A slow interval followed by a burst can otherwise pass a whole-run mean.
typedef struct {
    int64_t start_ms;
    uint64_t first_frame;
    unsigned min_milli_fps,max_milli_fps,windows;
} plz_cadence;

static inline void plz_cadence_tick(plz_cadence *c,int64_t now_ms,uint64_t count){
    if(c->first_frame){
        if(now_ms<c->start_ms || count<c->first_frame)return;
        uint64_t elapsed=(uint64_t)now_ms-(uint64_t)c->start_ms;
        if(elapsed<5000)return;
        unsigned rate=(unsigned)(((count-c->first_frame)*1000000+elapsed/2)/elapsed);
        if(!c->windows || rate<c->min_milli_fps)c->min_milli_fps=rate;
        if(rate>c->max_milli_fps)c->max_milli_fps=rate;
        ++c->windows;
    }
    c->start_ms=now_ms;c->first_frame=count;
}

// One foreground decoder, sampled once per original picture. Generated
// midpoints, pane decoders and queued copies never advance the source clock.
typedef struct {
    int width,height;
    int64_t first,last,first_pts,last_pts,frames,fel,midpoints,corrections,breaks,longest;
    plz_cadence cadence;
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
    plz_cadence_tick(&s->cadence,now/1000,s->frames);
}
