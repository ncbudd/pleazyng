// SPDX-License-Identifier: GPL-3.0-or-later
#include "pp_playback.h"
#include <assert.h>
#include <stdio.h>

void pp_stage_bc_checkpoint(const char *id,const char *detail){(void)id;(void)detail;}
void evo_boot_log(const char *fmt,...){(void)fmt;}

int main(void){
    pp_playback pb;
    pp_playback_init(&pb);
    pp_playback_on_file_open(&pb);
    uint8_t y[32*32]={1},uv[32*16]={0};
    evo_dovi_params slot={0};
    slot.plz_probe_token=UINT64_C(9007199254740993);
    pp_frame f={.format=PP_FRAME_NV12,.width=32,.height=32,.pts_us=123456,
                .planes={y,uv},.strides={32,32},.dovi=&slot,.dovi_size=sizeof(slot)};
    assert(!pp_playback_push_frame(&pb,&f));
    ++slot.plz_probe_token; // decoder recycled its source before render
    pp_video_frame old,next;
    assert(pp_playback_get_video_frame(&pb,&old));
    assert(old.plz_pts_us==123456 && old.dovi==&old.plz_metadata);
    assert(old.plz_metadata.plz_probe_token==UINT64_C(9007199254740993));
    f.pts_us+=1000;
    assert(!pp_playback_push_frame(&pb,&f));
    assert(pp_playback_get_video_frame(&pb,&next));
    assert(next.plz_pts_us==f.pts_us && next.plz_metadata.plz_probe_token==slot.plz_probe_token);
    assert(old.plz_pts_us==123456 && old.plz_metadata.plz_probe_token+1==slot.plz_probe_token);
    pp_playback_pause(&pb);
    slot.plz_probe_token=0;
    assert(pp_playback_get_video_frame(&pb,&next) && next.held);
    assert(next.plz_metadata.plz_probe_token==UINT64_C(9007199254740994));
    pp_playback_resume(&pb);
    f.pts_us+=1000;
    --f.dovi_size;
    assert(!pp_playback_push_frame(&pb,&f));
    assert(pp_playback_get_video_frame(&pb,&next) && !next.dovi);
    pp_playback_shutdown(&pb);
    puts("Playback snapshot keeps PTS, transform and token together across slot reuse and pause");
    return 0;
}
