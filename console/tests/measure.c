// SPDX-License-Identifier: GPL-3.0-or-later
// Simulate source pictures and the render clock without sleeping. Pass
// the actual Switch 2 timing and grid exports to the hardware kit.
#include <assert.h>
#include <stdbool.h>
#include "soak.h"

typedef struct {
    PlzPictureTiming timing;
    unsigned decoded, shown, dropped, fel, rpu, midpoints, budget_misses;
    unsigned hevc_hw, hevc_sw, ten_bit, base_ten_bit, native_hdr, hdr_fallbacks, tone_mapped, unmapped_ten_bit;
} VideoStats;
typedef struct { VideoStats stats; uint64_t ns; } Player;
static struct { Player *v; bool started; uint64_t clock; } panes[3];
static int focus=-1;
static void playerSize(Player *p,int *w,int *h,double *aspect) {
    assert(p); *w=3840; *h=2160; *aspect=16./9;
}
static VideoStats playerStats(Player *p){return p->stats;}
#define playerPaused(p) false
#define playerPosition(p) ((p)->ns)
#define playerRebuffers(p) 0
#define videoSize playerSize
#define videoStats playerStats
unsigned plzHdrSwaps(void){return 0;}
unsigned plzHdrSwapFailures(void){return 0;}
#include "../switch2/grid_stats.h"
void plzHdrGridSample(void) {}
PlzHdrGridStats plzHdrGridStats(void) { return (PlzHdrGridStats){0}; }
#include "../switch2/measure.h"

static void run(bool grid, bool stall) {
    Player players[4]={0};
    memset(panes,0,sizeof panes);
    memset(&plzSoak,0,sizeof plzSoak);
    plzSoak.session=12345;
    for(int frame=0;frame<=43200+240;frame++){
        uint64_t us=(uint64_t)frame*1000000/24;
        if(grid && frame==240){
            assert(plzSoak.best[PLZ_HEVC]==5000);
            for(int j=0;j<3;j++){
                panes[j].v=&players[j+1];
                panes[j].started=true;
            }
        }
        for(int j=0;j<(panes[0].v?4:1);j++){
            VideoStats *s=&players[j].stats;
            players[j].ns=us*1000;
            if(j)panes[j-1].clock=us*1000;
            // Catch up after a half-second pause inside one five-second
            // interval. Endpoint counts, positions and average FPS agree.
            int paused=stall && j==2 && frame>=6020 && frame<6032;
            if(!paused){
                int due=stall && j==2 && frame==6032?13:1;
                while(due--){
                    ++s->shown; ++s->decoded; ++s->hevc_hw;
                    plz_picture_at(&s->timing,us);
                }
            }
        }
        plzMeasure(players,us*1000,0,false,false);
    }
    char report[1024];
    assert(plzSoak.session==12345 && plzSoak.breaks==(unsigned)stall);
    assert(plzSoak.observed==(grid?1800000:1810000));
    assert(plzSoak.stalls[2]==(unsigned)stall);
    assert(plz_soak_json(&plzSoak,report,sizeof report,0,0));
    fputs(report,stdout);
    if(grid)plzWriteGrid(stdout,-1,players,plzSoak.session);
    if(stall){
        plzMeasure(players,1811000000000ULL,1,false,false);
        assert(plzSoak.breaks==1);
    }
}

int main(void){
    run(false,false);
    run(true,false);
    run(true,true);
}
