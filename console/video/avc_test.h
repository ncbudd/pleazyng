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
    puts("Gateway H.264 access units, sequence limits and native-size RGBA/BGRA passed");
}
