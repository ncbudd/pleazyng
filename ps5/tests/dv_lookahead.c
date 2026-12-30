// SPDX-License-Identifier: GPL-3.0-or-later
#include "pleazyng/dv_lookahead.h"
#include <assert.h>
#include <stdio.h>

static void check(const pp_frame *out,unsigned seq){
    assert(out->pts_us==seq*41708LL);
    const evo_dovi_params *m=out->dovi;
    assert(m && m->plz_probe_token==UINT64_C(9007199254740993)+seq);
    assert(*out->planes[0]==(uint8_t)seq);
}

static void pump(int native){
    uint8_t pixels[PLZ_DV_PLANES]={0};
    evo_dovi_params scratch={0};
    plz_lookahead q={0};
    unsigned delivered=0;
    pp_frame out={0};
    for(unsigned seq=0;seq<2880;++seq){
        unsigned slot=seq%PLZ_DV_PLANES;
        pixels[slot]=(uint8_t)seq;
        scratch.plz_probe_token=UINT64_C(9007199254740993)+seq;
        out=(pp_frame){.format=native?PP_FRAME_NV12_10:PP_FRAME_YUV420P10,
            .dovi=&scratch,.dovi_size=sizeof(scratch),.planes={pixels+slot},.pts_us=seq*41708LL};
        assert(!plz_stage_picture(&q,&out,0,1)); // waiting for the next input packet
        int r=plz_stage_picture(&q,&out,1,1);
        scratch.plz_probe_token=0;
        if(r==1)check(&out,delivered++);
        else assert(r==PLZ_DV_FILL && seq<(native?1u:PLZ_DV_READY-1u));
        assert(q.count<PLZ_DV_READY && !q.draining);
        assert(!plz_picture_due(&q,INT64_MIN,0));
        int64_t due=delivered*41708LL;
        assert(plz_picture_due(&q,due,0) && plz_picture_due(&q,due-100,100));
        assert(!plz_picture_due(&q,due-101,100));
    }
    // Empty input at EOF releases even a short final group.
    while(plz_stage_picture(&q,&out,0,0))check(&out,delivered++);
    assert(delivered==2880 && !q.count);
}

int main(void){
    pump(0);pump(1);
    for(int result=-1;result<=2;result++){
        if(!result)continue;
        plz_lookahead q={0};
        evo_dovi_params m={.plz_probe_token=1};
        pp_frame frame={.format=PP_FRAME_YUV420P10,.dovi=&m,.dovi_size=sizeof(m)};
        assert(plz_stage_picture(&q,&frame,1,1)==PLZ_DV_FILL);
        frame.pts_us=10;m.plz_probe_token=2;
        assert(plz_stage_picture(&q,&frame,1,1)==PLZ_DV_FILL);
        // A format change still has a timestamp and dimensions even
        // when FFmpeg owns the pixels until the software mapper runs.
        frame=(pp_frame){.pts_us=20,.width=1920,.height=1080,.color_trc=16};
        assert(plz_stage_picture(&q,&frame,result,1)==1 && frame.pts_us==0);
        assert(q.draining && plz_pop_picture(&q,&frame)==1 && frame.pts_us==10);
        frame=(pp_frame){.pts_us=INT64_MIN};
        assert(q.draining && plz_pop_picture(&q,&frame)==result);
        assert(!q.draining && !q.count);
        if(result>0)assert(frame.pts_us==20 && frame.width==1920 && frame.height==1080 &&
                           frame.color_trc==16 && !frame.dovi);
        else assert(frame.pts_us==INT64_MIN);
    }
    uint8_t memory[8*16];
    const uint8_t *held[8];
    for(unsigned i=0;i<8;i++)held[i]=memory+16*((i+3)%8);
    for(unsigned i=0;i<8;i++){
        assert(plz_pick_target(memory,16,8,i,held,7)==2);
        assert(plz_pick_target(memory,16,8,i,held,8)==8);
        assert(plz_pick_target(memory,16,8,i,held,0)==i);
    }
    puts("Planar and Main10 lookahead, timestamps, tail drain, decoder errors and slot ownership passed");
}
