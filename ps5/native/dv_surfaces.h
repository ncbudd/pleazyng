// SPDX-License-Identifier: GPL-3.0-or-later
// Render-thread only. A separate, opt-in SDR set leaves the normal GPU
// surfaces untouched, including when the registration call is refused.
#pragma once
enum { PLZ_DV_FIRST=2, PLZ_DV_SET=1 };
#define PLZ_DV_POOL_BYTES(n) ((size_t)(n) * PLZ_DV_STRIDE)
static struct {
    uint8_t *base;
    int64_t offset;
    int registered,front,candidate,pending;
    unsigned count;
} plz_surface;

static const uint32_t *plz_displayed_surface(int fallback){
    if(plz_surface.front)
        return (const uint32_t *)(plz_surface.base+(size_t)(plz_surface.front-PLZ_DV_FIRST)*PLZ_DV_STRIDE);
    return (const uint32_t *)g_agc_dev.scanout_buffers[fallback];
}

static void plz_free_surfaces(void){
    if(!plz_surface.base)return;
    size_t bytes=PLZ_DV_POOL_BYTES(plz_surface.count);
    if(sceKernelMunmap(plz_surface.base,bytes))return;
    sceKernelReleaseDirectMemory(plz_surface.offset,bytes);
    plz_surface.base=NULL;
    plz_surface.count=0;
}
static int plz_add_surfaces(unsigned count){
    size_t bytes=PLZ_DV_POOL_BYTES(count);
    int64_t offset=-1;
    int rc=sceKernelAllocateDirectMemory(0,INT64_C(16)*1024*1024*1024,bytes,
                                         EVO_AGC_DIRECT_MEM_ALIGN,EVO_AGC_DIRECT_MEM_TYPE,&offset);
    if(rc || offset<0)return rc?rc:-1;
    void *base=NULL;
    rc=sceKernelMapDirectMemory(&base,bytes,EVO_AGC_MAP_PROTECTION,0,
                                 offset,EVO_AGC_DIRECT_MEM_ALIGN);
    if(rc || !base){
        sceKernelReleaseDirectMemory(offset,bytes);
        return rc?rc:-2;
    }
    plz_surface.base=base;
    plz_surface.offset=offset;
    plz_surface.count=count;
    if((uintptr_t)base&(EVO_AGC_DIRECT_MEM_ALIGN-1))return -3;
    evo_video_buffer_t slots[PLZ_DV_SURFACES]={0};
    for(unsigned i=0;i<count;++i)
        slots[i]=(evo_video_buffer_t){plz_surface.base+i*PLZ_DV_STRIDE,NULL,NULL,NULL};
    evo_video_attribute_t attr={0};
    sceVideoOutSetBufferAttribute2(&attr,EVO_AGC_VIDEO_FORMAT_SDR,0,3840,2160,0,0,0);
    rc=sceVideoOutRegisterBuffers2(g_agc_dev.video_handle,PLZ_DV_SET,PLZ_DV_FIRST,
                                   slots,(int)count,&attr,0,NULL);
    if(!rc)plz_surface.registered=1;
    return rc;
}
static void plz_update_surfaces(void){
    plz_surface.candidate=0;
    if(!pleazyng_dv_bridge_active() && !plz_surface.base)return;
    int request=pleazyng_dv_direct_requested();
    if(request==PLZ_DV_DIRECT_ATTEMPTED)return;
    if(request==PLZ_DV_DIRECT_OFF){
        if(!plz_surface.base || plz_surface.front || plz_surface.pending || !pleazyng_dv_direct_idle())return;
        if(plz_surface.registered && sceVideoOutUnregisterBuffers(g_agc_dev.video_handle,PLZ_DV_SET))return;
        plz_surface.registered=0;
        plz_free_surfaces();
        return;
    }
    if(plz_surface.registered){
        // A new session may start before an ordinary flip retires the old front.
        pleazyng_dv_direct_offer(plz_surface.base,0,plz_surface.count);
        return;
    }
    if(plz_surface.base || !g_agc_dev.initialized || g_agc_dev.is_hdr ||
       g_agc_dev.width!=3840 || g_agc_dev.height!=2160)return;
    int rc=-4;
    if(nt_stores_enabled() && scanout_tiled_bytes()<=PLZ_DV_STRIDE){
        rc=plz_add_surfaces(PLZ_DV_SURFACES);
        if(rc){
            plz_free_surfaces();
            // A failed unmap must never be hidden behind a replacement.
            if(!plz_surface.base)rc=plz_add_surfaces(PLZ_DV_BASE_SURFACES);
            if(rc)plz_free_surfaces();
        }
    }
    pleazyng_dv_direct_offer(rc?NULL:plz_surface.base,rc,plz_surface.count);
}
static void plz_surface_retired(void){
    if(!plz_surface.registered)return;
    plz_surface.front=plz_surface.pending;
    plz_surface.pending=0;
    pleazyng_dv_direct_flip(1);
}
static void plz_surface_closed(void){
    // Called after VideoOutClose. Never free a mapping with a producer
    // still writing to it, even during process teardown.
    if(plz_surface.registered){
        plz_surface.front=plz_surface.pending=plz_surface.registered=0;
        pleazyng_dv_direct_flip(-1);
    }
    if(plz_surface.base && pleazyng_dv_direct_idle())plz_free_surfaces();
}
static void plz_select_surface(const uint32_t *tiled,size_t bytes){
    if(plz_surface.registered){
        for(unsigned i=0;i<plz_surface.count;i++){
            if((const uint8_t*)tiled==plz_surface.base+i*PLZ_DV_STRIDE){
                plz_surface.candidate=PLZ_DV_FIRST+i;
                return;
            }
        }
    }
    plz_write_analyzer_frame(tiled,bytes);
}
