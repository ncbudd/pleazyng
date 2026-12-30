// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_sony_driver.hpp"
#include <cstdio>
#include <cstring>
#include <cstdlib>
using namespace plzdv;
int main(){
    int tested=0;
    auto check=[&](const HdmiCommand& cmd,uint16_t id){
        const auto expected=icc::Request(cmd,id);
        uint8_t framed[128]{};
        const size_t n=sony::driver::detail::frame_request(cmd.bytes(),cmd.size(),id,framed,sizeof(framed));
        if(n!=expected.size||std::memcmp(framed,expected.bytes.data(),n)!=0){
            std::fprintf(stderr,"framing mismatch id=%u size=%zu expected=%zu\n",id,cmd.size(),expected.size);
            std::exit(1);
        }
        tested++;
    };
    for(unsigned vic:{16u,31u,97u}){
        auto e=HdmiCommand::make(Converter::Flava3,vic,true);
        auto d=HdmiCommand::make(Converter::Flava3,vic,false);
        if(!e||!d){std::fprintf(stderr,"missing command for VIC %u\n",vic);return 1;}
        check(*e,uint16_t(0x4100+vic));
        check(*d,uint16_t(0x4200+vic));
    }
    check(HdmiCommand::muteFlava(true),0x4301);
    check(HdmiCommand::muteFlava(false),0x4302);
    if(sony::driver::detail::frame_request((const uint8_t*)"\x42",1,1,nullptr,0)!=0)return 1;
    std::printf("Sony ICC helper framing matched %d controller requests\n",tested);
    return 0;
}
