// SPDX-License-Identifier: GPL-3.0-or-later
// Five-second playback samples. Never infer HDMI signaling or scanout from
// decoder throughput. System-only Xbox panes expose timeline progress only.
#pragma once
#include "picture_timing.h"
#include <stdio.h>
#include <string.h>

enum { PLZ_FEL=1, PLZ_NEURAL, PLZ_GRID, PLZ_HEVC, PLZ_GRID_CLOCK, PLZ_DV_CLOCK };
typedef struct {
    int64_t at, position[4];
    PlzPictureTiming timing[4];
    unsigned frames[4], faults, fel, midpoints, kind;
} PlzSample;
typedef struct {
    PlzSample prev, base;
    unsigned pictures[4], stalls[4], gridStarted;
    int64_t best[PLZ_DV_CLOCK+1], observed, session;
    unsigned intervals, breaks, minMilliFps, maxMilliFps;
} PlzSoak;

static inline int plz_uhd(unsigned w,unsigned h) {return w==3840 && h==2160;}

// The primary pane can play alone while the user assembles the grid.
// Start the common timing window once. Removing and re-adding a pane
// must never erase an interruption in an existing grid measurement.
static inline void plz_begin_grid(PlzSoak *s) {
    if(s->gridStarted)return;
    int64_t session=s->session;
    memset(s,0,sizeof(*s));
    s->session=session;
    s->gridStarted=1;
}

static inline void plz_observe(PlzSoak *s,const PlzSample *p) {
    PlzSample *last=&s->prev;
    if(!p->kind || p->kind>PLZ_DV_CLOCK) {
        if(last->kind)++s->breaks;
        memset(last,0,sizeof(*last));
        return;
    }
    if(last->kind && last->kind!=p->kind)++s->breaks;
    if(last->kind!=p->kind) {s->base=*last=*p;return;}
    int64_t dt=p->at-last->at;
    if(dt>=0 && dt<5000)return;
    int valid=dt>=5000 && dt<=6500 && p->faults==last->faults;
    int64_t span=p->at-s->base.at;
    int grid=p->kind==PLZ_GRID || p->kind==PLZ_GRID_CLOCK;
    for(int i=0;i<(grid?4:1);i++) {
        int64_t offset=p->position[i]-last->position[i]-dt;
        int64_t drift=p->position[i]-s->base.position[i]-span;
        if(offset < -250 || offset > 250 || drift < -500-span/200 || drift > 500+span/200)valid=0;
        if(p->kind<=PLZ_HEVC) {
            int64_t frames=(int64_t)p->frames[i]-last->frames[i];
            const PlzPictureTiming *a=&last->timing[i], *b=&p->timing[i];
            if(a->pictures!=last->frames[i] || b->pictures!=p->frames[i] ||
               b->pictures<a->pictures || b->stalls<a->stalls)valid=0;
            else {
                s->pictures[i]+=b->pictures-a->pictures;
                s->stalls[i]+=b->stalls-a->stalls;
                if(b->stalls!=a->stalls)valid=0;
            }
            if(dt<5000 || dt>6500 || frames*1000<19*dt || frames*1000>61*dt)valid=0;
            else {
                // Preserve the extremes across every counted pane. An early
                // burst must not hide a later slowdown in a session total.
                unsigned rate=(unsigned)((frames*1000000+dt/2)/dt);
                if(!s->minMilliFps || rate<s->minMilliFps)s->minMilliFps=rate;
                if(rate>s->maxMilliFps)s->maxMilliFps=rate;
            }
            if(p->kind==PLZ_FEL && (int64_t)p->fel-last->fel!=frames)valid=0;
            if(p->kind==PLZ_NEURAL) {
                int64_t mid=(int64_t)p->midpoints-last->midpoints;
                if(mid*100<frames*95 || mid>frames+1)valid=0;
            }
        }
    }
    if(dt>0 && dt<=6500){s->observed+=dt;++s->intervals;}
    if(!valid){++s->breaks;s->base=*p;}
    else if(span>s->best[p->kind])s->best[p->kind]=span;
    *last=*p;
}

static inline int plz_soak_json(const PlzSoak *s,char *dst,size_t len,int xbox,int failed) {
    int n=snprintf(dst,len,
        "{\"schema\":1,\"platform\":\"%s\",\"session\":%lld,\"error\":%d,\"intervals\":%u,\"breaks\":%u,"
        "\"minMilliFps\":%u,\"maxMilliFps\":%u,"
        "\"observedMs\":%lld,\"fel4kMs\":%lld,\"neural4kMs\":%lld,\"grid4kMs\":%lld,"
        "\"hevc4kMs\":%lld,\"sampledPictures\":[%u,%u,%u,%u],\"pictureStalls\":[%u,%u,%u,%u],"
        "\"gridClock4kMs\":%lld,\"dvClock4kMs\":%lld}\n",
        xbox?"xbox":"switch2",(long long)s->session,!!failed,s->intervals,s->breaks,
        s->minMilliFps,s->maxMilliFps,(long long)s->observed,
        (long long)s->best[PLZ_FEL],(long long)s->best[PLZ_NEURAL],(long long)s->best[PLZ_GRID],
        (long long)s->best[PLZ_HEVC],s->pictures[0],s->pictures[1],s->pictures[2],s->pictures[3],
        s->stalls[0],s->stalls[1],s->stalls[2],s->stalls[3],
        (long long)s->best[PLZ_GRID_CLOCK],(long long)s->best[PLZ_DV_CLOCK]);
    return n>0 && (size_t)n<len;
}
