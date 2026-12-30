// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/playback_stats.h"
#include <assert.h>

int main(void){
    plz_source_stats source={0};
    for(int64_t i=0;i<=43200;i++){
        int64_t pts=i*1000000/24;
        plz_source_tick(&source,3840,2160,pts,pts+10000,1,i>0,i>0);
    }
    assert(source.frames==43201 && source.fel==43201 && source.corrections==43200);
    assert(source.midpoints==43200 && source.longest==41667 && !source.breaks);
    assert(source.last-source.first==1800000000 && source.last_pts-source.first_pts==1800000000);
    plz_source_tick(&source,3840,2160,source.last_pts+41667,source.last+250001,0,0,0);
    assert(source.breaks==1 && source.fel==43201 && source.longest==250001);
    plz_source_tick(&source,3840,2160,0,source.last+41666,0,0,0);
    plz_source_tick(&source,1920,1080,41666,source.last+41666,0,0,0);
    assert(source.breaks==3);
    plz_source_stats missing={0};
    plz_source_tick(&missing,3840,2160,INT64_MIN,0,0,0,0);
    assert(missing.breaks==1);
}
