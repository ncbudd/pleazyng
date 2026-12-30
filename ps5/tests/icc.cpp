// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_videoout_owner.hpp"
#include "icc_fixture.hpp"
#include "edid.hpp"
#include <cstdio>
using namespace plzdv;
using Host=fixture::IccFixture;
using Fault=Host::Fault;
using Error=icc::Failure;
int main(){
    auto edid=fixture::standard();
    auto tv=parseEdid(edid.data(),edid.size());
    {
        Host host;
        Sink actual;
        plz_output_sample mode{};
        mode.width=3840;mode.height=2160;mode.mode.resolution=12;
        mode.mode.size=sizeof(mode.mode);mode.mode.refresh=mode.portRefresh=3;
        mode.dynamicRange=1;
        auto bad=mode;
        bad.flags=1;
        assert(!host.port.publish(host.link(),tv,&bad));
        ++host.gen;
        bad=mode;bad.dynamicRange=2;
        assert(!host.port.publish(host.link(),tv,&bad));
        ++host.gen;
        bad=mode;bad.mode.refresh=bad.portRefresh=4;
        assert(!host.port.publish(host.link(),tv,&bad));
        ++host.gen;
        assert(host.port.publish(host.link(),tv,&mode));
        plz_output_sample sampled{};
        assert(host.port.autoReady());
        auto generation=host.port.candidate(actual,sampled);
        assert(generation==host.gen && actual.edid==tv.edid && plz_same_timing(&mode,&sampled));
        host.port.invalidate(generation);
        assert(!host.port.autoReady() && !host.port.candidate(actual,sampled));
        ++host.gen;
        assert(host.port.publish(host.link(),tv,&mode));
        icc::Hardware stale(host,generation);
        assert(stale.claimMuted(actual,97)==Converter::Unknown && !host.sent && !host.handbacks);
        assert(host.port.available(tv,mode)==host.gen);
    }
    // The direct mailbox does not bind a managed owner. VideoOut must
    // still serialize modesets with its active display lease and revoke
    // it on unplug before the controller can reveal the packed frame.
    {
        static Host direct;
        assert(icc::install(direct.port));
        assert(direct.publish(tv) && pleazyng_dv_allow_modeset());
        assert(!direct.port.current(direct.gen) && !direct.publish(tv));
        ++direct.gen;
        assert(direct.publish(tv));
        icc::Hardware driver(direct);
        OnboardOutput display(driver);
        assert(display.prepare(tv,97) && direct.sent==2);
        assert(!pleazyng_dv_allow_modeset() && direct.port.current(direct.gen));
        pleazyng_dv_invalidate_videoout(direct.gen-1);
        assert(direct.port.current(direct.gen));
        pleazyng_dv_invalidate_videoout(direct.gen);
        assert(!direct.port.current(direct.gen) && !display.retire());
        assert(!display.stop() && !direct.clean && direct.handbacks==1 && direct.sent==2);
        assert(pleazyng_dv_allow_modeset() && !pleazyng_dv_owner_requested());
    }
    for(auto scenario:{Fault::None,Fault::Stale,Fault::MissingIrq,Fault::Notice,Fault::AckOnly}){
        Host host;
        assert(host.publish(tv));
        host.fault=scenario;
        icc::Hardware driver(host);
        OnboardOutput display(driver);
        assert(display.prepare(tv,97));
        assert(!host.port.autoReady());
        assert(!host.port.withdraw() && !host.port.reserve(tv,97).generation);
        assert(host.sent==2 && !host.handbacks);
        assert(display.retire() && display.retire() && host.sent==3);
        assert(display.stop() && host.sent==5 && host.clean && host.handbacks==1);
        assert(host.acks==5+unsigned(scenario==Fault::Stale || scenario==Fault::Notice));
        assert(driver.stats.replies==5 && driver.stats.lastId==2 && driver.stats.error==Error::None);
        assert(driver.stats.stale==unsigned(scenario==Fault::Stale));
        assert(driver.stats.polled==unsigned(scenario==Fault::MissingIrq));
        assert(host.forwarded==unsigned(scenario==Fault::Notice));
        assert(!host.publish(tv)); // A reused generation must not arm.
        ++host.gen;
        assert(host.publish(tv));
        assert(host.port.withdraw());
    }
    for(auto fault:{Fault::Header,Fault::Short,Fault::Oversize,Fault::Corrupt,Fault::BadType,
                    Fault::WrongService,Fault::Busy,Fault::Timeout,Fault::FaultBit,Fault::Hotplug,Fault::Flood}){
        Host host;
        host.fault=fault;
        assert(host.publish(tv));
        icc::Hardware driver(host);
        OnboardOutput display(driver);
        assert(!display.prepare(tv,97));
        auto expected=fault==Fault::Timeout?Error::Timeout:fault==Fault::Busy?Error::Busy:
                      fault==Fault::Hotplug?Error::Lost:fault==Fault::Flood?Error::Flood:Error::Invalid;
        assert(driver.stats.error==expected && host.handbacks==1 && !host.clean);
        assert(host.sent==unsigned(fault!=Fault::Busy) && host.bus.faulted());
        icc::Channel blocked;
        assert(!host.bus.tryAcquire(blocked));
        if(fault==Fault::Busy)assert(!host.bus.resetAfterDrain(8));
        host.page={};host.signals={};
        assert(host.bus.resetAfterDrain(8) && !host.bus.faulted());
    }
    // Fail each command separately. A valid negative reply still releases
    // the shared bus. Only a confirmed clear can allow clean handback.
    for(unsigned step=1;step<=5;step++){
        Host host;
        host.fault=Fault::Remote;host.failedAt=step;
        assert(host.publish(tv));
        icc::Hardware driver(host);
        OnboardOutput display(driver);
        assert(display.prepare(tv,97)==(step>2));
        if(step>2)assert(display.retire()==(step!=3));
        assert(display.stop()==(step<4));
        assert(host.handbacks==1 && host.clean==(step==2 || step==3));
        assert(driver.stats.error==Error::Remote && driver.stats.remoteStatus==7 && !host.bus.faulted());
    }
    for(unsigned field=0;field<13;field++){
        Host host;
        auto link=host.link();
        switch(field){
            case 0:link.generation=0;break;
            case 1:link.chip=Converter::Verde;break;
            case 2:link.depth=10;break;
            case 3:link.vic=96;break;
            case 4:link.rgb=false;break;
            case 5:link.fullRange=false;break;
            case 6:link.sdr=false;break;
            case 7:link.tmds=false;break;
            case 8:link.vrr=true;break;
            case 9:link.dither=true;break;
            case 10:link.scaled=true;break;
            case 11:link.colourProcessing=true;break;
            case 12:link.overlays=true;break;
        }
        assert(!host.port.publish(link,tv));
        assert(!host.port.reserve(tv,97).generation && !host.sent);
    }
    Host host;
    auto bad=tv;
    bad.edid[30]^=1;
    assert(!host.publish(bad));
    ++host.gen;
    host.port.invalidate(host.gen);
    assert(!host.publish(tv));
    ++host.gen;
    assert(host.publish(tv));
    host.port.invalidate(host.gen-1);
    assert(host.port.current(host.gen));
    auto other=tv;
    other.edid[9]^=1;
    assert(!host.port.reserve(other,97).generation && !host.port.reserve(tv,93).generation);
    icc::Channel shared;
    assert(host.bus.tryAcquire(shared));
    icc::Hardware owner(host);
    assert(owner.claimMuted(tv,97)==Converter::Unknown && owner.stats.error==Error::Access);
    assert(!host.sent && !host.bus.faulted() && !host.bus.resetAfterDrain(1));
    host.bus.relinquish(true);
    puts("ICC memory-backed transport passed five-step HDMI, ownership, correlation, IRQ, timeout and recovery tests");
}
