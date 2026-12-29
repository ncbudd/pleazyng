// SPDX-License-Identifier: GPL-3.0-or-later
// A passive memory-backed peripheral. The production driver writes the
// real doorbell and mailbox layout. Only the controller side is scripted.
#pragma once
// Include the display driver from the tested source tree first.
#include <cassert>
namespace fixture {
using namespace plzdv;
class IccFixture final : public icc::Platform {
public:
    enum class Fault { None, Corrupt, Timeout, Hotplug, Header, Short, Oversize, Remote, Busy,
                       Stale, Flood, MissingIrq, BadType, WrongService, Notice, AckOnly, FaultBit };
    alignas(8) icc::Page page{};
    icc::Signals signals{};
    icc::Arbiter bus{page,signals,0xfffe};
    uint64_t gen=9;
    icc::DisplayArbiter port{bus,this,notify,returned};
    unsigned sent=0,acks=0,forwarded=0,handbacks=0,failedAt=1;
    bool clean=false,interrupted=false;
    Fault fault=Fault::None;
    static void notify(void *context,const uint8_t *bytes,size_t n){
        auto& f=*static_cast<IccFixture*>(context);
        assert(n==32 && bytes[3]==128);
        ++f.forwarded;
    }
    static void returned(void *context,uint64_t id,bool ok){
        auto& f=*static_cast<IccFixture*>(context);
        assert(id==f.gen);
        f.clean=ok;
        ++f.handbacks;
    }
    icc::Link link()const{return {gen,Converter::Flava3,97,8,true,true,true,true};}
    bool publish(const Sink& tv){return port.publish(link(),tv);}
    icc::Lease reserve(const Sink& tv,unsigned vic,uint64_t expected=0)override{return port.reserve(tv,vic,expected);}
    bool begin(uint64_t id,icc::Channel& chan)override{
        if(!port.begin(id,chan))return false;
        if(fault==Fault::Busy)page.tx.written=1;
        return true;
    }
    void finish(bool sync)override{step();port.finish(sync);}
    bool current(uint64_t id)override{step();return port.current(id);}
    void restore(uint64_t id,bool ok)override{port.restore(id,ok);}
    void notification(const uint8_t *p,size_t n)override{port.notification(p,n);}

    void step(){
        auto& tx=page.tx;
        auto& rx=page.rx;
        auto kind=fault;
        if(signals.ring==1){
            signals.ring=0;
            ++sent;
            assert(tx.written==1 && !tx.read && !rx.written);
            auto *p=tx.data;
            size_t n=p[8]+256u*p[9];
            assert(n>=32 && n<=128 && p[0]==0x42 && p[1]==16 && !p[2] && !p[3] && p[4]==3 && !p[5]);
            assert(p[6]+256*p[7]==uint16_t(0xfffd+sent));
            unsigned sum=0;
            for(size_t k=0;k<n;k++)if(k!=10 && k!=11)sum+=p[k];
            assert((sum&65535)==p[10]+256u*p[11]);
            if(p[12]==4){
                assert(n==32 && p[13]==12 && p[21]==0x70 && p[22]==0x5f);
                for(size_t k=24;k<n;k++)assert(!p[k]);
            }else assert(p[12]==1 && n==size_t(12+p[13]));
            tx.written=0;tx.read=1;
            if(sent!=failedAt)kind=Fault::None;
            if(kind==Fault::Timeout)return;
            if(kind==Fault::FaultBit){signals.status=8;return;}
            if(kind==Fault::AckOnly){signals.status=2;interrupted=true;return;}
        }else if(signals.ring==2){
            ++acks;
            assert(!rx.written && rx.read);
            signals.ring=signals.status=0; // W1C
            if(!interrupted)return;
            interrupted=false;
            if(kind!=Fault::Flood)kind=Fault::None;
        }else if(interrupted && kind==Fault::AckOnly){
            interrupted=false;
            kind=Fault::None;
        }else return;
        rx={};
        auto *p=rx.data;
        p[0]=0x42;p[1]=16;p[3]=64;p[4]=3;
        p[6]=tx.data[6];p[7]=tx.data[7];p[8]=32;
        switch(kind){
            case Fault::Short:p[8]=11;break;
            case Fault::Oversize:p[9]=9;break;
            case Fault::BadType:p[2]=1;break;
            case Fault::WrongService:p[1]=4;break;
            case Fault::Header:p[0]=0;break;
            case Fault::Remote:p[12]=7;break;
            case Fault::Flood:
            case Fault::Stale:p[6]^=1;interrupted=true;break;
            case Fault::Hotplug:
            case Fault::Notice:
                p[1]=kind==Fault::Hotplug?16:8;
                p[3]=128;p[13]=1;interrupted=true;break;
            default:break;
        }
        unsigned check=0;
        for(int i=0;i<32;i++)check+=p[i];
        p[10]=uint8_t(check);p[11]=uint8_t(check>>8);
        if(kind==Fault::Corrupt)p[22]^=1;
        rx.written=1;
        signals.status=kind==Fault::MissingIrq?0:3;
    }
};
}
