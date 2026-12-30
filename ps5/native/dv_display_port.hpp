// SPDX-License-Identifier: GPL-3.0-or-later
// Driver side of the onboard controller. A port owning the display and ICC
// can publish one qualified link and share its controller arbiter with the
// rest of the platform. These are Pleazyng interfaces, not Sony exports.
#pragma once
#include "dv_icc.hpp"
#include "videoout_mode.h"
#include <mutex>

namespace plzdv::icc {
struct Link {
    // Monotonic even for an unplug/replug with an identical EDID.
    uint64_t generation=0;
    Converter chip=Converter::Unknown;
    unsigned vic=0,depth=0;
    bool rgb=false,fullRange=false,sdr=false,tmds=false;
    bool vrr=false,dither=false,scaled=false,colourProcessing=false,overlays=false;
    bool eligible()const{
        return generation && chip==Converter::Flava3 && videoOutUhd(vic) &&
               depth==8 && rgb && fullRange && sdr && tmds &&
               !vrr && !dither && !scaled && !colourProcessing && !overlays;
    }
};

// This gate must be shared by every sender and the normal receive handler.
// The interrupt handler defers mailbox service while the polled owner holds
// the gate. poison blocks reuse until the platform has reset the channel.
class Arbiter {
    std::atomic_flag busy=ATOMIC_FLAG_INIT;
    std::atomic<bool> poisoned{false};
    uint16_t next;
    volatile Page& page;
    volatile Signals& signals;
public:
    Arbiter(volatile Page& data,volatile Signals& bell,uint16_t first):
        next(first),page(data),signals(bell){}
    bool tryAcquire(Channel& channel){
        if(busy.test_and_set(std::memory_order_acquire))return false;
        if(poisoned.load()){
            busy.clear(std::memory_order_release);
            return false;
        }
        channel={&page,&signals,next++};
        return true;
    }
    void relinquish(bool synced){
        if(!synced)poisoned.store(true);
        busy.clear(std::memory_order_release);
    }
    bool faulted()const{return poisoned.load();}
    // Only the controller owner can reinitialize after draining late packets.
    bool resetAfterDrain(uint16_t first){
        if(busy.test_and_set(std::memory_order_acquire))return false;
        const bool clear=!page.tx.written && !page.rx.written && !signals.status;
        if(clear){next=first;poisoned.store(false);}
        busy.clear(std::memory_order_release);
        return clear;
    }
};

class DisplayArbiter final : public Platform {
public:
    using Notify=void(*)(void*,const uint8_t*,size_t);
    using Claim=bool(*)(void*,uint64_t);
    using Return=void(*)(void*,uint64_t,bool);
private:
    Arbiter *bus=nullptr;
    Query query=nullptr;
    bool legacy=false;
    unsigned dmVersion=0;
    void *context;
    Notify forward;
    Return handback;
    Claim claim=nullptr;
    std::mutex policy;
    Link link{};
    std::optional<plz_output_sample> mode;
    std::array<uint8_t,512> edid{};
    size_t length=0;
    uint64_t held=0;
    bool rechecking=false;
    std::atomic<uint64_t> online{0},retiredThrough{0};
public:
    DisplayArbiter(Arbiter& controller,void *cookie,Notify enqueue,Return restore):
        bus(&controller),context(cookie),forward(enqueue),handback(restore){}
    // The owner retains interrupt, notification and transaction ID handling.
    DisplayArbiter(Query submit,void *cookie,Return restore,Claim take=nullptr):
        query(submit),context(cookie),forward(nullptr),handback(restore),claim(take){}
    bool managed()const{return query!=nullptr;}
private:
    bool matches(const Sink& tv,unsigned vic,bool inUse=false){
        return (!held || inUse) && current(link.generation) && link.eligible() && tv.allowsController(vic) &&
               legacy==tv.legacy() && dmVersion==tv.dmVersion && vic==link.vic &&
               tv.edid.size()==length && std::equal(tv.edid.begin(),tv.edid.end(),edid.begin());
    }
    // Call from the modeset owner after validating the *actual* output.
    // While held, defer ordinary colour, ALLM, VRR and modeset operations.
public:
    bool publish(const Link& fresh,const Sink& sink,const plz_output_sample *active=nullptr){
        std::lock_guard<std::mutex> lock(policy);
        // Only a redundant inspection may resume an unused offer. Never
        // recycle a generation on a modeset, failed claim or handback.
        const bool resume=rechecking;
        rechecking=false;
        if(!fresh.generation || fresh.generation<link.generation)return false;
        if(fresh.generation==link.generation){
            if(!resume || held || !mode || !active || !plz_same_timing(&*mode,active) ||
               !fresh.eligible() || fresh.vic!=link.vic || !sink.allowsController(fresh.vic) ||
               legacy!=sink.legacy() || dmVersion!=sink.dmVersion || length!=sink.edid.size() ||
               !std::equal(sink.edid.begin(),sink.edid.end(),edid.begin()))return false;
            online.store(fresh.generation);
            return current(fresh.generation);
        }
        online.store(0);
        if(held)return false;
        link=fresh;
        if(!fresh.eligible() || !sink.allowsController(fresh.vic) || !handback ||
           (!query && (!bus || !forward || bus->faulted())) ||
           sink.edid.empty() || sink.edid.size()>edid.size())return false;
        const auto actual=parseEdid(sink.edid.data(),sink.edid.size());
        if(!actual.allowsController(fresh.vic) || actual.status!=sink.status ||
           actual.dmVersion!=sink.dmVersion)return false;
        legacy=actual.legacy();
        dmVersion=actual.dmVersion;
        length=sink.edid.size();
        std::copy_n(sink.edid.data(),length,edid.data());
        // Only the display owner queries VideoOut. A decoder must never
        // read a render-thread handle or initialize system queries itself.
        mode.reset();
        if(active){
            if(plz_output_vic(active)!=fresh.vic || active->dynamicRange!=1 || (active->flags&1))return false;
            mode=*active;
        }
        online.store(link.generation);
        return current(link.generation);
    }
    // Called immediately by hotplug. The mappings stay pinned through finish.
    void invalidate(uint64_t generation){
        auto old=retiredThrough.load();
        while(generation>old && !retiredThrough.compare_exchange_weak(old,generation)){}
        online.compare_exchange_strong(generation,0);
    }
    // Atomic withdraw before an ordinary modeset. False means the owner
    // must wait for handback. Hotplug never waits for the player lock.
    bool withdraw(bool inspectOnly=false){
        std::lock_guard<std::mutex> lock(policy);
        if(held)return false;
        rechecking=inspectOnly && (rechecking || current(link.generation));
        online.store(0);
        return true;
    }
    // Manual playback and test bars take a fresh VideoOut sample. The
    // same VIC can describe multiple refresh rates (23.976 and 24 Hz).
    uint64_t available(const Sink& tv,const plz_output_sample& active){
        std::unique_lock<std::mutex> lock(policy,std::try_to_lock);
        if(!lock || active.dynamicRange!=1 || (active.flags&1) ||
           (mode && !plz_same_timing(&*mode,&active)))return 0;
        return matches(tv,plz_output_vic(&active))?link.generation:0;
    }
    // A session may be armed before claim. Submission additionally
    // requires that the same display is still held by that generation.
    bool sessionMatches(uint64_t generation,const Sink& tv,const plz_output_sample& active,bool submitted){
        std::unique_lock<std::mutex> lock(policy,std::try_to_lock);
        return lock && generation && generation==link.generation &&
               (!submitted || held==generation) && (!mode || plz_same_timing(&*mode,&active)) &&
               matches(tv,plz_output_vic(&active),true);
    }
    bool autoReady(){
        std::unique_lock<std::mutex> lock(policy,std::try_to_lock);
        return lock && mode && !held && current(link.generation);
    }
    uint64_t candidate(Sink& tv,plz_output_sample& active){
        std::unique_lock<std::mutex> lock(policy,std::try_to_lock);
        if(!lock || !mode || held || !current(link.generation))return 0;
        tv=parseEdid(edid.data(),length);
        if(!matches(tv,link.vic))return 0;
        active=*mode;
        return link.generation;
    }
    Lease reserve(const Sink& tv,unsigned vic,uint64_t expected=0)override{
        std::unique_lock<std::mutex> lock(policy,std::try_to_lock);
        if(!lock || (expected && link.generation!=expected) || !matches(tv,vic))return {};
        // The offer is advisory. Require the display owner's exclusive
        // reservation immediately before the first controller operation.
        if(claim && !claim(context,link.generation)){
            online.store(0);
            return {};
        }
        // A hotplug racing a successful claim is caught by claimMuted's
        // current() check. Return the lease so the owner gets its handback.
        held=link.generation;
        return {held,link.chip,true,true,true,true};
    }
    bool current(uint64_t generation)override{
        return generation && generation==online.load() && generation>retiredThrough.load() && (query || (bus && !bus->faulted()));
    }
    bool begin(uint64_t generation,Channel& channel)override{
        std::unique_lock<std::mutex> lock(policy,std::try_to_lock);
        if(!lock || held!=generation || !current(generation))return false;
        if(!query)return bus && bus->tryAcquire(channel);
        channel={nullptr,nullptr,0,query,context};
        return true;
    }
    void finish(bool synchronized)override{
        if(bus)bus->relinquish(synchronized);
        else if(!synchronized)online.store(0); // require driver recovery and a new generation
    }
    void notification(const uint8_t *bytes,size_t n)override{
        // Never swallow system events. Force immediate invalidation on an
        // HDMI unplug, a new EDID or a firmware mute before forwarding.
        if(n>=14 && bytes[1]==16 && (bytes[13]==1 || bytes[13]==2 || bytes[13]==4))online.store(0);
        if(forward)forward(context,bytes,n);
    }
    void restore(uint64_t generation,bool clean)override{
        {
            std::lock_guard<std::mutex> lock(policy);
            if(!held || generation!=held)return;
            clean=clean && current(generation);
            online.store(0);
        }
        // The host queues an ordinary modeset even on a successful clear.
        // A new publish is necessary after handback.
        handback(context,generation,clean);
        // Keep ordinary modesets and replacement offers blocked until
        // the driver has queued its restoration, even on a dirty exit.
        std::lock_guard<std::mutex> lock(policy);
        held=0;
    }
};
// A platform port registers a process-lifetime owner during startup. The
// console app cannot claim a live system driver's resources on its own.
inline std::atomic<DisplayArbiter*> platform{nullptr};
inline bool install(DisplayArbiter& owner){
    DisplayArbiter *empty=nullptr;
    return platform.compare_exchange_strong(empty,&owner);
}
}
