// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "dv_display_port.hpp"
#include "dv_owner.h"
#include "dv_output.h"
#include <cerrno>
#include <new>

namespace plzdv::icc {
class VideoOutOwner {
    plz_dv_owner api{};
    std::optional<DisplayArbiter> service;
    std::mutex binding;
    std::atomic<bool> ready{false},requested{false};
    // Renderer-only. Do not read the hardware on every flip while a mode
    // settles. Explicit driver events take priority over delayed retries.
    unsigned attempts=0,waitFrames=0;
    bool retryDue=false;
    void retry(){
        if(attempts<6)waitFrames=1u<<attempts++;
        else service->withdraw();
    }

    static void restore(void *self,uint64_t generation,bool clean){
        auto& owner=*static_cast<VideoOutOwner*>(self);
        owner.api.restore(owner.api.context,generation,clean);
        owner.refresh();
    }
    static bool claim(void *self,uint64_t generation){
        auto& driver=static_cast<VideoOutOwner*>(self)->api;
        return !driver.claim(driver.context,generation);
    }
    static int query(void *self,uint64_t generation,uint8_t *tx,uint8_t *rx,unsigned budget){
        auto& driver=static_cast<VideoOutOwner*>(self)->api;
        return driver.query(driver.context,generation,tx,rx,budget);
    }
public:
    bool bind(const plz_dv_owner *driver){
        if(!driver || driver->version!=PLZ_OWNER_ABI || driver->bytes!=sizeof(*driver) ||
           !driver->inspect || !driver->claim || !driver->query || !driver->restore)return false;
        std::lock_guard<std::mutex> guard(binding);
        if(ready.load())return false;
        api=*driver;
        auto& port=service.emplace(query,this,restore,claim);
        if(!install(port)){service.reset();return false;}
        ready.store(true);
        refresh();
        return true;
    }
    void invalidate(uint64_t generation){
        // A directly installed controller has no managed callback table.
        // Hotplug must revoke the same port the decoder can reserve.
        auto *port=platform.load();
        if(port && generation)port->invalidate(generation);
    }
    void refresh(){if(ready.load())requested.store(true);}
    bool pending(){
        if(requested.load())return true;
        if(waitFrames && !--waitFrames)retryDue=true;
        return retryDue;
    }
    // Called only at a renderer boundary. A fresh driver offer alone cannot
    // establish what the existing VideoOut port is actually scanning out.
    void poll(int32_t handle,const plz_output_sample *mode,int (*readEdid)(uint8_t *)){
        if(requested.exchange(false)){attempts=0;waitFrames=0;}
        else if(!retryDue)return;
        retryDue=false;
        // A held lease schedules a fresh inspection at handback.
        if(!service->withdraw(true))return;
        if(handle<0 || !mode || !readEdid){service->withdraw();return;}
        const unsigned vic=plz_output_vic(mode);
        if(!vic){retry();return;}
        if(!videoOutUhd(vic) || mode->dynamicRange!=1 || (mode->flags&1)){
            service->withdraw();return;
        }
        plz_dv_snapshot fresh{};
        int rc=api.inspect(api.context,handle,&fresh);
        if(rc==-EAGAIN || rc==-EBUSY){retry();return;}
        if(rc || !fresh.generation){service->withdraw();return;}
        // A rejected snapshot can be newer than the last published link.
        // Retire it too, so corrected data cannot reuse a stale generation.
        auto reject=[&]{
            service->invalidate(fresh.generation);
            service->withdraw();
        };
        if(fresh.properties!=PLZ_OWNER_REQUIRED || fresh.vic!=vic ||
           !fresh.edid_bytes || fresh.edid_bytes>sizeof(fresh.edid)){
            reject();return;
        }
        uint8_t reply[PLZ_VIDEOOUT_EDID_BYTES]{};
        rc=readEdid(reply);
        // A display refresh can arrive while the blocking EDID read runs.
        // Keep the port withdrawn until the new request is inspected. A
        // transient failure may reuse a generation only during backoff.
        if(rc==PLZ_EDID_READ_FAILED){
            if(attempts>=6)reject();
            else retry();
            return;
        }
        if(rc!=PLZ_EDID_READ){reject();return;}
        try{
            const Sink tv=parseVideoOutEdid(reply,sizeof(reply));
            if(!tv.allowsController(vic) || tv.edid.size()!=fresh.edid_bytes ||
               !std::equal(tv.edid.begin(),tv.edid.end(),fresh.edid)){
                reject();return;
            }
            if(requested.load())return;
            service->publish({fresh.generation,Converter::Flava3,vic,8,true,true,true,true},tv,mode);
        }catch(const std::bad_alloc&){service->withdraw();}
    }
    bool modeset(){
        auto *port=platform.load();
        if(!port)return true;
        if(!port->withdraw())return false;
        // Managed owners inspect again on a renderer boundary. Direct
        // owners publish their own fresh generation when the mode settles.
        refresh();
        return true;
    }
};
inline VideoOutOwner videoOwner;
}

extern "C" int pleazyng_dv_bind_videoout(const plz_dv_owner *api){
    return plzdv::icc::videoOwner.bind(api);
}
extern "C" void pleazyng_dv_invalidate_videoout(uint64_t gen){
    plzdv::icc::videoOwner.invalidate(gen);
}
extern "C" void pleazyng_dv_refresh_videoout(){plzdv::icc::videoOwner.refresh();}
extern "C" int pleazyng_dv_owner_requested(){return plzdv::icc::videoOwner.pending();}
extern "C" void pleazyng_dv_poll_owner(int32_t handle,const plz_output_sample *mode,int (*edid)(uint8_t*)){
    plzdv::icc::videoOwner.poll(handle,mode,edid);
}
extern "C" int pleazyng_dv_allow_modeset(){return plzdv::icc::videoOwner.modeset();}
