// SPDX-License-Identifier: GPL-3.0-or-later
// Local model of the FLAVA3 HDMI packet banks. No file descriptors, no
// hardware requests and no substitution of the player's visible pixels.
#pragma once
#include "dv_onboard.hpp"

namespace plzdv {
class FlavaRehearsal final : public DisplayOwner {
    std::array<uint8_t,256> bank{};
    bool leased=false,quiet=false,live=false;
    unsigned mode=0;
public:
    bool enabled=false,revealed=false,restored=false;
    Converter claimMuted(const Sink& tv,unsigned vic)override{
        if(leased || !tv.allows(vic))return Converter::Unknown;
        leased=quiet=true;
        live=enabled=revealed=restored=false;
        mode=vic;
        bank={};
        bank[3]=0xe1; // existing ALLM, static HDR and unrelated bits
        bank[0x14]=0x11;
        return Converter::Flava3;
    }
    bool current()override{return leased;}
    bool mute(bool value)override{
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
        auto expected=HdmiFrames(uint8_t(mode));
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
    size_t exchange(const HdmiCommand& cmd,uint8_t *out,size_t capacity)override{
        if(!out || capacity<14 || !apply(cmd.bytes(),cmd.size()))return 0;
        enabled=live;
        std::fill_n(out,14,uint8_t{0});
        out[1]=16;out[3]=64;out[8]=14;
        return 14;
    }
    void release(bool clean)override{
        restored=clean && quiet && !live && !bank[4] && !(bank[3]&4);
        leased=false;
    }
};
}
