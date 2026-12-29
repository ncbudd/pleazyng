// SPDX-License-Identifier: GPL-3.0-or-later
// Test-only scanout. No console address or production buffer is used here.
#include "videoout_port.h"

static plz_probe_link last;
plz_probe_link wire_sample(void){ return last; }

void wire_open(void){
    g_agc_dev.video_handle=42;
    g_agc_dev.initialized=1;
    g_agc_dev.width=3840;
    g_agc_dev.height=2160;
    g_agc_dev.flip_arg=INT64_C(0x100000000);
    range=1;
    for(int i=0;i<2;i++){
        g_agc_dev.scanout_buffers[i]=calloc(1,EVO_AGC_SCANOUT_STRIDE);
        assert(g_agc_dev.scanout_buffers[i]);
    }
}

int wire_flip(const uint32_t *bgra,uint32_t *captured,int64_t pts,unsigned vic,int reject){
    plz_output_sample before=plz_read_output();
    if(!vic || plz_output_vic(&before)!=vic || before.dynamicRange!=1)return 0;
    int index=g_agc_dev.active_backbuffer;
    uint32_t *dest=(uint32_t*)g_agc_dev.scanout_buffers[index];
    assert(plz_tile_carrier(PS5_tilemap,bgra,3840,2160,dest,EVO_AGC_SCANOUT_STRIDE/4));
    g_agc_dev.video_pts[index]=pts;
    ++g_agc_dev.flip_arg;
    flipRc=reject?-1:0;
    if(plz_submit_video_flip()){
        plz_drop_frame();
        assert(!plz_vo.marker && index==g_agc_dev.active_backbuffer);
        return 0;
    }
    assert(!plz_poll_flip()); // previous vsync
    completed=g_agc_dev.flip_arg;
    assert(plz_poll_flip());
    g_agc_dev.active_backbuffer=1-index;
    plz_output_sample after=plz_read_output();
    if(!plz_same_timing(&before,&after))return 0;
    evo_agc_runtime_read_scanout(captured,3840,2160);
    // In this model the retired marker also identifies the queued sample.
    last=(plz_probe_link){before,after,completed,completed};
    return 1;
}
void wire_close(void){
    for(int i=0;i<2;i++)free(g_agc_dev.scanout_buffers[i]);
}
