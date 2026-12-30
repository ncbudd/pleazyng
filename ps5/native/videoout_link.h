// SPDX-License-Identifier: GPL-3.0-or-later
// Included once in the prepared renderer, after the VideoOut declarations.
// All access is on the presentation/UI thread, including the EDID query.
#pragma once
#include "videoout_mode.h"
#include "dv_output.h"
#include "dv_owner.h"
#include <string.h>

_Static_assert(sizeof(plz_output_mode)==32 && offsetof(plz_output_mode,refresh)==8 &&
               offsetof(plz_output_mode,resolution)==16,"VideoOut mode ABI");
_Static_assert(sizeof(evo_vo_output_status)==48,"VideoOut output status ABI");
int sceKernelDlsym(int module,const char *name,void **result);
int sceKernelLoadStartModule(const char *name,size_t argc,const void *argv,
                             unsigned int flags,void *opt,int *res);
typedef int (*plz_edid_fn)(void *,size_t);
typedef int (*plz_mode_fn)(uint64_t,void *);
typedef int (*plz_caps_fn)(int32_t,uint64_t *,size_t);
static struct {
    int loaded;
    int module;
    plz_edid_fn edid;
    plz_mode_fn mode;
    plz_caps_fn caps;
} plz_queries;
static void *plz_find_query(int module,const char *name,const char *nid){
    void *fn=NULL;
    if(!sceKernelDlsym(module,name,&fn) && fn)return fn;
    fn=NULL;
    return !sceKernelDlsym(module,nid,&fn)?fn:NULL;
}
static void plz_load_queries(void){
    if(plz_queries.loaded)return;
    if(!plz_queries.module){
        int result=0;
        int m=sceKernelLoadStartModule("libSceVideoOut.sprx",0,NULL,0,NULL,&result);
        if(m<=0)m=sceKernelLoadStartModule("/system/common/lib/libSceVideoOut.sprx",0,NULL,0,NULL,&result);
        if(m<=0)return;
        plz_queries.module=m;
    }
    const int m=plz_queries.module;
    plz_queries.edid=(plz_edid_fn)plz_find_query(m,"sceVideoOutGetHdmiRawEdid_","+sXvR1JH9Aw");
    plz_queries.mode=(plz_mode_fn)plz_find_query(m,"sceVideoOutGetCurrentOutputMode_","W0iQAbGaTBg");
    plz_queries.caps=(plz_caps_fn)plz_find_query(m,"sceVideoOutGetDeviceCapabilityInfo_","kGVLc3htQE8");
    // A jailed app may be denied the module load or dlsym until its
    // promotion lands. Retry on a later call instead of caching a failure.
    if(plz_queries.edid && plz_queries.mode)plz_queries.loaded=1;
}

int pleazyng_read_videoout_edid(uint8_t reply[PLZ_VIDEOOUT_EDID_BYTES]){
    plz_load_queries();
    memset(reply,0,PLZ_VIDEOOUT_EDID_BYTES);
    if(!plz_queries.edid)return PLZ_EDID_UNAVAILABLE;
    return plz_queries.edid(reply,PLZ_VIDEOOUT_EDID_BYTES)==0?PLZ_EDID_READ:PLZ_EDID_READ_FAILED;
}

static plz_output_sample plz_sample_output(int withCaps){
    plz_output_sample s={0};
    int handle=g_agc_dev.video_handle;
    if(!g_agc_dev.initialized || handle<0){
        s.capsRc=s.modeRc=s.outputRc=s.portRc=PLZ_VO_NO_PORT;
        return s;
    }
    plz_load_queries();
    // The main HDMI bus is independent of the port returned by VideoOutOpen.
    // The firmware writes size. Keep spare room and reject unknown layouts.
    struct { plz_output_mode value; uint64_t spare[12]; } reply={0};
    s.modeRc=plz_queries.mode?plz_queries.mode(UINT64_C(0x7000),&reply.value):PLZ_VO_ABSENT;
    if(!s.modeRc && reply.value.size!=sizeof(reply.value))s.modeRc=PLZ_VO_LAYOUT;
    if(!s.modeRc)s.mode=reply.value;
    s.capsRc=PLZ_VO_ABSENT;
    if(withCaps && plz_queries.caps){
        uint64_t caps=0;
        s.capsRc=plz_queries.caps(handle,&caps,sizeof(caps));
        if(!s.capsRc)s.capabilities=caps;
    }
    evo_vo_output_status out={0};
    s.outputRc=sceVideoOutGetOutputStatus(handle,&out);
    if(!s.outputRc){
        s.dynamicRange=out.dynamic_range;
        s.flags=out.flags;
        s.outputRefresh=out.refresh_rate;
    }
    evo_vo_resolution_status size={0};
    s.portRc=sceVideoOutGetResolutionStatus(handle,&size);
    if(!s.portRc){
        s.width=size.full_width;s.height=size.full_height;
        s.portRefresh=size.refresh_rate;
    }
    return s;
}

static plz_output_sample plz_read_output(void){return plz_sample_output(1);}

// The renderer calls the reader synchronously on this same thread. Keep
// the exact starting sample separate from the flip history. A successful
// EDID read alone cannot authorize a different mode on the same display.
static plz_output_sample plz_edid_start;
static plz_output_sample plz_begin_link_read(void){
    plz_edid_start=plz_read_output();
    return plz_edid_start;
}
static int plz_read_matched_edid(uint8_t *reply){
    const plz_output_sample before=plz_edid_start;
    int rc=pleazyng_read_videoout_edid(reply);
    if(rc!=PLZ_EDID_READ)return rc;
    const plz_output_sample after=plz_sample_output(0);
    if(plz_same_timing(&before,&after))return PLZ_EDID_READ;
    memset(reply,0,PLZ_VIDEOOUT_EDID_BYTES);
    // A temporarily unavailable sample gets the existing bounded retry.
    // A confirmed change retires the offer, even for two rates on VIC 93.
    return plz_output_vic(&after)?PLZ_EDID_LINK_CHANGED:PLZ_EDID_READ_FAILED;
}

static plz_link_report plz_link;
static plz_output_sample plz_before;
static void plz_configured(int rc,unsigned refresh){
    plz_link.configureRc=rc;
    plz_link.requested=1;
    plz_link.requestedRefresh=refresh;
    plz_link.flips=0;
    plz_link.settled=(plz_output_sample){0};
}

// Only call after the exact 64-bit marker retires. A mode acknowledgement
// can precede the HDMI change by several frames. Bound driver traffic.
static void plz_output_retired(uint64_t token,uint64_t marker,int64_t pts){
    int observe=0;
    if(plz_link.requested && !plz_link.configureRc && plz_link.flips<32){
        unsigned n=++plz_link.flips;
        observe=n==1 || n==2 || n==8 || n==32;
    }
    // A paused redraw cannot confirm a new sample. It still counts
    // towards the timeout for a later sample that never reached VideoOut.
    int fresh=token && token!=plz_link.probe.token;
    if(!fresh)pleazyng_dv_sequence_flip(0,pts,marker,NULL,NULL,NULL);
    if(!fresh && !observe)return;
    plz_output_sample after=plz_begin_link_read();
    // Pausing or redrawing the UI may resubmit a source picture. Keep
    // the readings from its original flip, including a one-shot carrier.
    if(fresh){
        plz_link.probe=(plz_probe_link){plz_before,after,token,marker};
        pleazyng_dv_sequence_flip(token,pts,marker,&plz_before,&after,plz_read_matched_edid);
    }
    if(observe){
        plz_link.settled=after;
        if(!after.portRc && (after.modeRc || after.mode.refresh==after.portRefresh) &&
           plz_refresh_millihz(after.portRefresh)){
            g_agc_dev.current_refresh_rate=(int)after.portRefresh;
            g_agc_dev.is_120hz=after.portRefresh==13;
        }
    }
}
plz_link_report pleazyng_videoout_link(void){
    plz_link_report report=plz_link;
    report.active=plz_read_output();
    return report;
}

static void plz_refresh_owner(void){
    if(!pleazyng_dv_owner_requested())return;
    plz_output_sample active=plz_begin_link_read();
    pleazyng_dv_poll_owner(g_agc_dev.video_handle,&active,plz_read_matched_edid);
}
