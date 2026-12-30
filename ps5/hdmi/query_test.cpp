// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_display_port.hpp"
#include "../native/dv_rehearsal.hpp"
#include "../tests/edid.hpp"
#include "../tests/icc_query_peer.hpp"
#include <cassert>
#include <cstdio>
using namespace plzdv;
namespace {
struct Host {
    unsigned count=0,returns=0,error=0;
    bool clean=false;
    icc::DisplayArbiter port{submit,this,release};
    static void release(void *p,uint64_t id,bool clean){
        auto& h=*static_cast<Host*>(p);
        assert(id==21);
        ++h.returns;h.clean=clean;
    }
    static int submit(void *p,uint64_t id,uint8_t *in,uint8_t *out,unsigned budget){
        auto& h=*static_cast<Host*>(p);
        assert(id==21 && budget==100 && h.port.current(id) && !h.port.withdraw());
        assert(!in[0] && in[1]==16 && !in[2] && !in[3] && in[8]==in[13]+12);
        ++h.count;
        int rc=test_query(in,out,h.error);
        if(h.error==6)h.port.invalidate(id);
        if(h.error==7)in[16]^=1;
        if(h.error==8)out[8]=0xff,out[9]=0xff;
        if(h.error==9)return -EBUSY;
        if(h.error==10)out[10]=0xf0;
        if(h.error==11)std::this_thread::sleep_for(std::chrono::milliseconds(budget+1));
        return rc;
    }
};

void session(const Sink& tv,unsigned vic,unsigned error){
    FlavaRehearsal receiver;
    fixture::connectQuery(receiver,tv,vic);
    Host h;
    h.error=error;
    assert(h.port.managed());
    assert(h.port.publish({21,Converter::Flava3,vic,8,true,true,true,true},tv));
    icc::Hardware controller(h.port,21);
    OnboardOutput display(controller);
    assert(display.prepare(tv,vic)==!error);
    assert(controller.stats.managed);
    if(!error){
        assert(receiver.enabled && !receiver.revealed);
        assert(display.retire() && display.prepare(tv,vic) && display.retire());
        assert(receiver.enabled && receiver.revealed);
        assert(h.count==3 && display.stop() && h.count==5 && h.clean);
        receiver.restore(1,h.clean);
        assert(!receiver.enabled && receiver.restored);
        assert(controller.stats.lastId==2 && controller.stats.replies==5);
    }else{
        using F=icc::Failure;
        F expected[]={F::None,F::Timeout,F::Invalid,F::Invalid,F::Invalid,F::Remote,
                      F::Lost,F::Invalid,F::Invalid,F::Busy,F::Invalid,F::Timeout};
        if(controller.stats.error!=expected[error])std::fprintf(stderr,"case %u got %s instead of %s\n",error,icc::reason(controller.stats.error),icc::reason(expected[error]));
        assert(controller.stats.error==expected[error] && controller.stats.replies==(error==5));
        assert(!display.retire() && h.count==1 && !h.clean);
    }
    assert(h.returns==1 && !h.port.current(21));
}
}
int main(){
    auto data=fixture::standard();
    auto tv=parseEdid(data.data(),data.size());
    {
        // Valid packet and real sender framing, but no preceding mute.
        // A canned success reply would let this invalid transition pass.
        FlavaRehearsal receiver;
        fixture::connectQuery(receiver,tv,97);
        auto command=HdmiCommand::make(Converter::Flava3,97,true);
        assert(command);
        alignas(8) uint8_t tx[icc::maxBytes]{},rx[icc::maxBytes]{};
        std::copy_n(command->bytes(),command->size(),tx);
        assert(!test_query(tx,rx,0) && icc::valid(tx,icc::read16(tx+8)));
        assert(icc::read16(rx+12)==1 && !receiver.enabled && !receiver.revealed);
        receiver.restore(1,false);
    }
    for(unsigned fault=0;fault<=11;++fault)session(tv,97,fault);
    for(unsigned vic:{93u,95u,96u,97u}){
        data[133]=uint8_t(vic);
        fixture::fix(data);
        session(parseEdid(data.data(),data.size()),vic,0);
    }
    assert(!videoOutUhd(94));
    for(auto length:{11u,14u,25u}){
        data=fixture::legacy(length);
        tv=parseEdid(data.data(),data.size());
        assert(tv.legacy() && !tv.allows(93));
        for(unsigned vic:{93u,95u,96u,97u}){
            data[133]=uint8_t(vic);
            fixture::fix(data);
            tv=parseEdid(data.data(),data.size());
            assert(tv.allowsController(vic));
            session(tv,vic,0);
            FlavaRehearsal sim;
            RehearsalController driver(sim);
            OnboardOutput output(driver);
            assert(output.prepare(tv,vic) && output.retire() && sim.revealed && output.stop() && sim.restored);
        }
        data[138]=0;
        fixture::fix(data);
        assert(!parseEdid(data.data(),data.size()).allowsController(93));
        data=fixture::legacy(length,false);
        data[133]=96;
        fixture::fix(data);
        tv=parseEdid(data.data(),data.size());
        assert(!tv.allowsController(96) && !tv.allowsController(97));
    }
    assert(!HdmiCommand::make(Converter::Flava3,16,true,true));
    for(unsigned vic:{93u,94u,95u,96u,97u}){
        auto frames=HdmiFrames::hdmi14(uint8_t(vic));
        auto cmd=HdmiCommand::make(Converter::Flava3,vic,true,true);
        assert(frames.intact() && cmd && !HdmiCommand::make(Converter::Verde,vic,true,true));
        auto raw=cmd->bytes();
        auto bank=std::search(raw,raw+cmd->size(),frames.vendor.begin(),frames.vendor.end());
        assert(bank!=raw+cmd->size());
        std::printf("hdmi14 %u ",vic);
        for(auto b:frames.avi)std::printf("%02x",b);
        std::putchar(' ');
        for(int i=0;i<31;i++)std::printf("%02x",bank[i]);
        std::putchar('\n');
    }
    puts("Managed ICC query, FLAVA3 latch and clear, HDMI 1.4b pairing, ID wrap, corruption, timeout, status and hotplug passed");
}
