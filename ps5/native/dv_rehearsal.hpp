// SPDX-License-Identifier: GPL-3.0-or-later
// Local model of the FLAVA3 HDMI packet banks. No file descriptors, no
// hardware requests and no substitution of the player's visible pixels.
#pragma once
#include "dv_icc.hpp"

namespace plzdv {
class FlavaRehearsal final : public icc::Platform {
    std::array<uint8_t,256> bank{};
    bool leased=false,quiet=false,live=false;
    alignas(8) icc::Page page{};
    icc::Signals signals{};
    unsigned mode=0;
    bool active=false,legacy=false;
    uint16_t serial=0xfffe; // exercise transaction ID wrap on every run
public:
    bool enabled=false,revealed=false,restored=false;
    icc::Lease reserve(const Sink& tv,unsigned vic,uint64_t expectedGeneration=0)override{
        if(expectedGeneration)return {};
        if(leased || !tv.allowsController(vic))return {};
        legacy=tv.legacy();
        leased=true;quiet=false;
        live=enabled=revealed=restored=false;
        mode=vic;
        bank={};
        bank[3]=0xe1; // existing ALLM, static HDR and unrelated bits
        bank[0x14]=0x11;
        return {1,Converter::Flava3,true,true,true,true};
    }
    bool current(uint64_t id)override{return leased && id==1;}
    bool begin(uint64_t id,icc::Channel& c)override{
        if(active || !current(id))return false;
        c={&page,&signals,serial++};
        active=true;
        return true;
    }
    void finish(bool synced)override{
        active=false;
        if(!synced)leased=false;
    }
    void notification(const uint8_t*,size_t)override{leased=false;}
    bool mute(bool value){
        if(!leased || (!value && !live))return false;
        quiet=value;
        if(!quiet)revealed=true;
        return true;
    }
    // Execute only our packet operations. Latch the actual bank at each
    // resend pulse, with no checksum repair or inference from the request.
    bool apply(const uint8_t *p,size_t n){
        if(!leased || !quiet || !p || n<16 || n>128 || p[0] || p[1]!=16 || p[2] || p[3] ||
           p[4] || p[5] || p[6] || p[7] || p[10] || p[11] ||
           p[8]!=n || p[9] || p[12]!=1 || p[13]!=n-12 || p[14])return false;
        auto expected=legacy?HdmiFrames::hdmi14(uint8_t(mode)):HdmiFrames(uint8_t(mode));
        // All packet operations are fixed. Refuse extra transfers, wrong
        // masks and a missing pulse even when the final bank looks right.
        if(p[15]!=(enabled?6:9))return false;
        unsigned pulses=0;
        size_t pos=16;
        for(unsigned op=0;op<p[15];++op){
            if(pos+8>n)return false;
            const auto *cmd=p+pos;
            unsigned length=cmd[1],count=cmd[4],reg=cmd[6];
            if(length<8 || pos+length>n || cmd[3]!=1 || cmd[5]!=0x72)return false;
            pos+=length;
            if(cmd[0]==2 && cmd[2]==3){
                if(length!=9 || count!=1 || (reg!=3 && reg!=0x14 && reg!=0x26))return false;
                if(enabled){
                    if(!((op==0 && reg==3 && !cmd[7] && cmd[8]==4) ||
                         (op==3 && reg==0x26 && !cmd[7] && cmd[8]==12)))return false;
                }else if(!((op==0 && reg==3 && !cmd[7] && cmd[8]==0x85) ||
                           (op==1 && reg==0x14 && !cmd[7] && cmd[8]==0x10) ||
                           (op==3 && reg==3 && cmd[7]==4 && cmd[8]==4)))return false;
                bank[reg]=(bank[reg]&~cmd[8])|(cmd[7]&cmd[8]);
            }else if(cmd[0]==2 && cmd[2]==2){
                if(length!=7+count)return false;
                if(reg==0xc0 && count==31){
                    if(enabled || op!=2 || (bank[3]&0x85) || (bank[0x14]&16))return false;
                }else if(reg==4 && count==1){
                    if(bank[4] || cmd[7]!=(pulses?64:4))return false;
                }else if(enabled || op!=6 || reg!=0x25 || count!=4)return false;
                std::copy_n(cmd+7,count,bank.begin()+reg);
            }else if(cmd[0]==3 && cmd[2]==3){
                if(length!=8 || count || reg!=4 || !bank[4] || bank[4]!=cmd[7])return false;
                if(pulses++==0){
                    live=bank[3]&4;
                    if(live && ((bank[3]&0x81) || !std::equal(expected.vendor.begin(),expected.vendor.end(),
                                                               bank.begin()+0xc0)))return false;
                }else if(live){
                    if(!std::equal(expected.avi.begin()+5,expected.avi.begin()+9,bank.begin()+0x25))return false;
                }else if(bank[0x26]&12)return false;
                bank[4]=0;
            }else return false;
        }
        return pos==n && pulses==2 && !bank[4] && live!=enabled;
    }
    // The device sees only the bytes written to the emulated mailbox.
    // It has no access to a command object, expected ID or requested mute.
    bool decode(){
        auto *tx=page.tx.data;
        return page.tx.written && !page.tx.read && decodeFrame(tx,icc::read16(tx+8));
    }
    // Also used by the host query test after the reference sender has
    // written its own mailbox. The same latch rules apply to both paths.
    bool decodeFrame(const uint8_t *tx,size_t n){
        if(!leased || n<32 || n>128 || !icc::valid(tx,n) ||
           tx[1]!=16 || tx[2] || tx[3] || tx[14])return false;
        const size_t inner=size_t(tx[13])+12;
        if(inner>128 || inner<16 || n!=std::max<size_t>(inner,32))return false;
        for(size_t i=inner;i<n;i++)if(tx[i])return false;
        if(tx[12]==4){
            constexpr uint8_t prefix[]={4,12,0,1,2,8,2,1,1,0x70,0x5f};
            return inner==24 && std::equal(prefix,prefix+sizeof(prefix),tx+12) &&
                   !(tx[23]&127) && mute(tx[23]!=0);
        }
        std::array<uint8_t,128> cmd{};
        cmd[1]=16;
        cmd[8]=uint8_t(inner);
        std::copy(tx+12,tx+inner,cmd.begin()+12);
        if(!apply(cmd.data(),inner))return false;
        enabled=live;
        return true;
    }
    static void acknowledge(icc::Channel& c,uint32_t bits){c.signals->status&=~bits;}
    static void ring(icc::Platform& host,icc::Channel& c,uint32_t bits){
        icc::Mmio::ring(host,c,bits);
        auto& device=static_cast<FlavaRehearsal&>(host);
        auto& tx=device.page.tx;
        auto& rx=device.page.rx;
        if(bits==2){
            if(rx.written || !rx.read)device.leased=false;
            return;
        }
        const bool ok=device.decode();
        tx.written=0;
        tx.read=1;
        rx={};
        auto *p=rx.data;
        p[0]=0x42;p[1]=16;p[3]=0x40;p[4]=3;p[6]=tx.data[6];p[7]=tx.data[7];p[8]=32;
        p[12]=ok?0:1;
        icc::write16(p+10,icc::sum(p,32));
        rx.written=1;
        // Deliver one reply without an interrupt to exercise polling.
        device.signals.status=icc::read16(p+6)==0?0:3;
    }
    static void pause(){}
    void restore(uint64_t id,bool clean)override{
        restored=clean && current(id) && !active && quiet && !live && !bank[4] && !(bank[3]&4);
        leased=false;
    }
};
using RehearsalController=icc::Controller<FlavaRehearsal>;
}
