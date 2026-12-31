// SPDX-License-Identifier: GPL-3.0-or-later
#include <stdio.h>

typedef struct {unsigned decoded,shown,dropped,fel,rpu,midpoints,budget_misses,
    hevc_hw,hevc_sw,ten_bit,base_ten_bit,native_hdr,hdr_fallbacks,tone_mapped,unmapped_ten_bit;} VideoStats;
unsigned plzHdrSwaps(void){return 215;}
unsigned plzHdrSwapFailures(void){return 0;}
typedef struct {int w,h;VideoStats stats;} Player;
static struct {Player *v;} panes[3];
static void playerSize(Player *p,int *w,int *h,double *aspect) {
    *w=p->w;*h=p->h;*aspect=(double)*w / *h;
}
static VideoStats playerStats(Player *p){return p->stats;}
#define videoSize playerSize
#define videoStats playerStats
#include "../switch2/grid_stats.h"
void plzHdrGridSample(void) {}
PlzHdrGridStats plzHdrGridStats(void) { return (PlzHdrGridStats){120,42}; }
int main(void) {
    Player mainVideo={3840,2160,{90,90,0,89,1,0,0,0,90,90,0,89,0,1,0}};
    Player side={1920,1080,{104,100,4,0,0,99,2,100,0,0,100,97,1,2,1}};
    panes[2].v=&side;
    plzWriteGrid(stdout,2,&mainVideo,12345);
}
