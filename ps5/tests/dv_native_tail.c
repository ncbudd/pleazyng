// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the generated native reorder and flush code with the real slot
// layout and a deterministic decoder. Only the device call is simulated.
#include "media/src/evo_vdec_native.c"
#include <assert.h>
static int produced,calls;
static uint8_t pool[FRAME_POOL_SLOTS][48];

int32_t sceVideodec2Flush(void *decoder,SceVideodec2FrameBuffer *fb,SceVideodec2OutputInfo *out){
    (void)decoder;
    ++calls;
    if(produced==12)return 0;
    assert(fb->buffer_size==sizeof(pool[0]));
    out->buffer=fb->buffer;
    out->width=out->pitch=4;
    out->pitch_bytes=8;
    out->height=4;
    out->valid=out->picture_count=1;
    memset(fb->buffer,++produced,fb->buffer_size);
    return 0;
}
int main(void){
    evo_vdec_native v={0};
    v.frame_mem=pool[0];
    v.frame_size=sizeof(pool[0]);
    for(int i=12;i>0;i--)pts_push(&v,i);
    for(int i=1;i<=12;i++){
        drain_decoder(&v);
        assert(v.ro_count && v.ro_count<=RO_SLOTS);
        struct nat_slot *best=NULL;
        for(int k=0;k<RO_SLOTS;k++)
            if(v.ro[k].used && (!best || v.ro[k].pts<best->pts))best=&v.ro[k];
        assert(best && best->pts==i && best->data[0]==i);
        for(unsigned d=1;d<=PLZ_DV_BORROWED && d<(unsigned)i;d++)
            assert(v.plz_held[(i-1-d)%PLZ_DV_BORROWED][0]==i-d);
        v.plz_held[(i-1)%PLZ_DV_BORROWED]=best->data;
        best->used=0;
        --v.ro_count;
    }
    drain_decoder(&v);
    assert(v.plz_drained && !v.ro_count && !v.pts_n && calls==13);
    puts("Native drain preserved 12 Main10 frames in order without reusing a live surface");
}
