// SPDX-License-Identifier: GPL-3.0-or-later
// Sony OS display owner backed by the included ICC helper payload.
// The helper is launched through the console's loopback ELF loader and only
// forwards framed HDMI (service 0x10, type 0) commands to the ICC mailbox.
#pragma once
#include "dv_owner.h"
#include "dv_sony_owner.hpp"
#include <algorithm>
#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <thread>

#if defined(EVO_TARGET_PS5)
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#if __has_include("evo_boot_log.h")
#include "evo_boot_log.h"
#define PLZ_SONY_LOG(...) evo_boot_log(__VA_ARGS__)
#endif
#endif
#ifndef PLZ_SONY_LOG
#define PLZ_SONY_LOG(...) ((void)0)
#endif

namespace plzdv::sony::driver {

namespace detail {
inline constexpr unsigned kHelperPort=19124;
inline constexpr unsigned kElfldrPort=9021;
inline constexpr uint32_t kReqMagic=0x31515644u;
inline constexpr uint32_t kRspMagic=0x31525644u;
inline constexpr size_t kIccMax=0x7f0;
inline constexpr size_t kMaxBytes=2032;

#if defined(EVO_TARGET_PS5)
#include "dv_sony_helper_elf.hpp"
#endif
inline uint16_t read16(const uint8_t *p){return uint16_t(p[0]|(uint16_t(p[1])<<8));}
inline void write16(uint8_t *p,uint16_t v){p[0]=uint8_t(v);p[1]=uint8_t(v>>8);}
inline size_t frame_request(const uint8_t *raw,size_t rawLen,uint16_t id,uint8_t *out,size_t capacity){
    if(!raw||!out||rawLen<12||rawLen>128)return 0;
    const size_t outer=rawLen<32?32:rawLen;
    if(outer>capacity)return 0;
    std::memset(out,0,outer);
    std::memcpy(out,raw,rawLen);
    out[0]=0x42;out[4]=3;out[5]=0;
    write16(out+6,id);
    write16(out+8,uint16_t(outer));
    out[10]=out[11]=0;
    unsigned sum=0;for(size_t i=0;i<outer;i++)if(i!=10&&i!=11)sum+=out[i];
    write16(out+10,uint16_t(sum));
    return outer;
}
} // namespace detail

#if defined(EVO_TARGET_PS5)
namespace detail {

struct ReqHdr { uint32_t magic; uint16_t len; uint16_t reserved; };
struct RspHdr { uint32_t magic; int32_t status; uint16_t len; uint16_t reserved; };

struct HelperState {
    std::mutex io;
    int fd=-1;
    std::atomic<bool> connected{false};
    std::atomic<bool> workerStarted{false};
    std::atomic<uint16_t> nextId{0x4100};
    std::atomic<uint64_t> nextGeneration{1};
    std::atomic<uint64_t> lastGeneration{0};
    std::atomic<bool> held{false};
    std::atomic<bool> published{false};
    std::atomic<int> inspectReason{0};
    std::atomic<bool> launchLogged{false};
    std::atomic<uint32_t> firmware{0};
    uint64_t heldGeneration=0;
    std::atomic<unsigned> sent{0},failed{0};
};
inline HelperState& state(){static HelperState *s=new HelperState();return *s;}
enum InspectReason { kInspectOk=0,kInspectNoHelper=1,kInspectEdidUnavailable=2,
                     kInspectEdidFailed=3,kInspectMode=4,kInspectEdidSize=5 };
inline void note_inspect(int reason,const char *why){
    (void)why;
    HelperState&h=state();
    const int prev=h.inspectReason.exchange(reason,std::memory_order_relaxed);
    if(prev!=reason)PLZ_SONY_LOG("dv owner: inspect unavailable: %s",why);
}

inline int connect_loopback(unsigned port,int timeoutMs){
    int fd=socket(AF_INET,SOCK_STREAM,0);
    if(fd<0)return -1;
    struct timeval tv{}; tv.tv_sec=timeoutMs/1000; tv.tv_usec=(timeoutMs%1000)*1000;
    setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));
    setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&tv,sizeof(tv));
    struct sockaddr_in a{};a.sin_family=AF_INET;a.sin_port=htons(uint16_t(port));
    a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    if(connect(fd,reinterpret_cast<struct sockaddr*>(&a),sizeof(a))!=0){close(fd);return -1;} // connect-ok: loopback helper socket with bounded timeout
    return fd;
}
inline bool send_all(int fd,const void *data,size_t n){
    const uint8_t *p=static_cast<const uint8_t*>(data);
    while(n){
        ssize_t r=send(fd,p,n,MSG_NOSIGNAL);
        if(r<0&&errno==EINTR)continue;
        if(r<=0)return false;
        p+=r;n-=size_t(r);
    }
    return true;
}
inline bool recv_all(int fd,void *data,size_t n){
    uint8_t *p=static_cast<uint8_t*>(data);
    while(n){
        ssize_t r=recv(fd,p,n,0);
        if(r<0&&errno==EINTR)continue;
        if(r<=0)return false;
        p+=r;n-=size_t(r);
    }
    return true;
}
inline bool launch_helper(){
    const uint32_t firmware=state().firmware.load(std::memory_order_relaxed);
    const uint32_t base=firmware&0xffff0000u;
    const unsigned char *elf=nullptr;
    unsigned elfSize=0;
    if(base==0x13600000u){elf=kSonyHelperElf1360;elfSize=kSonyHelperElf1360Size;}
    else if(base==0x14000000u||base==0x14100000u||base==0x14200000u||base==0x14220000u){
        elf=kSonyHelperElf14xx;elfSize=kSonyHelperElf14xxSize;
    }
    if(!elf||!elfSize)return false;
    int fd=connect_loopback(kElfldrPort,500);
    if(fd<0)return false;
    bool ok=send_all(fd,elf,elfSize);
    close(fd);
    return ok;
}
inline void worker(){
    HelperState&h=state();
    for(;;){
        if(!h.connected.load(std::memory_order_acquire)){
            int fd=connect_loopback(kHelperPort,1000);
            if(fd<0){
                if(launch_helper()){
                    for(unsigned i=0;i<40&&fd<0;i++){
                        usleep(50*1000);
                        fd=connect_loopback(kHelperPort,200);
                    }
                }else if(!h.launchLogged.exchange(true,std::memory_order_relaxed)){
                    PLZ_SONY_LOG("dv owner: loopback helper loader unavailable; retrying");
                }
            }
            if(fd>=0){
                bool stored=false;
                {
                    std::lock_guard<std::mutex> lock(h.io);
                    if(h.fd<0){h.fd=fd;h.connected.store(true,std::memory_order_release);stored=true;}
                }
                if(stored){
                    h.published.store(false,std::memory_order_release);
                    h.launchLogged.store(false,std::memory_order_relaxed);
                    PLZ_SONY_LOG("dv owner: ICC helper connected");
                    pleazyng_dv_refresh_videoout();
                    usleep(200*1000);
                    continue;
                }
                close(fd);
            }
        }else if(!h.published.load(std::memory_order_acquire)){
            // Let a promotion or a late display read publish the offer.
            pleazyng_dv_refresh_videoout();
        }
        usleep(500*1000);
    }
}

inline int inspect_cb(void *,int32_t,plz_dv_snapshot *out){
    if(!out)return -EINVAL;
    HelperState&h=state();
    if(!h.connected.load(std::memory_order_acquire)){note_inspect(kInspectNoHelper,"helper not connected");return -EAGAIN;}
    int read=0;
    const Sink tv=plzdv::sony::readDisplay(read);
    if(read==PLZ_EDID_READ_FAILED){note_inspect(kInspectEdidFailed,"live EDID read failed");return -EAGAIN;}
    if(read!=PLZ_EDID_READ||tv.edid.empty()){note_inspect(kInspectEdidUnavailable,"live EDID unavailable");return -EINVAL;}
    const plz_link_report link=pleazyng_videoout_link();
    const plz_output_sample &mode=link.active;
    const unsigned vic=plz_output_vic(&mode);
    if(!vic||!videoOutUhd(vic)||!tv.allowsController(vic)||
       mode.dynamicRange!=1||(mode.flags&1)){note_inspect(kInspectMode,"current mode is not a 4K SDR Standard DV link");return -EINVAL;}
    if(tv.edid.size()>sizeof(out->edid)){note_inspect(kInspectEdidSize,"normalized EDID exceeds snapshot");return -EINVAL;}
    const uint64_t generation=h.nextGeneration.fetch_add(1,std::memory_order_relaxed);
    h.lastGeneration.store(generation,std::memory_order_release);
    out->generation=generation;
    out->properties=PLZ_OWNER_REQUIRED;
    out->vic=vic;
    out->edid_bytes=uint32_t(tv.edid.size());
    std::copy(tv.edid.begin(),tv.edid.end(),out->edid);
    h.published.store(true,std::memory_order_release);
    const int prev=h.inspectReason.exchange(kInspectOk,std::memory_order_relaxed);
    if(prev!=kInspectOk)PLZ_SONY_LOG("dv owner: offer published vic=%u generation=%llu",vic,(unsigned long long)generation);
    return 0;
}

inline int claim_cb(void *,uint64_t generation){
    HelperState&h=state();
    if(!generation||generation!=h.lastGeneration.load(std::memory_order_acquire))return -ESTALE;
    if(!h.connected.load(std::memory_order_acquire))return -ENOTSUP;
    bool expected=false;
    if(!h.held.compare_exchange_strong(expected,true,std::memory_order_acq_rel))return -EBUSY;
    h.heldGeneration=generation;
    PLZ_SONY_LOG("dv owner: claim generation=%llu",(unsigned long long)generation);
    return 0;
}

inline int query_cb(void *,uint64_t generation,uint8_t *tx,uint8_t *rx,unsigned budgetMs){
    HelperState&h=state();
    if(!tx||!rx)return -EINVAL;
    if(!h.held.load(std::memory_order_acquire)||generation!=h.heldGeneration)return -ESTALE;
    const size_t rawLen=read16(tx+8);
    if(rawLen<16||rawLen>128||tx[1]!=0x10||tx[2]!=0||tx[3]!=0)return -EINVAL;
    uint16_t id=h.nextId.fetch_add(1,std::memory_order_relaxed);
    if(!id)id=h.nextId.fetch_add(1,std::memory_order_relaxed);
    uint8_t req[kMaxBytes]{};
    const size_t outer=frame_request(tx,rawLen,id,req,sizeof(req));
    if(!outer||outer>kMaxBytes)return -EINVAL;
    std::memcpy(tx,req,outer);

    uint8_t rep[kMaxBytes]{};
    size_t repLen=0;
    int rc=0;
    {
        std::lock_guard<std::mutex> lock(h.io);
        if(h.fd<0||!h.connected.load(std::memory_order_acquire))return -ENOTSUP;
        const int fd=h.fd;
        const int timeout=std::clamp<int>(int(budgetMs)>20?int(budgetMs)-5:20,10,5000);
        struct timeval tv{}; tv.tv_sec=timeout/1000; tv.tv_usec=(timeout%1000)*1000;
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&tv,sizeof(tv));
        ReqHdr hdr{kReqMagic,uint16_t(outer),0};
        bool ok=send_all(fd,&hdr,sizeof(hdr))&&send_all(fd,req,outer);
        RspHdr rsp{};
        if(ok)ok=recv_all(fd,&rsp,sizeof(rsp));
        if(!ok){
            close(fd);h.fd=-1;h.connected.store(false,std::memory_order_release);
            h.published.store(false,std::memory_order_release);
            h.failed.fetch_add(1,std::memory_order_relaxed);
            PLZ_SONY_LOG("dv owner: helper socket lost during query");
            return errno==EAGAIN||errno==EWOULDBLOCK?-ETIMEDOUT:-EIO;
        }
        if(rsp.magic!=kRspMagic||rsp.reserved!=0||rsp.len>kIccMax||rsp.status!=0){
            rc=rsp.status<0?rsp.status:-EPROTO;
            if(rc==-EBUSY||rc==-ETIMEDOUT||rc==-EINVAL||rc==-EPROTO)h.failed.fetch_add(1,std::memory_order_relaxed);
        }else{
            repLen=rsp.len;
            if(repLen<14||!recv_all(fd,rep,repLen)){
                close(fd);h.fd=-1;h.connected.store(false,std::memory_order_release);
                h.failed.fetch_add(1,std::memory_order_relaxed);
                PLZ_SONY_LOG("dv owner: helper reply truncated");
                return -EIO;
            }
        }
    }
    if(rc){PLZ_SONY_LOG("dv owner: query id=%04x rc=%d",id,rc);return rc;}
    if(repLen<14||repLen>kMaxBytes||rep[0]!=0x42||rep[1]!=0x10||
       (rep[2]!=0||rep[3]!=0x40)||rep[4]!=3||rep[5]!=0||
       read16(rep+6)!=id||read16(rep+8)!=uint16_t(repLen))return -EPROTO;
    // The platform query contract consumes the checksum field before the
    // controller validates the reply. The hardware echoes the request sum.
    rep[10]=rep[11]=0;
    std::memcpy(rx,rep,repLen);
    h.sent.fetch_add(1,std::memory_order_relaxed);
    PLZ_SONY_LOG("dv owner: query id=%04x bytes=%zu ok",id,repLen);
    return 0;
}

inline void restore_cb(void *,uint64_t generation,int){
    (void)generation;
    state().held.store(false,std::memory_order_release);
    PLZ_SONY_LOG("dv owner: release generation=%llu",(unsigned long long)generation);
}
} // namespace detail
#endif

inline bool installDriver(){
#if defined(EVO_TARGET_PS5)
    static std::once_flag once;
    static bool bound=false;
    std::call_once(once,[]{
        const uint32_t version=SonyDevices::version();
        if(!SonyDevices::dolbyFirmwareEligible(version))return;
        detail::state().firmware.store(version,std::memory_order_relaxed);
        static plz_dv_owner api{};
        api.version=PLZ_OWNER_ABI;
        api.bytes=sizeof(plz_dv_owner);
        api.context=nullptr;
        api.inspect=detail::inspect_cb;
        api.claim=detail::claim_cb;
        api.query=detail::query_cb;
        api.restore=detail::restore_cb;
        bound=pleazyng_dv_bind_videoout(&api)!=0;
        PLZ_SONY_LOG("dv owner: bind firmware=0x%08x bound=%d",version,bound?1:0);
        if(bound){
            auto&h=detail::state();
            bool expected=false;
            if(h.workerStarted.compare_exchange_strong(expected,true))std::thread(detail::worker).detach();
        }
    });
    return bound;
#else
    return false;
#endif
}

inline bool driverReady(){
#if defined(EVO_TARGET_PS5)
    return detail::state().connected.load(std::memory_order_acquire);
#else
    return false;
#endif
}
inline unsigned driverSent(){
#if defined(EVO_TARGET_PS5)
    return detail::state().sent.load(std::memory_order_relaxed);
#else
    return 0;
#endif
}

} // namespace plzdv::sony::driver
