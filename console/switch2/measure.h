// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Included once after the player and pane definitions in extras.c. The
// simulated presenter uses the identical sampling and route decisions.
#include "soak.h"
#include "native_hdr.h"

PlzSoak plzSoak;
void plzMeasure(Player *p,uint64_t now,unsigned seeks,bool converted,bool neural) {
    PlzSample sample={0};
    sample.at=(int64_t)(now/1000000);
    bool grid=panes[0].v||panes[1].v||panes[2].v;
    if(grid)plz_begin_grid(&plzSoak);
    if(!p||converted||playerPaused(p)||focus>=0)goto record;
    if(grid&&(!panes[0].started||!panes[1].started||!panes[2].started))goto record;
    if(plzSoak.prev.kind && sample.at-plzSoak.prev.at<5000)return;
    int w,h;double aspect;
    playerSize(p,&w,&h,&aspect);
    if(!plz_uhd(w,h))goto record;
    VideoStats s=playerStats(p);
    sample.timing[0]=s.timing;
    sample.frames[0]=s.shown;sample.fel=s.fel;sample.midpoints=s.midpoints;
    sample.position[0]=playerPosition(p)/1000000;
    sample.faults=s.dropped+s.budget_misses+seeks+playerRebuffers(p);
    if(grid) {
        for(int i=0;i<3;i++) {
            videoSize(panes[i].v,&w,&h,&aspect);
            if(!plz_uhd(w,h))goto record;
            VideoStats tile=videoStats(panes[i].v);
            sample.timing[i+1]=tile.timing;
            sample.frames[i+1]=tile.shown;
            sample.position[i+1]=(int64_t)(panes[i].clock/1000000);
            sample.faults+=tile.dropped+tile.budget_misses;
        }
        sample.kind=PLZ_GRID;
        plzHdrGridSample();
    } else if(s.fel)sample.kind=PLZ_FEL;
    else if(neural&&s.midpoints)sample.kind=PLZ_NEURAL;
    else if(!neural && s.shown && s.hevc_hw+s.hevc_sw==s.shown)sample.kind=PLZ_HEVC;
record:
    plz_observe(&plzSoak,&sample);
}
