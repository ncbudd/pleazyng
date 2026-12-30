// SPDX-License-Identifier: GPL-3.0-or-later
#include "videoout_port.h"

static int observations,revocations;
static void check_output(void){
    g_agc_dev.video_handle=42;
    failLoads=2;
    plz_output_sample retry=pleazyng_videoout_link().active;
    assert(!plz_queries.loaded && retry.modeRc==PLZ_VO_ABSENT && loads==2);
    retry=pleazyng_videoout_link().active;
    assert(plz_queries.loaded && plz_output_vic(&retry)==97 && loads==4);
    plz_queries.loaded=0;plz_queries.module=0;
    plz_queries.edid=NULL;plz_queries.mode=NULL;plz_queries.caps=NULL;
    loads=modeCalls=capsCalls=0;
    g_agc_dev.video_handle=-1;
    assert(pleazyng_videoout_link().active.modeRc==PLZ_VO_NO_PORT && !loads);
    g_agc_dev.video_handle=42;
    missing=1;
    plz_output_sample sample=pleazyng_videoout_link().active;
    assert(sample.modeRc==PLZ_VO_ABSENT && sample.capsRc==PLZ_VO_ABSENT && sample.dynamicRange==2);
    missing=0;plz_queries.loaded=0;
    sample=pleazyng_videoout_link().active;
    assert(sample.capabilities==0x181 &&
           (sample.capabilities&PLZ_VO_CAPABILITY_BT2020_PQ) && plz_output_vic(&sample)==97);
    assert(sample.mode.encoding==17 && sample.mode.range==34 && sample.mode.colorimetry==51 && sample.mode.depth==68);
    uint8_t edid[513];
    assert(pleazyng_read_videoout_edid(edid)==PLZ_EDID_READ && edid[0]==2 && loads==2);
    assert(modeCalls==1 && capsCalls==1);
    range=1;
    sample=plz_read_output();
    assert(sample.capabilities==0x101 && !(sample.capabilities&PLZ_VO_CAPABILITY_BT2020_PQ) &&
           sample.dynamicRange==1 && loads==2);
    failMode=failCaps=failPort=-17;
    sample=plz_read_output();
    assert(!sample.capabilities && !sample.dynamicRange && !sample.mode.refresh && !plz_output_vic(&sample));
    failMode=failCaps=failPort=0;
    shortMode=1;
    assert(plz_read_output().modeRc==PLZ_VO_LAYOUT);
    shortMode=0;
    const unsigned tokens[]={1,2,3,4,6,13,255},uhd[]={93,96,97,93,95,0,0},hd[]={32,31,16,32,34,0,0};
    for(unsigned i=0;i<7;++i){
        refresh=portRate=tokens[i];
        resolution=12;sample=plz_read_output();assert(plz_output_vic(&sample)==uhd[i]);
        resolution=11;sample=plz_read_output();assert(plz_output_vic(&sample)==hd[i]);
        resolution=10;sample=plz_read_output();assert(!plz_output_vic(&sample));
    }
    resolution=12;range=2;refresh=3;portRate=1;
    sample=plz_read_output();assert(!plz_output_vic(&sample));
    portRate=3;
}

static void present(void){
    ++g_agc_dev.flip_arg;
    assert(!plz_submit_video_flip());
    completed=g_agc_dev.flip_arg;
    assert(plz_poll_flip());
}

static void modes(void){
    static evo_agc_gpu_regs_t regs;
    g_agc_dev.gpu_regs=&regs;
    g_agc_dev.pipelines[EVO_AGC_PIPE_VIDEO_HDR_PQ].valid=1;
    attributeRc=-5;
    assert(evo_agc_runtime_set_hdr_output(1)<0 && !g_agc_dev.is_hdr);
    attributeRc=0;
    assert(!evo_agc_runtime_set_hdr_output(1) && attributeFormat==EVO_AGC_VIDEO_FORMAT_HDR);
    present();
    assert(!evo_agc_runtime_set_hdr_output(0) && attributeFormat==EVO_AGC_VIDEO_FORMAT_SDR);
    present();
    assert(!g_agc_dev.is_hdr && pleazyng_videoout_link().active.dynamicRange==2);
    g_agc_dev.rate_supported=~0u;
    configRc=(int32_t)0x8029001e;
    assert(evo_agc_runtime_set_output_rate(EVO_VO_RATE_24)==configRc && configured==3);
    assert(!evo_agc_runtime_supports_output_rate(EVO_VO_RATE_24) && plz_link.configureRc==configRc);
    configRc=0;
    assert(!evo_agc_runtime_set_output_rate(EVO_VO_RATE_119_88) && configured==15);
    assert(!evo_agc_runtime_is_120hz());
    unsigned calls=modeCalls;
    present();
    assert(plz_link.requestedRefresh==13 && plz_link.settled.mode.refresh==3 && !evo_agc_runtime_is_120hz());
    refresh=portRate=13;
    for(int i=1;i<60;i++)present();
    assert(evo_agc_runtime_is_120hz() && plz_link.flips==32 && plz_link.settled.mode.refresh==13);
    assert(modeCalls==calls+4);
    resolution=11;busy=1;
    assert(!evo_agc_runtime_set_output_rate(EVO_VO_RATE_DEFAULT) && configured==1);
    assert(!busy && g_agc_dev.width==3840 && g_agc_dev.height==2160);
    resolution=12;failMode=-17;
    refresh=portRate=3;
    present();
    assert(!evo_agc_runtime_is_120hz());
    failMode=0;
}


// This fixture covers ordinary rendering only. The wire test links the live
// bridge and checks its packed submissions separately.
int pleazyng_dv_bridge_active(void){return 0;}
static int pollOwner;
int pleazyng_dv_owner_requested(void){return pollOwner;}
void pleazyng_dv_poll_owner(int32_t h,const plz_output_sample *s,int (*read)(uint8_t*)){
    assert(pollOwner && h==42 && plz_output_vic(s)==93 && s->mode.refresh==1);
    uint8_t edid[PLZ_VIDEOOUT_EDID_BYTES];
    int rc=read(edid);
    assert((rc==PLZ_EDID_READ)==!changeDuringEdid);
    if(!changeDuringEdid)assert(edid[0]==2);
    else for(size_t i=0;i<sizeof(edid);i++)assert(edid[i]==0);
    pollOwner=0;
}
static void check_owner_sampling(void){
    for(changeDuringEdid=3;;--changeDuringEdid){
        refresh=portRate=1;
        range=1;
        failMode=0;
        pollOwner=1;
        plz_refresh_owner();
        assert(!pollOwner);
        if(!changeDuringEdid)break;
    }
    range=2;
    refresh=portRate=3;
}
int pleazyng_dv_allow_modeset(void){return 1;}
void pleazyng_dv_close_videoout(void){}
int pleazyng_dv_direct_requested(void){return 0;}
void pleazyng_dv_prime_surface(void (*copy)(uint32_t*,const uint32_t*,size_t)){
    (void)copy;abort();
}
int pleazyng_dv_direct_idle(void){return 1;}
void pleazyng_dv_direct_offer(void *base,int rc,unsigned count){(void)count;(void)base;(void)rc;abort();}
void pleazyng_dv_direct_flip(int retired){(void)retired;abort();}
int pleazyng_dv_bridge_copy(uint64_t marker,uint64_t token,int64_t pts,const plz_output_sample *s,
    int player,int w,int h,size_t bytes,int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t)){
    (void)marker;(void)token;(void)pts;(void)s;(void)player;(void)w;(void)h;
    (void)bytes;(void)readEdid;(void)copy;
    abort();
}
void pleazyng_dv_bridge_retire(uint64_t marker,const plz_output_sample *s,int (*readEdid)(uint8_t*)){
    (void)marker;(void)s;(void)readEdid;abort();
}
int pleazyng_dv_bars_active(void){return 0;}
int pleazyng_dv_bars_copy(uint64_t marker,const plz_output_sample *s,int w,int h,size_t bytes,
    int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t)){
    (void)marker;(void)s;(void)w;(void)h;(void)bytes;(void)readEdid;(void)copy;
    abort();
}
void pleazyng_dv_bars_retire(uint64_t marker,const plz_output_sample *s,int (*readEdid)(uint8_t*)){
    (void)marker;(void)s;(void)readEdid;abort();
}
int pleazyng_dv_wire_copy(uint64_t token,int64_t pts,const plz_output_sample *before,int w,int h,
        size_t bytes,int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t)){
    (void)token;(void)pts;(void)before;(void)w;(void)h;(void)bytes;(void)readEdid;(void)copy;
    return 0;
}
void pleazyng_dv_sequence_flip(uint64_t token,int64_t pts,uint64_t marker,
        const plz_output_sample *before,const plz_output_sample *after,int (*readEdid)(uint8_t*)){
    if(token)assert(pts==191 && marker && before && after && readEdid);
}
void pleazyng_dv_observe_flip(uint64_t token,int64_t pts){
    assert(token==27 && pts==191);
    ++observations;
}
void pleazyng_dv_revoke(uint64_t token){
    assert(token==31);
    ++revocations;
}

// Validate against the renderer's own independent scanout reader. It flushes
// the complete last tile, including padding past the active picture.
static void readback(int w,int h){
    size_t n=(size_t)w*h;
    uint32_t *pixels=malloc(n*sizeof(*pixels)),*decoded=calloc(n,sizeof(*decoded));
    uint32_t *surface=calloc(1,EVO_AGC_SCANOUT_STRIDE);
    assert(surface && pixels && decoded);
    for(size_t i=0;i<n;++i)pixels[i]=0xff000000u|(uint32_t)(i*113u);
    assert(plz_tile_carrier(PS5_tilemap,pixels,w,h,surface,EVO_AGC_SCANOUT_STRIDE/4));
    g_agc_dev.initialized=1;
    g_agc_dev.width=w;
    g_agc_dev.height=h;
    g_agc_dev.scanout_buffers[1]=(uint8_t*)surface;
    evo_agc_runtime_read_scanout(decoded,w,h);
    assert(!memcmp(pixels,decoded,n*sizeof(*pixels)));
    g_agc_dev.scanout_buffers[1]=NULL;
    free(surface);free(decoded);free(pixels);
}

static void base_transfer(void){
    evo_dovi_params p={0};
    p.lohi[2][3]=EVO_DOVI_KIND_RESHAPE;
    p.plz_probe_token=53;
    const int bases[]={1,16,18};
    for(int i=0;i<3;++i){
        p.plz_base_trc=bases[i];
        for(int flags=0;flags<16;++flags){
            const void *raw=&p;
            int ten=flags&1, reshape=!!(flags&2), pq=!!(flags&4), hdr=!!(flags&8);
            g_agc_dev.is_hdr=hdr;
            g_agc_dev.pipelines[EVO_AGC_PIPE_VIDEO_DOVI].valid=reshape;
            g_agc_dev.pipelines[EVO_AGC_PIPE_VIDEO_DOVI_PQ].valid=pq;
            int use=ten && reshape && (!hdr || pq);
            assert(plz_dv_base_fallback(16,ten,&raw)==(use?16:bases[i]));
            assert(raw==(use?&p:NULL) && p.plz_probe_token==53);
        }
    }
    g_agc_dev.is_hdr=0;
    g_agc_dev.pipelines[EVO_AGC_PIPE_VIDEO_DOVI].valid=0;
    g_agc_dev.pipelines[EVO_AGC_PIPE_VIDEO_DOVI_PQ].valid=0;
    p.plz_base_trc=0;
    const void *raw=&p;
    assert(plz_dv_base_fallback(16,1,&raw)==16 && raw==&p);
}

int main(void){
    base_transfer();
    readback(1920,1080);
    readback(3840,2160);
    check_output();
    check_owner_sampling();
    g_agc_dev.mode_switch_what="test";
    g_agc_dev.flip_arg=INT64_C(0x100000037);
    plz_frame_probe=27;
    g_agc_dev.video_pts[g_agc_dev.active_backbuffer]=191;
    assert(!plz_submit_video_flip() && plz_submit_video_flip()<0);
    assert(!plz_link.probe.marker);
    refresh=portRate=4;
    completed=0x37;
    assert(!plz_poll_flip());
    completed=plz_vo.marker;
    result=-1;
    assert(!plz_poll_flip());
    plz_flip_timeout(&plz_vo);
    assert(g_agc_dev.mode_switch_what && !observations);
    result=0;
    assert(plz_poll_flip() && plz_poll_flip());
    assert(!g_agc_dev.mode_switch_what && observations==1);
    assert(plz_link.probe.token==27 && plz_link.probe.marker==completed);
    assert(plz_output_vic(&plz_link.probe.before)==97 && plz_output_vic(&plz_link.probe.after)==93);
    assert(!plz_same_timing(&plz_link.probe.before,&plz_link.probe.after));
    refresh=portRate=3;
    plz_flip_stats stats=pleazyng_flip_stats();
    assert(stats.submitted==1 && stats.retired==1 && stats.timeouts==1 && stats.late==1);

    g_agc_dev.active_backbuffer=1;
    g_agc_dev.frame_active=1;
    g_agc_dev.video_pts[0]=88;
    g_agc_dev.video_pts[1]=99;
    plz_frame_probe=31;
    flipRc=-8;assert(plz_submit_video_flip()==-8);flipRc=0;
    plz_drop_frame();
    assert(!g_agc_dev.frame_active && !plz_frame_probe && revocations==1);
    assert(g_agc_dev.active_backbuffer==1 && g_agc_dev.ui_dirty[1]);
    assert(g_agc_dev.video_pts[0]==88 && g_agc_dev.video_pts[1]==INT64_MIN);
    modes();
    puts("Prepared VideoOut ABI, HDMI readback, HDR retyping, rate changes, flips and recovery passed");
}
