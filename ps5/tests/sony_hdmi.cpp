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

struct ProgramOp {
    uint8_t group,length,operation,count;
    const uint8_t *items;
};

static std::vector<ProgramOp> decodeProgram(const plzdv::HdmiCommand& command){
    using namespace plzdv;
    using namespace sony_hdmi;
    const auto *bytes=command.bytes();
    const auto length=command.size();
    assert(length>=kProgramOffset && bytes[1]==kIccHdmiService);
    assert(bytes[2]==uint8_t(kIccHdmiI2cExec) && bytes[3]==uint8_t(kIccHdmiI2cExec>>8));
    assert(size_t(bytes[8]|unsigned(bytes[9])<<8)==length && bytes[13]==length-12);
    std::vector<ProgramOp> operations;
    size_t offset=kProgramOffset;
    while(offset<length){
        assert(length-offset>=kOperationHeaderBytes);
        const uint8_t group=bytes[offset],size=bytes[offset+1],operation=bytes[offset+2];
        const uint8_t count=bytes[offset+3];
        assert(size>=kOperationHeaderBytes && size<=length-offset && count);
        assert((group==kGroupRead && operation==kOpRead) ||
               (group==kGroupRegister && (operation==kOpWriteBlock || operation==kOpWrite ||
                                          operation==kOpMask)) ||
               (group==kGroupWait && (operation==kOpDelayMs || operation==kOpWaitSet ||
                                      operation==kOpWaitClear)));
        operations.push_back({group,size,operation,count,bytes+offset+kOperationHeaderBytes});
        offset+=size;
    }
    assert(offset==length && operations.size()==bytes[15]);
    return operations;
}

static bool hasWrite(const std::vector<ProgramOp>& operations,uint16_t address,
                     const uint8_t *value,size_t length){
    using namespace plzdv::sony_hdmi;
    for(const auto& op:operations){
        if(op.group!=kGroupRegister ||
           (op.operation!=kOpWrite && op.operation!=kOpWriteBlock) || op.length<7)continue;
        const uint16_t at=uint16_t(unsigned(op.items[1])<<8|op.items[2]);
        if(at==address && op.items[0]==length && op.length==length+7 &&
           std::equal(value,value+length,op.items+3))return true;
    }
    return false;
}

static bool hasMask(const std::vector<ProgramOp>& operations,uint16_t address,
                    uint8_t value,uint8_t mask){
    using namespace plzdv::sony_hdmi;
    for(const auto& op:operations){
        if(op.group!=kGroupRegister || op.operation!=kOpMask || op.length!=9)continue;
        const uint16_t at=uint16_t(unsigned(op.items[1])<<8|op.items[2]);
        if(op.items[0]==1 && at==address && op.items[3]==value && op.items[4]==mask)return true;
    }
    return false;
}

static bool waitsClear(const std::vector<ProgramOp>& operations,uint16_t address,uint8_t bits){
    using namespace plzdv::sony_hdmi;
    for(const auto& op:operations){
        if(op.group==kGroupWait && op.operation==kOpWaitClear && op.length==8 &&
           op.items[0]==0 && uint16_t(unsigned(op.items[1])<<8|op.items[2])==address &&
           op.items[3]==bits)return true;
    }
    return false;
}

int main(){
    using namespace plzdv;
    static_assert(!SonyDevices::dolbyFirmwareEligible(0));
    static_assert(SonyDevices::dolbyFirmwareEligible(0x13600007));
    static_assert(!SonyDevices::dolbyFirmwareEligible(0x13610000));
    static_assert(SonyDevices::dolbyFirmwareEligible(0x14000000));
    static_assert(SonyDevices::dolbyFirmwareEligible(0x14100000));
    static_assert(SonyDevices::dolbyFirmwareEligible(0x14200000));
    static_assert(SonyDevices::dolbyFirmwareEligible(0x14220007));
    static_assert(!SonyDevices::dolbyFirmwareEligible(0x14300000));
    static_assert(SonyDevices::supportsAllm(0x14220000));
    for(uint32_t minor=0;minor<256;++minor){
        const auto fw=0x14000000u | (minor<<16);
        const bool expected=minor==0x00||minor==0x10||minor==0x20||minor==0x22;
        assert(SonyDevices::dolbyFirmwareEligible(fw)==expected);
        assert(SonyDevices::dolbyFirmwareEligible(fw|0xffffu)==expected);
    }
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
        const auto startOps=decodeProgram(*start);
        const auto stopOps=decodeProgram(*stop);
        const HdmiFrames expected{uint8_t(vic)};
        uint8_t aviFields[4];
        std::copy_n(expected.avi.data()+5,4,aviFields);
        assert(hasWrite(startOps,sony_hdmi::kFlavaVendorPacketBank,
                        expected.vendor.data(),expected.vendor.size()));
        assert(hasWrite(startOps,sony_hdmi::kFlavaAvi,aviFields,sizeof(aviFields)));
        assert(hasMask(startOps,sony_hdmi::kFlavaPacketEnable,0,
                       sony_hdmi::kPacketDolbyVendor|sony_hdmi::kPacketDrm|
                           sony_hdmi::kPacketForumVsif));
        assert(hasMask(startOps,sony_hdmi::kFlavaPacketEnable,sony_hdmi::kPacketDolbyVendor,
                       sony_hdmi::kPacketDolbyVendor));
        assert(hasMask(stopOps,sony_hdmi::kFlavaPacketEnable,0,sony_hdmi::kPacketDolbyVendor));
        assert(waitsClear(startOps,sony_hdmi::kFlavaPacketSend,sony_hdmi::kPacketDolbyVendor));
        assert(waitsClear(startOps,sony_hdmi::kFlavaPacketSend,sony_hdmi::kPacketAvi));
        assert(sony_hdmi::kPacketDolbyVendor!=sony_hdmi::kPacketForumVsif &&
               sony_hdmi::kFlavaAviFlags==sony_hdmi::kFlavaAvi+1 &&
               sony_hdmi::kFlavaAviContentType==sony_hdmi::kFlavaAvi+3);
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
    for(auto fw:{0u,0x13600001u,0x14220001u,0x14230000u}){
        Io::fw=fw;
        t.inspect();
        assert(t.report().iccByte==-1 && !t.start(tv,active,1));
    }
    // 13.60 shares the measured ioctl surface; the ALLM experiment is
    // eligible on both lines when a sink and qualified mode are present.
    for(auto fw:{0x13600000u,0x14220000u}){
        Io::fw=fw;
        t.inspect();
        assert(t.report().known() && !t.start(plain,active,1));
        assert(t.report().iccByte==(fw==0x14220000u?3:-1));
        assert(t.start(tv,active,1));
        t.tick(2001,tv,active);
        t.tick(4001,tv,active);
        t.tick(6001,tv,active);
        assert(t.report().state==ControlState::Complete && !t.running() && !Io::handles);
        assert((Io::log==std::vector<bool>{false,true,false}));
        Io::log.clear();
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
    const auto mute=HdmiCommand::muteFlava(true);
    const auto muteOps=decodeProgram(mute);
    const uint8_t muted=0x80;
    assert(hasWrite(muteOps,0x705f,&muted,1));
    const auto verde=HdmiCommand::make(Converter::Verde,97,true);
    assert(verde);
    const auto verdeOps=decodeProgram(*verde);
    assert(std::any_of(verdeOps.begin(),verdeOps.end(),[](const ProgramOp& op){
        return op.group==sony_hdmi::kGroupRegister && op.operation==sony_hdmi::kOpWrite &&
               op.length==58 && op.count==2;
    }));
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
