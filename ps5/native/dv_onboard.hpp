// SPDX-License-Identifier: GPL-3.0-or-later
// HDMI service packets at the icc_query boundary. The controller transport
// owns sequence, checksum, reply correlation and timeouts. These are NOT
// ioctl arguments. See ps5/hdmi/vendor-path.md for protocol sources.
#pragma once
#include "dv_hdmi.hpp"
#include "sony_hdmi_protocol.hpp"

namespace plzdv {
enum class Converter : uint8_t { Unknown=0, Flava3=2, Verde=3 };

class HdmiCommand {
    std::array<uint8_t,128> data{};
    size_t used=16;
    void put(uint8_t b){data.at(used++)=b;}
    void op(uint8_t major,uint8_t minor,uint8_t bytes,uint8_t count=1){
        ++data[15];
        put(major);put(bytes);put(minor);put(count);
    }
    void finish(){
        data[1]=sony_hdmi::kIccHdmiService;
        data[2]=uint8_t(sony_hdmi::kIccHdmiI2cExec);
        data[3]=uint8_t(sony_hdmi::kIccHdmiI2cExec>>8);
        data[8]=uint8_t(used);
        data[13]=uint8_t(used-12);
    }
    void reg(uint16_t address,uint8_t length){
        put(length);put(address>>8);put(uint8_t(address));
    }
    void mask(uint16_t address,uint8_t value,uint8_t bits){
        op(sony_hdmi::kGroupRegister,sony_hdmi::kOpMask,9);reg(address,1);put(value);put(bits);
    }
    void pulse(uint8_t bit){
        op(sony_hdmi::kGroupRegister,sony_hdmi::kOpWrite,8);
        reg(sony_hdmi::kFlavaPacketSend,1);put(bit);
        op(sony_hdmi::kGroupWait,sony_hdmi::kOpWaitClear,8);
        reg(sony_hdmi::kFlavaPacketSend,0);put(bit);
    }
    void flava(const HdmiFrames& frames,bool enable){
        data[12]=1;
        if(enable){
            // Clear competing VSIF/DRM and the ALLM override, preserve audio.
            mask(sony_hdmi::kFlavaPacketEnable,0,
                 sony_hdmi::kPacketDolbyVendor|sony_hdmi::kPacketDrm|sony_hdmi::kPacketForumVsif);
            mask(sony_hdmi::kFlavaVrrPacket,0,0x10);
            op(sony_hdmi::kGroupRegister,sony_hdmi::kOpWrite,38);
            reg(sony_hdmi::kFlavaVendorPacketBank,31);
            for(auto b:frames.vendor)put(b);
            mask(sony_hdmi::kFlavaPacketEnable,sony_hdmi::kPacketDolbyVendor,
                 sony_hdmi::kPacketDolbyVendor);
        }else mask(sony_hdmi::kFlavaPacketEnable,0,sony_hdmi::kPacketDolbyVendor);
        pulse(sony_hdmi::kPacketDolbyVendor);
        if(enable){
            op(sony_hdmi::kGroupRegister,sony_hdmi::kOpWrite,11);
            reg(sony_hdmi::kFlavaAvi,4);
            for(int i=5;i<=8;i++)put(frames.avi[i]);
        }else mask(sony_hdmi::kFlavaAviFlags,0,0x0c);
        pulse(sony_hdmi::kPacketAvi);
    }
    void verde(const HdmiFrames& frames,bool enable){
        data[12]=2;
        if(enable){
            // VERDE takes two transfers in a single group. The slot omits
            // HB0. Its checksum still covers HB0. Pad AVI out to 18 bytes.
            op(sony_hdmi::kGroupRegister,sony_hdmi::kOpWrite,58,2);reg(0x3058,18);
            for(size_t i=1;i<frames.avi.size();i++)put(frames.avi[i]);
            put(0);put(0);
            reg(0x30e0,30);
            for(size_t i=1;i<frames.vendor.size();i++)put(frames.vendor[i]);
            mask(0x3001,0x90,0xf0);mask(0x3006,0x20,0xb0);
        }else mask(0x3001,0x20,0x30);
        op(sony_hdmi::kGroupRegister,sony_hdmi::kOpWriteBlock,8);
        reg(0x300a,1);put(1);
    }
    HdmiCommand()=default;
public:
    const uint8_t *bytes()const{return data.data();}
    size_t size()const{return used;}
    static HdmiCommand muteFlava(bool quiet){
        HdmiCommand command;
        command.data[12]=4;
        command.op(sony_hdmi::kGroupRegister,sony_hdmi::kOpWrite,8);
        command.reg(0x705f,1);
        command.put(quiet?0x80:0);
        command.finish();
        return command;
    }
    static std::optional<HdmiCommand> make(Converter chip,unsigned vic,bool enable,bool legacy=false){
        if(!nominalHz(vic) || (legacy && (chip!=Converter::Flava3 || vic<93 || vic>97)))return {};
        HdmiCommand c;
        auto frames=legacy?HdmiFrames::hdmi14(uint8_t(vic)):HdmiFrames(uint8_t(vic));
        if(chip==Converter::Flava3)c.flava(frames,enable);
        else if(chip==Converter::Verde)c.verde(frames,enable);
        else return {};
        c.finish();
        return c;
    }
    // Only for an already correlated, checksum-verified reply.
    static bool accepted(const uint8_t *reply,size_t n){
        return reply && n>=14 && n<=0x7f0 && reply[1]==0x10 &&
               reply[2]==0 && reply[3]==0x40 &&
               size_t(reply[8]+256*reply[9])==n && !reply[12] && !reply[13];
    }
};

// The platform's display owner must serialize against modesets, bind the
// lease to one hotplug generation, and restore its own AVI/ALLM/HDR policy.
// No app-controlled register list or arbitrary packet reaches this boundary.
struct DisplayOwner {
    virtual ~DisplayOwner()=default;
    virtual Converter claimMuted(const Sink&,unsigned vic)=0; // Unknown leaves no lease
    virtual bool current()=0;
    virtual bool mute(bool)=0;
    virtual size_t exchange(const HdmiCommand&,uint8_t *reply,size_t capacity)=0;
    // Restore the policy on the next ordinary surface, never over a
    // packed frame. With restored=false force a fresh modeset first.
    virtual void release(bool restored)=0;
};
class OnboardOutput {
    DisplayOwner& owner;
    Converter chip=Converter::Unknown;
    unsigned vic=0;
    VideoOutEdid edid{};
    size_t edidBytes=0;
    bool hidden=false,accepted=false,legacy=false;
    bool send(bool enable){
        auto cmd=HdmiCommand::make(chip,vic,enable,legacy);
        if(!cmd || !owner.current())return false;
        uint8_t reply[0x7f0]{};
        size_t n=owner.exchange(*cmd,reply,sizeof(reply));
        return HdmiCommand::accepted(reply,n) && owner.current();
    }
public:
    explicit OnboardOutput(DisplayOwner& d):owner(d){}
    OnboardOutput(const OnboardOutput&)=delete;
    OnboardOutput& operator=(const OnboardOutput&)=delete;
    ~OnboardOutput(){stop();}
    bool prepare(const Sink& sink,unsigned timing){
        // An acquired lease alone does not authorize a flip. A failed
        // exchange, reveal or link check requires stop and a fresh claim.
        if(chip!=Converter::Unknown){
            accepted=accepted && vic==timing && legacy==sink.legacy() && sink.allowsController(timing) &&
                     sink.edid.size()==edidBytes &&
                     std::equal(sink.edid.begin(),sink.edid.end(),edid.begin()) && owner.current();
            return accepted;
        }
        if(!sink.allowsController(timing) || sink.edid.empty() || !videoOutUhd(timing))return false;
        if(sink.edid.size()>edid.size())return false;
        edidBytes=sink.edid.size();
        std::copy(sink.edid.begin(),sink.edid.end(),edid.begin());
        legacy=sink.legacy();
        chip=owner.claimMuted(sink,timing);
        if(chip==Converter::Unknown)return false;
        hidden=true;
        vic=timing;
        // VERDE is for bench comparison only pending a measured packet.
        if(chip!=Converter::Flava3){
            owner.release(true);
            chip=Converter::Unknown;
            return false;
        }
        accepted=send(true);
        return accepted; // caller must stop even after a partial write
    }
    bool retire(){
        if(!accepted || !owner.current()){
            accepted=false;
            return false;
        }
        if(!hidden)return true;
        hidden=false; // an unmute failure can be partial, mute again on stop
        accepted=owner.mute(false) && owner.current();
        return accepted;
    }
    bool stop(){
        accepted=false;
        edidBytes=0;
        if(chip==Converter::Unknown)return true;
        bool ok=owner.current() && (hidden || owner.mute(true)) && send(false);
        owner.release(ok);
        chip=Converter::Unknown;
        return ok;
    }
};
}
