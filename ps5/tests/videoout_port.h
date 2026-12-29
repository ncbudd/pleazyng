// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the prepared renderer itself with a scripted display port.
// Unused console entry points are discarded at link time.
#include "media/src/evo_agc_runtime.c"
#include <assert.h>

static uint64_t completed;
static int result;

// Return byte fixtures independently of the production C structure. FW 13.60
// main bus layout, with synthetic colour fields. Port responses model the
// reported 14.42 HDR on/off states. These are separate observations.
static unsigned loads,modeCalls,capsCalls,refresh=3,resolution=12,portRate=3,range=2;
static int failMode,failCaps,failPort,shortMode,missing,configRc,flipRc,attributeRc;
static uint64_t configured,attributeFormat;
static int get_mode(uint64_t bus,void *out){
    assert(bus==0x7000);
    uint8_t *raw=out;
    for(int i=0;i<32;++i)assert(!raw[i]);
    raw[0]=shortMode?24:32;
    raw[4]=0x11;raw[5]=0x22;raw[6]=0x33;raw[7]=0x44;
    raw[8]=refresh;raw[16]=resolution;
    ++modeCalls;
    return failMode;
}
static int get_caps(int32_t port,uint64_t *info,size_t bytes){
    assert(port==42 && bytes==8 && !*info);
    *info=range==2?0x181:0x101;
    ++capsCalls;
    return failCaps;
}
static const uint8_t *live_edid;
static int get_edid(void *out,size_t bytes){
    assert(bytes==513);
    ((uint8_t*)out)[0]=2;
    if(live_edid)memcpy((uint8_t*)out+1,live_edid,256);
    return 0;
}
int sceKernelLoadStartModule(const char *path,size_t n,const void *argv,unsigned flags,void *opt,int *rc){
    assert(!n && !argv && !flags && !opt && rc);
    ++loads;
    if(!strcmp(path,"libSceVideoOut.sprx"))return -1;
    assert(!strcmp(path,"/system/common/lib/libSceVideoOut.sprx"));
    return 9;
}
int sceKernelDlsym(int module,const char *name,void **resultPtr){
    assert(module==9);
    if(missing)return -1;
    if(!strcmp(name,"W0iQAbGaTBg"))*resultPtr=get_mode;
    else if(!strcmp(name,"kGVLc3htQE8"))*resultPtr=get_caps;
    else if(!strcmp(name,"sceVideoOutGetHdmiRawEdid_"))*resultPtr=get_edid;
    else return -1;
    return 0;
}
int32_t sceVideoOutGetOutputStatus(int32_t handle,evo_vo_output_status *out){
    assert(handle==42);
    out->dynamic_range=range;out->refresh_rate=portRate;
    out->flags=range==2;
    return failPort;
}
int32_t sceVideoOutGetResolutionStatus(int32_t handle,evo_vo_resolution_status *out){
    assert(handle==42);
    out->refresh_rate=portRate;
    out->full_width=resolution==12?3840:1920;
    out->full_height=resolution==12?2160:1080;
    return failPort;
}
int32_t sceVideoOutSubmitFlip(int32_t handle,int32_t index,int32_t mode,int64_t marker){
    assert(handle==42 && index==g_agc_dev.active_backbuffer && mode==1 && marker==g_agc_dev.flip_arg);
    return flipRc;
}
int32_t sceVideoOutConfigureOutput(int32_t handle,uint64_t mode,const void *options,const void *r,uint64_t n){
    assert(handle==42 && !options && !r && !n);
    configured=mode;
    return configRc;
}
void sceVideoOutSetBufferAttribute2(void *attr,uint64_t format,uint32_t tiling,uint32_t width,
                                    uint32_t height,uint64_t opt,uint32_t r,uint64_t n){
    assert(attr && width==3840 && height==2160 && !tiling && !opt && !r && !n);
    attributeFormat=format;
}
int32_t sceVideoOutSubmitChangeBufferAttribute2(int32_t handle,int32_t set,const void *attr,const void *option){
    assert(handle==42 && !set && attr && !option);
    return attributeRc;
}
int sceKernelUsleep(unsigned int us){(void)us;assert(0);return 0;}
void evo_boot_log_flush(void){}
static int busy;
int32_t sceVideoOutUnregisterBuffers(int32_t handle,int32_t set){
    assert(handle==42 && set==0 && busy);
    busy=0;
    return (int32_t)0x80290009;
}
int32_t sceVideoOutRegisterBuffers2(int32_t handle,int32_t set,int32_t start,void *buffers,int32_t count,
                                    void *attr,int32_t opt,void *reserved){
    (void)handle;(void)set;(void)start;(void)buffers;(void)count;(void)attr;(void)opt;(void)reserved;abort();
}

int32_t sceVideoOutGetFlipStatus(int32_t handle,void *status){
    assert(handle==42);
    ((uint64_t*)status)[3]=completed;
    return result;
}
void evo_boot_log(const char *fmt,...){(void)fmt;}
