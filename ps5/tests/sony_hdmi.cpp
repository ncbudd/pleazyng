// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/sony_hdmi.hpp"
#include "../native/dv_rehearsal.hpp"
#include "../native/dv_sequence.hpp"
#include "edid.hpp"
#include <cassert>
#include <cstdio>

struct Io {
    static inline uint32_t fw=0x14220001;
    static inline int handles=0,fail=-1,deny=0;
    static inline bool rejectOff=false;
    static inline std::vector<bool> log;
    static uint32_t version(){return fw;}
    static int hdmi(bool write){
        assert(!handles);
        if(deny && (write || deny==1))return -EACCES;
        ++handles;
        return 0; // descriptor zero is valid
    }
    static void done(int fd){assert(fd==0 && handles==1);--handles;}
    static int inspectIcc(bool known,int& value){
        assert(!handles && value==-1);
        if(known)value=3;
        return 0;
    }
    static int allm(int fd,bool on){
        assert(!fd && handles==1);
        log.push_back(on);
        return int(log.size())==fail || (rejectOff && log.size()>2 && !on)?EIO:0;
    }
};

int main(){
    using namespace plzdv;
    // 3:2 cadence regularly exceeds a single source interval without
    // missing a picture. A later catch-up must not erase a real stall.
    BridgeReport timing;
    timing.recordTime(50050,41708);
    timing.recordTime(83417,83417);
    assert(timing.overBudget==1 && !timing.missedNextPts && timing.maxLateUs==8342);
    timing.recordTime(220000,125125);
    timing.recordTime(225000,166833);
    timing.recordTime(229000,208542);
    timing.recordTime(250250,250250);
    assert(timing.spanUs==timing.sourceUs && timing.missedNextPts==2 && timing.maxLateUs==94875);
    assert(timing.minIntervalUs==41708 && timing.maxIntervalUs==41709 && timing.maxEarlyUs==0);
    BridgeReport variable;
    variable.recordTime(75000,40000);
    variable.recordTime(94000,100000);
    assert(!variable.missedNextPts && variable.maxEarlyUs==6000);
    auto e=fixture::standard();
    auto parse=[&]{fixture::fix(e);return parseEdid(e.data(),e.size());};
    auto plain=parse();
    assert(!plain.allm);
    e[130]=32;
    uint8_t forum[]={0x68,0xd8,0x5d,0xc4,1,120,0,0,2};
    std::copy_n(forum,sizeof(forum),e.begin()+151);
    auto tv=parse();
    assert(tv.allm && tv.allows(97));
    // Mutate each byte independently, including operation lengths, VSIF
    // checksum, AVI and resend bits. No malformed list may be acknowledged.
    for(unsigned vic:{93u,97u}){
        assert(tv.allows(vic));
        auto start=HdmiCommand::make(Converter::Flava3,vic,true);
        auto stop=HdmiCommand::make(Converter::Flava3,vic,false);
        for(bool clear:{false,true}){
            auto& cmd=clear?*stop:*start;
            for(size_t i=0;i<cmd.size();++i){
                FlavaRehearsal model;
                RehearsalController link(model);
                uint8_t ack[32]{};
                assert(link.claimMuted(tv,vic)==Converter::Flava3);
                if(clear)assert(link.exchange(*start,ack,sizeof(ack))==32);
                std::vector<uint8_t> p(cmd.bytes(),cmd.bytes()+cmd.size());
                assert(!model.apply(p.data(),i));
                p[i]^=1;
                assert(!model.apply(p.data(),p.size()));
            }
        }
        FlavaRehearsal model;
        RehearsalController link(model);
        OnboardOutput owner(link);
        assert(owner.prepare(tv,vic) && !model.revealed && model.enabled);
        assert(owner.retire() && model.revealed);
        assert(owner.stop() && model.restored && !model.enabled && !link.current());
        assert(link.stats.sent==5 && link.stats.replies==5 && link.stats.polled==1 &&
               link.stats.lastId==2 && link.stats.error==icc::Failure::None);
    }
    e[159]=0;
    assert(!parse().allm);
    e[159]=2;e[151]=0xe8;e[152]=0x79;
    assert(parse().allm);
    e[130]=41;
    std::copy_n(forum,sizeof(forum),e.begin()+160);
    assert(!parse().allm);
    e[130]=31;
    assert(!parse().allm);
    plz_output_sample active{};
    active.width=3840;active.height=2160;active.dynamicRange=1;
    active.portRefresh=3;active.mode={32,0,0,0,0,3,12,0};
    using Test=SonyControl<Io>;
    Test t;
    assert(!t.start(tv,active,1));
    for(auto fw:{0u,0x13600000u,0x14230000u}){
        Io::fw=fw;
        t.inspect();
        assert(t.report().iccByte==-1 && !t.start(tv,active,1));
    }
    Io::fw=0x14220000;
    for(int deny:{1,2}){
        Io::deny=deny;t.inspect();
        assert(!t.start(tv,active,1) && !Io::handles);
    }
    Io::deny=0;t.inspect();
    assert(t.report().iccByte==3 && !t.start(plain,active,1) && !t.start(tv,{},1));
    assert(Io::log.empty() && t.start(tv,active,1));
    t.inspect();
    t.tick(2000,tv,active);
    assert(t.running() && Io::log.size()==1);
    t.tick(2001,tv,active);
    t.tick(4001,tv,active);
    t.tick(6001,tv,active);
    assert(t.report().state==ControlState::Complete && !t.running());
    assert((Io::log==std::vector<bool>{false,true,false}));
    for(int fault:{1,2,3}){
        Io::log.clear();Io::fail=fault;t.inspect();
        assert(t.start(tv,active,1)==(fault!=1));
        t.tick(2001,tv,active);t.tick(4001,tv,active);
        assert(t.report().state==ControlState::Refused && t.report().controlError==EIO);
        assert(!Io::log.back() && !Io::handles && Io::log.size()==size_t(fault+(fault!=1)));
    }
    Io::fail=-1;
    for(int fault=0;fault<6;fault++){
        Io::log.clear();
        {
            Test run;
            run.inspect();
            assert(run.start(tv,active,1));
            run.tick(2001,tv,active);
            assert(Io::log.back());
            if(fault==0)run.cancel(2003);
            if(fault==1)run.tick(4001,plain,active);
            if(fault==2)run.tick(4001,tv,{});
            if(fault==3)run.tick(6001,tv,active);
            if(fault==5){
                Io::rejectOff=true;
                run.cancel(2100);
                assert(run.report().state==ControlState::RestoreFailed && run.report().offError==EIO);
            }
        }
        assert(!Io::handles && (Io::log==std::vector<bool>{false,true,false}));
    }
    assert(!HdmiCommand::make(Converter::Unknown,97,true));
    assert(!HdmiCommand::make(Converter::Flava3,98,true));
    uint8_t response[14]={0,16,0,64,0,0,0,0,14};
    assert(HdmiCommand::accepted(response,14));
    for(auto i:{1,2,3,8,9,12,13}){
        response[i]^=1;
        assert(!HdmiCommand::accepted(response,14));
        response[i]^=1;
    }
    assert(!HdmiCommand::accepted(response,13) && !HdmiCommand::accepted(nullptr,14));
    puts("Sony HDMI control model passed firmware, permissions, windows, cancellation and rollback tests");
}
