// SPDX-License-Identifier: GPL-3.0-or-later
// Real player path from live VideoOut polling through controller handback.
// The only substitute is the display driver and its independent test EDID.
#include "../native/dv_sony_owner.hpp"
#include "../native/dv_videoout_owner.hpp"
#include "edid.hpp"
#ifdef PLZ_QUERY_REFERENCE
#include "icc_query_peer.hpp"
#endif
#include <cassert>
#include <cstdio>

using namespace plzdv;
using sony::State;

namespace {
auto edid=fixture::standard();
plz_dv_snapshot snapshot{};
unsigned queries=0,claims=0,returns=0;
bool clean=false;
enum class Response { Unsupported, Busy, Empty, RejectPacket, ReadByte, ReadBlock, ReadReply,
                      ReplayMute, ReplayReveal, RefuseReveal, WrapAtStop, ReplayClear, Accept };
Response response=Response::Unsupported;
#ifdef PLZ_QUERY_REFERENCE
FlavaRehearsal receiver;
#endif

int readSink(uint8_t *out){
    out[0]=2;
    std::copy(edid.begin(),edid.end(),out+1);
    return PLZ_EDID_READ;
}
int inspect(void*,int32_t handle,plz_dv_snapshot *out){
    assert(handle==42);
    *out=snapshot;
    return 0;
}
int claim(void*,uint64_t generation){
    assert(generation && generation==snapshot.generation);
#ifdef PLZ_QUERY_REFERENCE
    if(response==Response::Accept)
        fixture::connectQuery(receiver,parseEdid(snapshot.edid,snapshot.edid_bytes),snapshot.vic);
#endif
    ++claims;
    return 0;
}
int query(void*,uint64_t generation,uint8_t *tx,uint8_t *rx,unsigned budget){
    assert(generation==snapshot.generation && budget>0 && queries<5);
    // A synthetic display driver must see the exact command issued for
    // each phase. A mode change or an ALLM toggle cannot satisfy the test.
    const auto index=queries++;
    const HdmiCommand expected=(index==1 || index==4)
        ? *HdmiCommand::make(Converter::Flava3,97,index==1)
        : HdmiCommand::muteFlava(index!=2);
    assert(std::equal(expected.bytes(),expected.bytes()+expected.size(),tx));
#ifdef PLZ_QUERY_REFERENCE
    if(response==Response::Accept){
        const int rc=test_query(tx,rx,0);
        assert(receiver.enabled==(index>=1 && index<=3));
        assert(receiver.revealed==(index>=2));
        return rc;
    }
#endif
    if(response==Response::Unsupported || (index==1 && response==Response::RejectPacket))
        return -ENOTSUP;
    if(response==Response::Busy)return -EBUSY;
    if(response==Response::Empty)return 0; // No reply despite apparent ioctl success.
    // Test-only managed transport, using the same envelope as the mailbox test.
    // A driver with a stuck transaction counter can give the packet
    // command a checksum-valid request but return the previous mute ACK.
    unsigned step=index;
    if((index==1 && response==Response::ReplayMute) ||
       (index==2 && response==Response::ReplayReveal))step=0;
    if(index>=3 && response==Response::WrapAtStop)step-=3;
    if(index==4 && response==Response::ReplayClear)step=3;
    const uint16_t id=uint16_t(0xfffe + step);
    const icc::Request request(expected,id);
    std::copy_n(request.bytes.data(),request.size,tx);
    rx[0]=0x42;rx[1]=0x10;rx[3]=0x40;rx[4]=3;
    icc::write16(rx+6,id);
    icc::write16(rx+8,32);
    // Model the two 14.22 diagnostic types with valid framing and a
    // matching ID. Neither a substituted query nor its reply proves that
    // the setup command was sent to the display.
    if(index==1 && (response==Response::ReadByte || response==Response::ReadBlock)){
        std::fill(tx+12,tx+request.size,0);
        icc::write16(tx+2,response==Response::ReadByte?0x100:0x101);
        icc::write16(tx+8,32);
        icc::write16(tx+10,icc::sum(tx,32));
        assert(icc::valid(tx,32));
        icc::write16(rx+2,icc::read16(tx+2)|0x4000);
    }
    if(index==1 && response==Response::ReadReply)icc::write16(rx+2,0x4100);
    if(index==2 && response==Response::RefuseReveal)rx[12]=7;
    return 0;
}
void restore(void*,uint64_t generation,int ok){
    assert(generation==snapshot.generation);
#ifdef PLZ_QUERY_REFERENCE
    if(response==Response::Accept){
        receiver.restore(1,ok);
        assert(receiver.restored);
    }
#endif
    ++returns;
    clean=ok;
}
}

static plz_link_report linkReport{};
static bool changeTiming=false;
static int liveRead=PLZ_EDID_READ;
extern "C" plz_link_report pleazyng_videoout_link(){return linkReport;}
extern "C" int pleazyng_read_videoout_edid(uint8_t *out){
    if(changeTiming){
        // Both timings have VIC 93. The offer still has to be discarded.
        linkReport.active.mode.refresh=linkReport.active.portRefresh=4;
    }
    return liveRead==PLZ_EDID_READ?readSink(out):liveRead;
}

int main(){
    auto tv=parseEdid(edid.data(),edid.size());
    plz_output_sample mode{};
    mode.width=3840;mode.height=2160;mode.mode.resolution=12;
    mode.mode.size=sizeof(mode.mode);mode.mode.refresh=mode.portRefresh=3;
    mode.dynamicRange=1;
    assert(plz_output_vic(&mode)==97 && tv.allowsController(97));
    const auto absent=sony::inspect(tv,mode,{},true);
    assert(absent.state==State::NoTransport && !absent.bound && !absent.ready());
    assert(absent.vic==97 && absent.edidBytes==edid.size());
    linkReport.active=mode;
    const auto sample=sony::observe();
    assert(sample.stable && sample.live.edid==tv.edid && sample.read==PLZ_EDID_READ);
    assert(!icc::platform.load() && pleazyng_dv_allow_modeset());

    // Diagnostics must leave the single driver slot available.
    plz_dv_owner driver{PLZ_OWNER_ABI,sizeof(driver),nullptr,inspect,claim,query,restore};
    assert(pleazyng_dv_bind_videoout(&driver));
    auto& port=*icc::platform.load();
    auto refresh=[&]{
        pleazyng_dv_refresh_videoout();
        assert(pleazyng_dv_owner_requested());
        pleazyng_dv_poll_owner(42,&mode,readSink);
        return sony::inspect(tv,mode,{},true);
    };
    snapshot.properties=PLZ_OWNER_REQUIRED;
    snapshot.generation=1;
    assert(refresh().state==State::NoOffer); // Zero VIC and EDID must never arm.
    assert(!claims && !queries && !port.autoReady());
    snapshot.vic=97;
    snapshot.edid_bytes=edid.size();
    std::copy(edid.begin(),edid.end(),snapshot.edid);
    ++snapshot.generation;
    assert(refresh().ready());
    assert(sony::inspect(sony::observe(),{}).ready());
    for(int error:{PLZ_EDID_UNAVAILABLE,PLZ_EDID_READ_FAILED}){
        liveRead=error;
        auto lost=sony::observe();
        assert(lost.live.edid.empty() && lost.read==error);
        assert(sony::inspect(lost,{}).state==State::NoEdid);
    }
    liveRead=PLZ_EDID_READ;
    linkReport.active.mode.refresh=linkReport.active.portRefresh=1;
    changeTiming=true;
    auto changedTiming=sony::observe();
    assert(!changedTiming.stable && sony::inspect(changedTiming,{}).state==State::Changed);
    changeTiming=false;
    linkReport.active=mode;
    assert(sony::inspect(tv,{},{},true).state==State::Timing);
    auto other=tv;
    other.modes[97]=false;
    assert(sony::inspect(other,mode,{},true).state==State::Sink);
    other=tv;
    other.edid[32]^=1;
    assert(sony::inspect(other,mode,{},true).state==State::NoOffer);
    auto changed=mode;
    changed.dynamicRange=2;
    assert(sony::inspect(tv,changed,{},true).state==State::Mode);
    changed=mode;
    ++changed.mode.depth;
    assert(sony::inspect(tv,changed,{},true).state==State::NoOffer);
    pleazyng_dv_invalidate_videoout(snapshot.generation);
    assert(!refresh().ready() && !claims && !queries);
    for(auto test:{Response::Unsupported,Response::Busy,Response::Empty,Response::RejectPacket,
                   Response::ReadByte,Response::ReadBlock,Response::ReadReply,Response::ReplayMute,Response::Accept}){
        queries=claims=returns=0;
        response=test;
        ++snapshot.generation;
        assert(refresh().ready());
        icc::Hardware controller(port,snapshot.generation);
        OnboardOutput output(controller);
        bool accepted=output.prepare(tv,97);
        assert(accepted==(test==Response::Accept) && claims==1);
        assert(!sony::inspect(tv,mode,{},true).ready());
        if(accepted){
            BridgeReport session{};
            session.onboard=true;session.state=BridgeState::Armed;
            session.generation=snapshot.generation;
            assert(sony::inspect(tv,mode,session,true).state==State::Armed);
            assert(output.retire());
            session.state=BridgeState::Playing;session.signalAccepted=true;
            assert(sony::inspect(tv,mode,session,true).state==State::Submitted);
            assert(sony::inspect(tv,mode,session,false).state==State::Changed);
            assert(sony::inspect({},mode,session,true).state==State::NoEdid);
            assert(sony::inspect(other,mode,session,true).state==State::Changed);
            assert(sony::inspect(tv,changed,session,true).state==State::Changed);
            --session.generation;
            assert(sony::inspect(tv,mode,session,true).state==State::Changed);
            ++session.generation;
            session.rehearsal=true;
            assert(sony::inspect(tv,mode,session,true).state!=State::Submitted);
            assert(output.stop() && clean && queries==5);
            session.rehearsal=false;
            assert(sony::inspect(tv,mode,session,true).state==State::Changed);
            assert(controller.stats.sent==5 && controller.stats.replies==5);
        }else{
            assert(!output.retire());
            output.stop();
            const bool repeated=test==Response::ReplayMute;
            const bool muted=test!=Response::Unsupported && test!=Response::Busy && test!=Response::Empty;
            const bool unsupported=test==Response::Unsupported || test==Response::RejectPacket;
            assert(!clean && queries==(muted?2u:1u));
            assert(controller.stats.error==(unsupported?icc::Failure::Unsupported:
                test==Response::Busy?icc::Failure::Busy:icc::Failure::Invalid));
            assert(controller.stats.sent==unsigned(muted)+unsigned(repeated || test==Response::ReadReply));
            assert(controller.stats.stale==unsigned(repeated));
            assert(controller.stats.replies==unsigned(muted));
            assert(controller.stats.driverResult==(unsupported?-ENOTSUP:test==Response::Busy?-EBUSY:0));
        }
        assert(controller.stats.driverCalls==queries);
        assert(returns==1 && !refresh().ready() && pleazyng_dv_allow_modeset());
    }
    for(auto test:{Response::ReplayReveal,Response::RefuseReveal,Response::WrapAtStop,Response::ReplayClear}){
        queries=claims=returns=0;
        response=test;
        ++snapshot.generation;
        assert(refresh().ready());
        icc::Hardware controller(port,snapshot.generation);
        OnboardOutput output(controller);
        assert(output.prepare(tv,97));
        assert(output.retire()==(test==Response::WrapAtStop || test==Response::ReplayClear));
        const bool replay=test==Response::ReplayReveal || test==Response::ReplayClear;
        assert(output.stop()==!replay && clean==!replay);
        assert(claims==1 && returns==1 && queries==(test==Response::ReplayReveal?3u:5u));
        assert(controller.stats.stale==unsigned(replay) && controller.stats.replies==queries-unsigned(replay));
        assert(controller.stats.error==(replay?icc::Failure::Invalid:
            test==Response::RefuseReveal?icc::Failure::Remote:icc::Failure::None));
    }
    puts("VideoOut diagnostics, refusal, simulated Dolby submission and handback passed");
}
