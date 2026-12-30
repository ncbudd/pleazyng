// SPDX-License-Identifier: GPL-3.0-or-later
// Self-generated 64x48 red keyframe, H.264 constrained baseline, SEI removed.
#include "game_avc.h"
#include <assert.h>
static void game_test(void) {
    PlzAVC avc;
    memset(&avc,0,sizeof avc);
    uint8_t batch[] = {68,0,0,0,0,0,0,1,103,66,192,10,217,4,123,1,16,0,0,3,0,16,0,0,3,3,40,241,34,100,128,0,0,0,1,104,203,131,203,32,0,0,1,101,136,132,4,188,70,40,0,10,139,199,0,1,40,216,224,0,47,173,39,39,39,93,117,215,93,117,215,128,68,0,0,0,0,0,0,1,103,66,192,10,217,4,123,1,16,0,0,3,0,16,0,0,3,3,40,241,34,100,128,0,0,0,1,104,203,131,203,32,0,0,1,101,136,132,4,188,70,40,0,10,139,199,0,1,40,216,224,0,47,173,39,39,39,93,117,215,93,117,215,128};
    assert(!plz_avc_decode(&avc,batch,sizeof batch,7));
    assert(!plz_avc_decode(&avc,batch,sizeof batch-1,2));
    plz_avc_close(&avc);
    assert(plz_avc_decode(&avc,batch,sizeof batch,2));
    assert(avc.latest->width==64&&avc.latest->height==48);
    uint8_t out[64*48*4];
    plz_game_pixels(avc.latest,out,0);
    assert(out[0]>230&&out[1]<50&&out[2]<50&&out[3]==255);
    plz_game_pixels(avc.latest,out,1);
    assert(out[0]<50&&out[2]>230&&out[sizeof(out)-1]==255);
    plz_avc_close(&avc);
    // One self-generated 64x48 red keyframe per additional codec.
    uint8_t hevc[]={105,0,0,0,0,0,0,1,64,1,12,1,255,255,1,96,0,0,3,0,144,0,0,3,0,0,3,0,30,146,128,144,0,0,0,1,66,1,1,1,96,0,0,3,0,144,0,0,3,0,0,3,0,30,160,32,131,22,89,42,228,202,240,22,128,128,0,0,3,0,128,0,0,12,132,0,0,0,1,68,1,193,115,208,137,0,0,1,40,1,175,29,128,240,14,8,255,227,152,63,148,188,46,106,61,56,187,74,120};
    uint8_t av1[]={36,0,0,0,18,0,10,10,0,0,0,2,175,247,155,95,32,8,50,20,16,0,192,0,0,2,128,0,0,10,5,121,82,110,67,217,58,70,2,40};
    assert(!plz_game_decode(&avc,hevc,sizeof hevc,3));
    assert(!plz_game_decode(&avc,hevc,sizeof hevc-1,1));
    assert(plz_game_decode(&avc,hevc,sizeof hevc,1));
    assert(avc.latest->width==64&&avc.latest->height==48);
    plz_game_pixels(avc.latest,out,0);
    assert(out[0]>230&&out[1]<50&&out[2]<50&&out[3]==255);
    if(plz_game_codec(2)) {
        assert(plz_game_decode(&avc,av1,sizeof av1,2));
        assert(avc.latest->width==64&&avc.latest->height==48);
        plz_game_pixels(avc.latest,out,0);
        assert(out[0]>230&&out[1]<50&&out[2]<50);
        puts("Direct game AV1 keyframe decoded with dav1d");
    } else assert(!plz_game_decode(&avc,av1,sizeof av1,2));
    assert(plz_game_decode(&avc,batch,sizeof batch/2,0));
    plz_avc_close(&avc);
    AVFrame *nv=av_frame_alloc();
    assert(nv);
    uint8_t y[]={81,81,0,0,81,81,0,0},uv[]={90,240,0,0};
    nv->width=2;nv->height=2;nv->format=AV_PIX_FMT_NV12;
    nv->linesize[0]=nv->linesize[1]=4;
    nv->data[0]=y;nv->data[1]=uv;
    plz_game_pixels(nv,out,1);
    assert(out[0]<50&&out[2]>230&&out[14]>230&&out[15]==255);
    av_frame_free(&nv);
    puts("Direct game SDR HEVC, AVC fallback, invalid packets and padded NV12 passed");
    puts("Gateway H.264 access units, sequence limits and native-size RGBA/BGRA passed");
}
