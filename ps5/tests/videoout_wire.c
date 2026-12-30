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
    pleazyng_dv_set_tilemap(PS5_tilemap);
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
void wire_owner_offer(const uint8_t *edid){
    live_edid=edid;
    plz_refresh_owner();
    live_edid=NULL;
}
void wire_register_only(void){plz_update_surfaces();}
void wire_deny(int step){
    assert(!allocated && !mapped && !directLive);
    directDenied=step;
}
void wire_close(void){
    directLive=0; // VideoOutClose releases both buffer sets.
    plz_surface_closed();
    assert(!allocated && !mapped && !directLive);
    for(int i=0;i<2;i++)free(g_agc_dev.scanout_buffers[i]);
}

// Use the same copy, flip, rejection and retirement code as the renderer.
void wire_analyzer(uint64_t token,int64_t pts,const uint8_t *edid,int fault,uint32_t *captured){
    live_edid=edid;
    int i=g_agc_dev.active_backbuffer;
    uint32_t *pixels=(uint32_t*)g_agc_dev.scanout_buffers[i];
    *pixels=0x12345678u;
    g_agc_dev.video_pts[i]=pts;
    g_agc_dev.ui_dirty[i]=0;
    plz_frame_probe=token;
    ++g_agc_dev.flip_arg;
    flipRc=fault==1?-1:0;
    int bridge=pleazyng_dv_bridge_active();
    g_agc_dev.is_player_mode=bridge;
    g_agc_dev.is_hdr=fault==2;
    range=fault==3?2:1;
    if(fault==4)refresh=portRate=1;
    if(fault==11 || fault==12){
        changeDuringEdid=2;
        stableReads=fault==12;
    }
    int rc=plz_submit_video_flip();
    changeDuringEdid=stableReads=0;
    if(plz_surface.candidate || fault==9){
        assert(*pixels==0x12345678u && g_agc_dev.video_pts[i]==pts && !g_agc_dev.ui_dirty[i]);
    }else if(captured || fault==1 || fault==5 || fault==13 || (bridge && !fault)){
        assert(*pixels!=0x12345678u && g_agc_dev.video_pts[i]==INT64_MIN && g_agc_dev.ui_dirty[i]);
    }else assert(*pixels==0x12345678u);
    if(rc){
        assert(fault==1);
        plz_drop_frame();
    }else{
        assert(!plz_poll_flip());
        if(fault==10){
            assert(plz_surface.pending && plz_bridge_pending);
            plz_flip_timeout(&plz_vo);
            pleazyng_dv_bridge_retire(0,NULL,NULL);
            plz_bridge_pending=0;
            return;
        }
        if(fault==5)live_edid=NULL;
        if(fault==13)changeDuringEdid=2;
        completed=g_agc_dev.flip_arg;
        assert(plz_poll_flip());
        g_agc_dev.active_backbuffer=1-i;
        if(captured)evo_agc_runtime_read_scanout(captured,3840,2160);
    }
    changeDuringEdid=0;
    g_agc_dev.is_hdr=0;g_agc_dev.is_player_mode=0;
    range=1;refresh=portRate=3;
    live_edid=NULL;
    flipRc=0;
}

// Exercise the actual compatibility flip callback. The sampled Dolby raster
// must remain isolated even when the embedded renderer accepts a frame.
void wire_late(void){
    assert(plz_vo.marker && plz_surface.pending && !plz_poll_flip());
    completed=g_agc_dev.flip_arg;
    assert(plz_poll_flip());
    g_agc_dev.active_backbuffer=1-g_agc_dev.active_backbuffer;
    g_agc_dev.is_player_mode=0;
    live_edid=NULL;
}
void wire_compatibility(uint64_t token,int64_t pts,const uint8_t *edid,int fault){
    live_edid=edid;
    int i=g_agc_dev.active_backbuffer;
    uint32_t *pixels=(uint32_t*)g_agc_dev.scanout_buffers[i];
    *pixels=0x12345678u;
    g_agc_dev.video_pts[i]=pts;
    plz_frame_probe=token;
    ++g_agc_dev.flip_arg;
    flipRc=fault==1?-1:0;
    if(plz_submit_video_flip()){
        assert(fault==1);
        plz_drop_frame();
    }else{
        assert(!plz_poll_flip());
        if(fault==2)refresh=portRate=1;
        completed=g_agc_dev.flip_arg;
        assert(plz_poll_flip());
        refresh=portRate=3;
        g_agc_dev.active_backbuffer=1-i;
    }
    assert(*pixels==0x12345678u);
    live_edid=NULL;
}

// Simulated menu presents using the actual generated GPU/VideoOut adapter.
void wire_bars(const uint8_t *edid,int fault,uint32_t *capture,int expect){
    live_edid=edid;
    int i=g_agc_dev.active_backbuffer;
    uint32_t *pixels=(uint32_t*)g_agc_dev.scanout_buffers[i];
    *pixels=0x12345678;
    g_agc_dev.video_pts[i]=123;
    plz_frame_probe=0;
    g_agc_dev.is_player_mode=fault==4;
    ++g_agc_dev.flip_arg;
    flipRc=fault==1?-1:0;
    if(fault==6 || fault==7){
        changeDuringEdid=2;
        stableReads=fault==7;
    }
    int rc=plz_submit_video_flip();
    changeDuringEdid=stableReads=0;
    // 2 is a rehearsal. Track the actual flip without changing the UI.
    assert(plz_bar_pending==(expect!=0));
    assert((*pixels!=0x12345678)==(expect==1));
    if(rc){
        assert(fault==1);
        plz_drop_frame();
    }else{
        assert(!plz_poll_flip());
        if(fault==2)live_edid=NULL;
        if(fault==3)range=2;
        if(fault==8)changeDuringEdid=2;
        completed=g_agc_dev.flip_arg;
        assert(plz_poll_flip());
        g_agc_dev.active_backbuffer=1-i;
        if(capture)evo_agc_runtime_read_scanout(capture,3840,2160);
    }
    changeDuringEdid=0;
    assert(!plz_bar_pending);
    g_agc_dev.is_player_mode=0;live_edid=NULL;range=1;flipRc=0;
}
