// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the production slot adapter with a deterministic simulated
// Videodec2 session. Every compressed packet comes from the UHD fixture.
#include <assert.h>
#include <pthread.h>
#include "evo_vdec.h"
#include "../native/native_video.hpp"
typedef struct {
    AVFrame *display;
    int64_t pts;
    int ready;
} evo_vdec_native;
static evo_vdec_native session;
static pthread_mutex_t plz_slots=PTHREAD_MUTEX_INITIALIZER;
enum { NAT_CODEC_COUNT=2 };
static struct {int owned;} g_dec[NAT_CODEC_COUNT];
static int fail_after=-1;
static int remaining;
static int drains,closes;
static evo_vdec_native* plz_open_slot(const evo_vdec_open_params* p){
    assert(p->backend==EVO_VDEC_BACKEND_NATIVE && p->width==3840 && p->height==2160);
    assert(!g_dec[0].owned && !g_dec[1].owned);
    if(fail_after<0)return NULL;
    g_dec[0].owned=1;
    remaining=fail_after;
    return &session;
}
static void plz_close_slot(evo_vdec_native *v){
    assert(v==&session && g_dec[0].owned);g_dec[0].owned=0;
    av_frame_free(&v->display);v->ready=0;closes++;
}
static int evo_vdec_native_send(evo_vdec_native *v,const uint8_t *data,int size,int64_t pts){
    assert(v==&session && !v->ready);
    if(!size){assert(!data);drains++;return 0;}
    assert(data && size>0 && pts>=0);
    if(!remaining--)return -1;
    v->ready=1;v->pts=pts;
    return 0;
}
static int evo_vdec_native_receive(evo_vdec_native *v,pp_frame *out){
    enum {Pitch=3840+32};
    static uint16_t y[Pitch*2160],uv[Pitch*1080];
    if(!v->ready)return 0;
    v->ready=0;
    y[Pitch]=519;uv[Pitch]=500;uv[Pitch+1]=503;
    *out=(pp_frame){.format=PP_FRAME_NV12_10,.pts_us=v->pts,.width=3840,.height=2160,
        .planes={(const uint8_t*)y,(const uint8_t*)uv},.strides={2*Pitch,2*Pitch}};
    return 1;
}
#include "../native/pane_decoder.h"
void pane_test_start(int count){
    assert(!plz_pane_owner && !g_dec[0].owned);
    drains=closes=0;fail_after=count;
}
void pane_test_end(int expected_drain){
    assert(closes==1 && drains==expected_drain && !g_dec[0].owned && !plz_pane_owner);
    fail_after=-1;
}
void pane_test_adapter(void){
    uint8_t config[]={1,2,3};
    AVCodecParameters par={.codec_id=AV_CODEC_ID_HEVC,.width=3840,.height=2160,
        .extradata=config,.extradata_size=sizeof config};
    pane_test_start(1);
    g_dec[1].owned=1;assert(!pleazyng_pane_open(&par));g_dec[1].owned=0;
    void* handle=pleazyng_pane_open(&par);
    assert(handle && !pleazyng_pane_open(&par));
    AVFrame *frame=av_frame_alloc();assert(frame);
    assert(!pleazyng_pane_send(handle,config,sizeof config,12345));
    assert(pleazyng_pane_receive(handle,frame)==1);
    assert(frame->pts==12345 && frame->format==AV_PIX_FMT_YUV420P10LE);
    assert(*(uint16_t*)(frame->data[0]+frame->linesize[0])==519);
    assert(*(uint16_t*)(frame->data[1]+frame->linesize[1])==500);
    assert(*(uint16_t*)(frame->data[2]+frame->linesize[2])==503);
    av_frame_free(&frame);
    pleazyng_pane_close(handle);
    pane_test_end(0);
}
