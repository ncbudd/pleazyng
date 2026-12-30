// SPDX-License-Identifier: GPL-3.0-or-later
// PS5 display controller. All offsets are relative to the two resources
// assigned by the platform. No address discovery, physical mapping, IRQ
// remapping or arbitrary command input. See hdmi/vendor-path.md.
#pragma once
#include "dv_onboard.hpp"
#include <atomic>
#include <chrono>
#include <cerrno>
#include <thread>

namespace plzdv {
namespace icc {
constexpr size_t maxBytes=2032;
inline uint16_t read16(const uint8_t *p){return uint16_t(p[0]|unsigned(p[1])<<8);}
inline void write16(uint8_t *p,uint16_t v){p[0]=uint8_t(v);p[1]=uint8_t(v>>8);}
inline uint16_t sum(const uint8_t *p,size_t n){
    unsigned total=0;
    for(size_t i=0;i<n;i++)if(i!=10 && i!=11)total+=p[i];
    return uint16_t(total);
}
// A command list has an inner length. The outer mailbox length includes
// its 12-byte header and zero padding to the controller's 32-byte minimum.
struct Request {
    std::array<uint8_t,128> bytes{};
    size_t size;
    Request(const HdmiCommand& cmd,uint16_t id):size(std::max<size_t>(32,cmd.size())){
        std::copy_n(cmd.bytes(),cmd.size(),bytes.begin());
        bytes[0]=0x42;
        write16(bytes.data()+4,3);
        write16(bytes.data()+6,id);
        write16(bytes.data()+8,uint16_t(size));
        write16(bytes.data()+10,sum(bytes.data(),size));
    }
};
inline bool valid(const uint8_t *p,size_t n){
    return p && n>=12 && n<=maxBytes && p[0]==0x42 && read16(p+4)==3 &&
           read16(p+8)==n && sum(p,n)==read16(p+10);
}

enum class Failure { None, Lease, Access, Busy, Lost, Timeout, Invalid, Remote, Flood, Unsupported };
struct Report {
    unsigned sent=0,replies=0,notifications=0,stale=0,polled=0;
    uint16_t lastId=0,remoteStatus=0;
    Failure error=Failure::None;
    bool managed=false;
    unsigned driverCalls=0;
    int driverResult=0;
};
inline const char *reason(Failure error){
    switch(error){
        case Failure::None:return "None";
        case Failure::Lease:return "Display unavailable";
        case Failure::Unsupported:return "HDMI packet submission unsupported";
        case Failure::Access:return "Controller unavailable";
        case Failure::Busy:return "Controller busy";
        case Failure::Lost:return "Display changed";
        case Failure::Timeout:return "Controller timed out";
        case Failure::Invalid:return "Invalid controller reply";
        case Failure::Remote:return "Controller refused";
        case Failure::Flood:return "Too many intervening messages";
    }
    return "Unknown";
}

// Layout of the assigned, uncached mailbox page and doorbell register
// window on little-endian x86-64. Keep the access widths used by the IC.
struct Slot {
    uint8_t data[maxBytes];
    uint16_t written,reserved,read;
    uint8_t padding[10];
};
struct Page { Slot tx,rx; };
struct Signals { uint32_t reserved,ring,pad[3],status; };
static_assert(sizeof(Page)==4096 && offsetof(Page,rx)==0x800 &&
              offsetof(Slot,written)==0x7f0 && offsetof(Slot,read)==0x7f4);
static_assert(offsetof(Signals,ring)==4 && offsetof(Signals,status)==0x14);
// Alternative to mapping a mailbox. The display owner must arbitrate the
// bus, recheck generation while locked and bound the entire operation by
// the supplied milliseconds. Use separate maxBytes buffers. As in the
// published icc_query ABI, success leaves the framed request in tx and
// the checksum-verified reply in rx with its checksum field consumed.
using Query=int(*)(void*,uint64_t,uint8_t*,uint8_t*,unsigned);
struct Channel {
    volatile Page *page=nullptr;
    volatile Signals *signals=nullptr;
    uint16_t id=0;
    Query query=nullptr;
    void *context=nullptr;
    bool usable()const{
        return page && signals && !(uintptr_t(page)&3) && !(uintptr_t(signals)&3);
    }
};
struct Lease {
    uint64_t generation=0;
    Converter chip=Converter::Unknown;
    bool exclusive=false,fullRangeRgb8=false,unmodified=false,fixedSdr=false;
    bool eligible()const{
        return generation && chip==Converter::Flava3 && exclusive && fullRangeRgb8 &&
               unmodified && fixedSdr;
    }
};

// Installed in process by a display-owning platform integration only.
// reserve compares the live sink, VIC and hotplug generation under the
// modeset lock. begin serializes with ALL ICC clients, quiesces the receive
// handler and allocates the next global transaction ID. Pointers are valid
// until finish. An unsynchronized finish requires draining or resetting
// the channel before its next use. No callback can reenter the player.
struct Platform {
    virtual ~Platform()=default;
    virtual Lease reserve(const Sink&,unsigned vic,uint64_t expectedGeneration)=0;
    virtual bool current(uint64_t generation)=0;
    virtual bool begin(uint64_t generation,Channel& channel)=0;
    virtual void finish(bool synchronized)=0;
    virtual void notification(const uint8_t*,size_t)=0;
    // Defer restoration until the next ordinary surface, and request a
    // fresh modeset on any uncertain IC state or lost display generation.
    virtual void restore(uint64_t generation,bool clean)=0;
};

struct Mmio {
    static void acknowledge(Channel& c,uint32_t bits){c.signals->status=bits;}
    static void ring(Platform&,Channel& c,uint32_t bits){
        std::atomic_thread_fence(std::memory_order_seq_cst);
        c.signals->ring=bits;
    }
    static void pause(){std::this_thread::sleep_for(std::chrono::microseconds(100));}
};

// Only a typed HDMI command can reach the mailbox. Each transaction has
// one absolute deadline, including all notifications and delayed replies.
template<class Device=Mmio>
class Controller final : public DisplayOwner {
    Platform& host;
    const uint64_t expectedGeneration;
    Lease lease{};
    bool synchronized=true,quiet=false,legacy=false;
    unsigned timing=0;
    // Mute, setup and reveal have identical success replies apart from
    // the transaction ID. Never accept an earlier ACK in this transition.
    // Shutdown starts a separate transition after potentially hours of
    // bus traffic, so its IDs may legitimately wrap onto the startup IDs.
    // A refused reveal can require two more commands for rollback.
    std::array<uint16_t,5> managedIds{};
    unsigned managedCount=0;
    bool fail(Failure f){
        if(stats.error==Failure::None)stats.error=f;
        return false;
    }
    size_t complete(const uint8_t *p,size_t n,uint8_t *out,size_t capacity){
        if(n<14 || n>capacity || n>maxBytes || p[1]!=0x10 || read16(p+2)!=0x4000){
            fail(Failure::Invalid);return 0;
        }
        if(!host.current(lease.generation)){fail(Failure::Lost);return 0;}
        synchronized=true;
        ++stats.replies;
        if(auto code=read16(p+12)){
            stats.remoteStatus=code;
            fail(Failure::Remote);return 0;
        }
        std::copy_n(p,n,out);
        return n;
    }
    static constexpr unsigned budgetMs=100;
    size_t managed(Channel& c,const HdmiCommand& cmd,uint8_t *out,size_t capacity){
        // Never redirect an uncertain exchange to another transport.
        stats.managed=true;
        if(managedCount==managedIds.size()){fail(Failure::Invalid);return 0;}
        alignas(8) uint8_t tx[maxBytes]{},rx[maxBytes]{};
        std::copy_n(cmd.bytes(),cmd.size(),tx);
        const auto deadline=std::chrono::steady_clock::now()+std::chrono::milliseconds(budgetMs);
        synchronized=false;
        ++stats.driverCalls;
        int rc=c.query(c.context,lease.generation,tx,rx,budgetMs);
        stats.driverResult=rc;
        // An explicit refusal before submission cannot be counted as a
        // transmitted command or retried through an unrelated HDMI control.
        if(rc==-ENOTSUP || rc==-ENOSYS){
            fail(Failure::Unsupported);
            return 0;
        }
        if(rc==-ETIMEDOUT || std::chrono::steady_clock::now()>=deadline){fail(Failure::Timeout);return 0;}
        if(rc){
            if(rc==-EINVAL || rc==-EPROTO)fail(Failure::Invalid);
            else fail(rc==-EBUSY?Failure::Busy:Failure::Access);
            return 0;
        }
        // The service assigns IDs from its own sequence. Confirm every byte
        // of what it submitted, even the padding, before trusting that ID.
        const Request expected(cmd,read16(tx+6));
        if(!std::equal(tx,tx+expected.size,expected.bytes.begin())){
            fail(Failure::Invalid);return 0;
        }
        // A driver call alone cannot attest to a submitted program. A
        // successful exchange must return the exact framed request, even
        // when the reply then fails validation. Never retry on uncertainty.
        ++stats.sent;
        stats.lastId=read16(tx+6);
        if(rx[0]!=0x42 || read16(rx+4)!=3 || read16(rx+10)!=0){
            fail(Failure::Invalid);return 0;
        }
        const auto end=managedIds.begin()+managedCount;
        if(read16(rx+6)!=stats.lastId ||
           std::find(managedIds.begin(),end,stats.lastId)!=end){
            ++stats.stale;fail(Failure::Invalid);return 0;
        }
        managedIds[managedCount++]=stats.lastId;
        return complete(rx,read16(rx+8),out,capacity);
    }
    size_t transact(const HdmiCommand& cmd,uint8_t *out,size_t capacity){
        if(!out || capacity<14 || !current()){fail(Failure::Lost);return 0;}
        Channel c;
        if(!host.begin(lease.generation,c)){fail(Failure::Access);return 0;}
        struct Guard {
            Controller& owner;
            ~Guard(){owner.host.finish(owner.synchronized);}
        } guard{*this};
        if(!current()){fail(Failure::Lost);return 0;}
        if(c.query && !c.page && !c.signals)return managed(c,cmd,out,capacity);
        if(c.query || !c.usable()){synchronized=false;fail(Failure::Access);return 0;}
        auto& tx=c.page->tx;
        auto& rx=c.page->rx;
        // Never consume a preexisting message or ring over an active query.
        if(tx.written || rx.written || c.signals->status){
            synchronized=false;
            fail(Failure::Busy);
            return 0;
        }
        const Request request(cmd,c.id);
        stats.lastId=c.id;
        const auto deadline=std::chrono::steady_clock::now()+std::chrono::milliseconds(budgetMs);
        synchronized=false;
        tx.read=0;
        for(size_t i=0;i<request.size;i++)tx.data[i]=request.bytes[i];
        std::atomic_thread_fence(std::memory_order_release);
        tx.written=1;
        Device::ring(host,c,1);
        ++stats.sent;
        std::array<uint8_t,maxBytes> response{};
        unsigned intervening=0;
        for(;;){
            if(!host.current(lease.generation)){fail(Failure::Lost);return 0;}
            if(std::chrono::steady_clock::now()>=deadline){fail(Failure::Timeout);return 0;}
            uint32_t status=c.signals->status;
            if(status&~3u){fail(Failure::Invalid);return 0;}
            if(status)Device::acknowledge(c,status);
            if(!(status&1)){
                if(!rx.written){Device::pause();continue;}
                ++stats.polled;
            }
            std::atomic_thread_fence(std::memory_order_acquire);
            for(size_t i=0;i<12;i++)response[i]=rx.data[i];
            auto *p=response.data();
            const size_t n=read16(p+8);
            if(n<=maxBytes)for(size_t i=12;i<n;i++)p[i]=rx.data[i];
            rx.written=0;
            rx.read=1;
            Device::ring(host,c,2);
            if(!valid(p,n)){fail(Failure::Invalid);return 0;}
            uint16_t type=read16(p+2);
            if((type&0xc000)==0x8000){
                ++stats.notifications;
                host.notification(p,n);
            }else if((type&0xc000)!=0x4000){
                fail(Failure::Invalid);return 0;
            }else if(read16(p+6)!=c.id){
                ++stats.stale;
            }else{
                return complete(p,n,out,capacity);
            }
            if(++intervening>8){fail(Failure::Flood);return 0;}
        }
    }
public:
    Report stats;
    explicit Controller(Platform& platform,uint64_t generation=0):
        host(platform),expectedGeneration(generation){}
    Controller(const Controller&)=delete;
    Controller& operator=(const Controller&)=delete;
    ~Controller(){if(lease.generation)release(false);}
    Converter claimMuted(const Sink& tv,unsigned vic)override{
        if(lease.generation || !synchronized || !tv.allowsController(vic) || tv.edid.empty() ||
           !videoOutUhd(vic))return Converter::Unknown;
        timing=vic;
        legacy=tv.legacy();
        lease=host.reserve(tv,vic,expectedGeneration);
        if(!lease.eligible() || (expectedGeneration && lease.generation!=expectedGeneration) || !current()){
            fail(Failure::Lease);
            if(lease.generation)release(false);
            return Converter::Unknown;
        }
        if(!mute(true)){release(false);return Converter::Unknown;}
        return lease.chip;
    }
    bool current()override{return synchronized && lease.generation && host.current(lease.generation);}
    bool mute(bool hide)override{
        uint8_t reply[maxBytes]{};
        if(!transact(HdmiCommand::muteFlava(hide),reply,sizeof(reply)))return false;
        quiet=hide;
        if(!hide)managedCount=0;
        return true;
    }
    size_t exchange(const HdmiCommand& cmd,uint8_t *out,size_t capacity)override{
        if(!quiet || capacity<14 || !out || !timing)return 0;
        for(bool enable:{true,false}){
            auto expected=HdmiCommand::make(Converter::Flava3,timing,enable,legacy);
            if(expected && expected->size()==cmd.size() &&
               std::equal(cmd.bytes(),cmd.bytes()+cmd.size(),expected->bytes()))
                return transact(cmd,out,capacity);
        }
        return 0;
    }
    void release(bool clean)override{
        if(lease.generation)host.restore(lease.generation,clean && current());
        lease={};
        timing=0;
        managedCount=0;
        quiet=false;
    }
};
using Hardware=Controller<Mmio>;
}
}
