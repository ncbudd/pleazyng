// SPDX-License-Identifier: GPL-3.0-or-later
#include <stdio.h>

typedef struct {unsigned decoded,shown,dropped,fel,rpu,midpoints,budget_misses;} VideoStats;
typedef struct {int w,h;VideoStats stats;} Player;
static struct {Player *v;} panes[3];
static void playerSize(Player *p,int *w,int *h,double *aspect) {
    *w=p->w;*h=p->h;*aspect=(double)*w / *h;
}
static VideoStats playerStats(Player *p){return p->stats;}
#define videoSize playerSize
#define videoStats playerStats
#include "../switch2/grid_stats.h"
int main(void) {
    Player mainVideo={3840,2160,{90,90,0,89,1,0,0}};
    Player side={1920,1080,{104,100,4,0,0,99,2}};
    panes[2].v=&side;
    plzWriteGrid(stdout,2,&mainVideo,12345);
}
