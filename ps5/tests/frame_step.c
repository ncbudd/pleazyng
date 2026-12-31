// SPDX-License-Identifier: GPL-3.0-or-later
// Real EVO presentation and snapshot path. Simulate only demux scheduling
// and decoder delivery, with nonuniform presentation times.
#include <assert.h>
#include <string.h>
#include "pp_playback.h"
#include "pp_stage_breadcrumb.h"
static pp_playback g_pp_pb;
static int player_paused,video_decode_parked,requested;
static int64_t cursor;
static double first_video_pts_seconds,video_clock_seconds,audio_seek_discard_until;
double resume_base_offset_seconds;

void pp_stage_bc_checkpoint(const char *stage,const char *detail){(void)stage;(void)detail;}
static int prospero_request_inplace_seek(double seconds,int ticket){
    assert(player_paused && ticket>1);
    cursor=(int64_t)(seconds*1000000.);
    requested=ticket;
    return 1;
}
#define PLZ_FRAME_IMPLEMENTATION
#include "../native/frame_step.h"

static void ready(void){
    assert(requested>1);
    pp_playback_notify_seek_begin(&g_pp_pb,cursor);
    pp_playback_notify_seek_end(&g_pp_pb,1,0,0);
    assert(plz_frame_ready(requested,1));requested=0;
    assert(step_decode());
}
static unsigned char y[64*64],uv[64*32];
static void present(int64_t pts,unsigned char pixel){
    pp_frame f={0};
    memset(y,pixel,sizeof y);
    f.width=f.height=64;f.format=PP_FRAME_NV12;f.pts_us=pts;
    f.strides[0]=f.strides[1]=64;f.planes[0]=y;f.planes[1]=uv;
    if(player_paused)step_present(&f);
    else assert(!pp_playback_push_frame(&g_pp_pb,&f));
}
int main(void){
    pp_playback_init(&g_pp_pb);pp_playback_on_file_open(&g_pp_pb);
    present(990011,11);
    assert(plz_frame_request(1,0) && !plz_frame_request(-1,1));
    assert(!plz_frame_poll(2) && !requested);
    player_paused=1;pp_playback_pause(&g_pp_pb);video_decode_parked=1;
    assert(!plz_frame_poll(3) && cursor==990012);
    ready();
    present(931001,1);present(990011,11);
    assert(step_decode() && g_pp_pb.hold_valid && g_pp_pb.hold_buf[0]==11);
    present(1040359,77);present(1080000,96);
    assert(!step_decode() && plz_frame_poll(4)==1);
    assert(g_pp_pb.display_pts_us==1040359 && g_pp_pb.hold_buf[0]==77);
    assert(pp_clock_is_paused(&g_pp_pb.clock) && resume_base_offset_seconds==1.040359);
    assert(audio_seek_discard_until==1.040359 && video_clock_seconds==first_video_pts_seconds);
    assert(plz_frame_request(-1,10));
    assert(!plz_frame_poll(11) && cursor==1040358);ready();
    present(910000,12);present(990011,11);present(1040359,77);
    assert(!step_decode() && !plz_frame_poll(12) && cursor==990011);
    y[0]=202;ready();assert(g_pp_pb.hold_buf[0]==77);
    present(910000,12);present(990011,11);
    assert(plz_frame_poll(13)==1 && g_pp_pb.display_pts_us==990011 && g_pp_pb.hold_buf[0]==11);
    assert(g_pp_pb.stats.frames_published==3 && pp_clock_is_paused(&g_pp_pb.clock));
    assert(plz_frame_request(1,20) && !plz_frame_poll(21));int stale=requested;
    plz_frame_cancel();assert(!plz_frame_ready(stale,1));
    assert(plz_frame_request(1,22) && !plz_frame_poll(23));
    assert(requested!=stale && !plz_frame_ready(stale,1));
    assert(plz_frame_ready(requested,0) && plz_frame_poll(24)<0);
    assert(plz_frame_request(1,30) && plz_frame_poll(15030)<0 && !plz_frame_busy());
    assert(plz_frame_request(1,31) && !plz_frame_poll(32));ready();step_eof();
    assert(plz_frame_poll(33)<0 && !g_pp_pb.seek_discarding && g_pp_pb.hold_buf[0]==11);
    pp_playback_shutdown(&g_pp_pb);
    return 0;
}
