// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_videoout_owner.hpp"
#include "edid.hpp"
#include <cassert>
#include <cstdio>

using namespace plzdv;
static auto edid=fixture::standard();
static unsigned claims,returns,inspections;
static int inspectRc;
static bool readFailed,changedDuringRead,refreshDuringRead;
static bool reject,disconnect;
static plz_dv_snapshot offer{};

static int inspect(void*,int32_t handle,plz_dv_snapshot *out){
    assert(handle==42);
    ++inspections;
    if(inspectRc)return inspectRc;
    *out=offer;
    return 0;
}
static int claim(void*,uint64_t generation){
    assert(generation==offer.generation);
    ++claims;
    if(disconnect)pleazyng_dv_invalidate_videoout(generation);
    return reject?-1:0;
}
static int query(void*,uint64_t,uint8_t*,uint8_t*,unsigned){
    assert(false); // no attempt here is allowed to reach the transmitter
    return -1;
}
static void restore(void*,uint64_t generation,int clean){
    assert(generation==offer.generation && !clean && !pleazyng_dv_allow_modeset());
    ++returns;
}
static int readSink(uint8_t *reply){
    if(readFailed)return PLZ_EDID_READ_FAILED;
    if(changedDuringRead)return PLZ_EDID_LINK_CHANGED;
    if(refreshDuringRead)pleazyng_dv_refresh_videoout();
    *reply=2;
    std::copy(edid.begin(),edid.end(),reply+1);
    return PLZ_EDID_READ;
}

int main(){
    plz_dv_owner owner{PLZ_OWNER_ABI,sizeof(plz_dv_owner),nullptr,inspect,claim,query,restore};
    auto bad=owner;
    bad.bytes--;
    assert(!pleazyng_dv_bind_videoout(&bad));
    bad=owner;
    bad.claim=nullptr;
    assert(!pleazyng_dv_bind_videoout(&bad) && !icc::platform.load());
    assert(pleazyng_dv_bind_videoout(&owner) && !pleazyng_dv_bind_videoout(&owner));
    auto& port=*icc::platform.load();
    auto tv=parseEdid(edid.data(),edid.size());
    offer.edid_bytes=tv.edid.size();
    std::copy(tv.edid.begin(),tv.edid.end(),offer.edid);
    offer.vic=97;
    plz_output_sample mode{};
    mode.width=3840;mode.height=2160;mode.mode.resolution=12;
    mode.mode.size=sizeof(mode.mode);mode.mode.refresh=mode.portRefresh=3;
    mode.dynamicRange=1;
    auto poll=[&]{
        ++offer.generation;
        pleazyng_dv_refresh_videoout();
        assert(pleazyng_dv_owner_requested());
        pleazyng_dv_poll_owner(42,&mode,readSink);
        assert(!pleazyng_dv_owner_requested());
        return port.autoReady();
    };
    for(unsigned bit=1;bit<=PLZ_OWNER_REQUIRED;bit<<=1){
        offer.properties=PLZ_OWNER_REQUIRED^bit;
        assert(!poll());
    }
    offer.properties=PLZ_OWNER_REQUIRED;
    offer.edid[32]^=1;
    assert(!poll());
    offer.edid[32]^=1;
    mode.dynamicRange=2;
    assert(!poll());
    mode.dynamicRange=1;
    auto boundary=[&]{
        if(pleazyng_dv_owner_requested())pleazyng_dv_poll_owner(42,&mode,readSink);
        return port.autoReady();
    };
    auto repeat=[&]{pleazyng_dv_refresh_videoout();return boundary();};
    // A first inspection can reject a newer generation before publish().
    // Corrected properties or EDID must carry a new generation too.
    offer.edid[32]^=1;
    assert(!poll());
    offer.edid[32]^=1;
    assert(!repeat());
    offer.properties^=PLZ_OWNER_NO_CSC;
    assert(!poll());
    offer.properties=PLZ_OWNER_REQUIRED;
    assert(!repeat());
    assert(poll() && repeat() && repeat());
    refreshDuringRead=true;
    assert(!repeat() && pleazyng_dv_owner_requested() && !claims);
    refreshDuringRead=false;
    assert(boundary() && !pleazyng_dv_owner_requested());
    // A never-published offer must also expire when EDID retries run out.
    ++offer.generation;
    readFailed=true;
    assert(!repeat());
    for(int i=0;i<128;++i) assert(!boundary());
    readFailed=false;
    assert(!repeat() && poll());
    changedDuringRead=true;
    assert(!poll());
    changedDuringRead=false;
    // A clean read of the same generation must not revive the offer,
    // even if the change was seen on its first inspection.
    assert(!repeat() && !port.autoReady() && !claims && poll());
    inspectRc=-EAGAIN;
    assert(!repeat());
    inspectRc=-EBUSY;
    assert(!boundary());
    inspectRc=0;
    readFailed=true;
    assert(!boundary() && !boundary());
    readFailed=false;
    for(int i=0;i<3;i++)assert(!boundary());
    assert(boundary() && port.available(tv,mode)==offer.generation);
    mode.portRefresh=4;
    assert(!repeat());
    mode.portRefresh=3;
    assert(boundary());
    // Backoff stops on persistent failure. An identical generation must
    // never revive after an explicit withdrawal or changed HDMI state.
    const auto before=inspections;
    inspectRc=-EBUSY;
    assert(!repeat());
    for(int i=0;i<128;i++)assert(!boundary());
    assert(inspections==before+7);
    inspectRc=0;
    assert(!repeat() && poll());
    mode.mode.depth++;
    assert(!repeat());
    mode.mode.depth--;
    assert(!repeat() && poll());
    offer.edid[32]^=1;
    assert(!repeat());
    offer.edid[32]^=1;
    assert(!repeat() && poll());
    assert(pleazyng_dv_allow_modeset() && !port.autoReady() && !repeat());
    assert(poll());
    pleazyng_dv_invalidate_videoout(offer.generation);
    assert(!port.autoReady() && !claims && !repeat());
    reject=true;
    assert(poll());
    icc::Hardware denied(port,offer.generation);
    assert(denied.claimMuted(tv,97)==Converter::Unknown);
    assert(claims==1 && !returns && !port.autoReady() && !repeat());
    reject=false;disconnect=true;
    assert(poll());
    icc::Hardware lost(port,offer.generation);
    assert(lost.claimMuted(tv,97)==Converter::Unknown);
    assert(claims==2 && returns==1 && !port.autoReady());
    disconnect=false;
    assert(poll());
    auto lease=port.reserve(tv,97,offer.generation);
    assert(lease.eligible() && !pleazyng_dv_allow_modeset());
    assert(!repeat() && port.current(lease.generation));
    port.restore(lease.generation,false);
    assert(!boundary());
    assert(returns==2 && pleazyng_dv_allow_modeset());
    for(unsigned token:{1u,4u,6u,2u,3u}){
        mode.mode.refresh=mode.portRefresh=token;
        offer.vic=plz_output_vic(&mode);
        edid[133]=uint8_t(offer.vic);
        fixture::fix(edid);
        std::copy(edid.begin(),edid.end(),offer.edid);
        assert(poll() && repeat());
        auto live=parseEdid(edid.data(),edid.size());
        assert(port.available(live,mode)==offer.generation);
        auto changed=mode;
        changed.mode.depth++;
        assert(!port.available(live,changed));
        changed=mode;
        changed.mode.range++;
        assert(!port.available(live,changed));
        if(offer.vic==93){
            changed=mode;
            changed.mode.refresh=changed.portRefresh=token==1?4:1;
            assert(plz_output_vic(&changed)==offer.vic && !port.available(live,changed));
        }
    }
    puts("VideoOut owner checked live sink, mode, claim, withdrawal, revocation and handback");
}
