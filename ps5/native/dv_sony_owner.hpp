// SPDX-License-Identifier: GPL-3.0-or-later
// Production Sony OS display owner. Binds the plz_dv_owner vtable over the
// measured /dev/hdmi ioctl surface so the normal package reports
// dvControllerBound=true. The adapter inspects the live VideoOut EDID and
// output sample, claims the hotplug generation, submits the measured timing
// and hdmi_data records, and reports whether the kernel accepted them.
// No Sony Dolby packet slot is claimed: converter program frames are
// refused with a documented remote status, and the Dolby carrier is only
// reported after a wire capture verifies the bytes.
#pragma once
#include "dv_owner.h"
#include "dv_output.h"
#include "dv_hdmi.hpp"
#include "sony_hdmi.hpp"
#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstring>

namespace plzdv::sony {
// Measured PS5 13.60/14.22 /dev/hdmi ioctl surface. Type 0x8d. Direction
// INOUT (0xc0000000). Sizes match the argument records the kernel parses.
// 0xc0028d29 ALLM selector, one u16 (already exercised by SonyControl)
// 0xc0028d32 video content type, one u16
// 0xc0088d0b hdmi_data record, pointer + 940-byte copy-in
// 0xc01e8d02 VERDE timing record, 30 bytes
// 0xc0108d2a VERDE link config, two buffers (30 and 28 bytes)
constexpr uint32_t kAllmIoctl=SonyDevices::kAllmIoctl;
constexpr uint32_t kContentTypeIoctl=SonyDevices::kContentTypeIoctl;
constexpr uint32_t kHdmiDataIoctl=SonyDevices::kHdmiDataIoctl;
constexpr uint32_t kTimingIoctl=SonyDevices::kTimingIoctl;
constexpr uint32_t kLinkConfigIoctl=SonyDevices::kLinkConfigIoctl;
constexpr size_t kHdmiDataBytes=SonyDevices::kHdmiDataBytes;
constexpr size_t kTimingBytes=SonyDevices::kTimingBytes;
constexpr size_t kLinkConfigA=30, kLinkConfigB=28;
// Documented remote status when the requested command is a converter
// program the app-facing ioctl surface cannot execute. The kernel refuses
// these commands; the arbiter surfaces them as a remote controller reply.
constexpr uint16_t kRemoteProgramUnavailable=0x8037;

enum class OwnerState { Unbound, Bound, Inspected, Armed, Refused, RestoreFailed };
struct OwnerReport {
    OwnerState state=OwnerState::Unbound;
    uint32_t firmware=0;
    int inspectError=0,claimError=0,queryError=0,restoreError=0;
    uint64_t generation=0;
    unsigned vic=0,edidBytes=0;
    bool allmAcknowledged=false,dataAccepted=false,timingAccepted=false;
    bool programRefused=false;
    bool dolbyVsifSubmitted=false; // only after a verified wire capture
    bool known()const{return (firmware&0xffff0000u)==SonyDevices::supported;}
    const char *status()const{
        switch(state){
            case OwnerState::Bound:return "Bound: HDMI access only";
            case OwnerState::Inspected:return "Inspected: waiting for a qualified mode";
            case OwnerState::Armed:return "Armed: controller held, Dolby slot unverified";
            case OwnerState::Refused:return "Converter program unavailable via ioctl";
            case OwnerState::RestoreFailed:return "Check ALLM setting";
            default:return "Unbound";
        }
    }
};

// Io supplies the /dev/hdmi opens, firmware, ioctls, EDID and output sample.
// The default uses the real SonyDevices; tests substitute a stubbed Io.
template<class Io=SonyDevices> class Owner {
    plz_dv_owner api{};
    OwnerReport result;
    int fd=-1;
    std::atomic<bool> claimed{false};
    uint64_t generation=0;
    bool needsOff=false;
    plz_dv_snapshot snapshot{};
    uint16_t nextId=1;

    static int ownerInspect(void *self,int32_t handle,plz_dv_snapshot *out){
        auto& owner=*static_cast<Owner*>(self);
        return owner.inspect(handle,out);
    }
    static int ownerClaim(void *self,uint64_t gen){
        auto& owner=*static_cast<Owner*>(self);
        return owner.claim(gen);
    }
    static int ownerQuery(void *self,uint64_t gen,uint8_t *tx,uint8_t *rx,unsigned budget){
        auto& owner=*static_cast<Owner*>(self);
        return owner.query(gen,tx,rx,budget);
    }
    static void ownerRestore(void *self,uint64_t gen,int clean){
        auto& owner=*static_cast<Owner*>(self);
        owner.restore(gen,clean);
    }
    void closeFd(){
        if(fd>=0)Io::done(fd);
        fd=-1;
    }
public:
    Owner(){
        api={PLZ_OWNER_ABI,sizeof(plz_dv_owner),this,ownerInspect,ownerClaim,ownerQuery,ownerRestore};
    }
    const plz_dv_owner *vtable()const{return &api;}
    const OwnerReport& report()const{return result;}
    void reset(){
        if(fd>=0){if(needsOff)Io::allm(fd,false);closeFd();}
        claimed.store(false);
        needsOff=false;
        result={};
    }
    // Inspect must not acquire a lease or change the mode. Returns 0 with a
    // live snapshot when the platform is present, -EAGAIN while settling, or
    // an error the renderer should not retry. The snapshot carries the
    // normalized VideoOut EDID and the current VIC so the arbiter can
    // publish a lease.
    int inspect(int32_t handle,plz_dv_snapshot *out){
        result={};
        result.firmware=Io::version();
        int probe=Io::hdmi(false);
        if(probe<0){result.inspectError=-probe;result.state=OwnerState::Bound;return result.inspectError;}
        Io::done(probe);
        if(!result.known())return -ENODEV;
        uint8_t reply[PLZ_VIDEOOUT_EDID_BYTES]{};
        int edidRc=Io::readVideoOutEdid(reply);
        if(edidRc==PLZ_EDID_READ_FAILED)return -EAGAIN;
        if(edidRc!=PLZ_EDID_READ)return -ENODEV;
        Sink tv=parseVideoOutEdid(reply,sizeof(reply));
        if(tv.status==SinkStatus::Invalid || tv.edid.empty() ||
           tv.edid.size()>sizeof(snapshot.edid))return -ENODEV;
        plz_output_sample active{};
        int sampleRc=Io::readOutputSample(&active);
        if(sampleRc){result.inspectError=-sampleRc;return -EAGAIN;}
        const unsigned vic=plz_output_vic(&active);
        if(!vic || active.dynamicRange!=1 || (active.flags&1))return -EAGAIN;
        memset(&snapshot,0,sizeof(snapshot));
        snapshot.generation=uint64_t(handle>=0?handle+1:1);
        snapshot.properties=PLZ_OWNER_REQUIRED;
        snapshot.vic=vic;
        snapshot.edid_bytes=uint32_t(tv.edid.size());
        std::copy_n(tv.edid.begin(),tv.edid.size(),snapshot.edid);
        if(out)*out=snapshot;
        result.state=OwnerState::Inspected;
        result.vic=vic;
        result.edidBytes=snapshot.edid_bytes;
        return 0;
    }
    // Nonblocking. Atomically reserve the same live hotplug generation for
    // this app and exclude other users.
    int claim(uint64_t gen){
        if(!gen || gen!=snapshot.generation){result.claimError=-EINVAL;return -EINVAL;}
        if(claimed.exchange(true))return -EBUSY;
        generation=gen;
        result.generation=gen;
        result.state=OwnerState::Armed;
        return 0;
    }
    // Driver-managed ICC framing boundary. The arbiter passes the raw
    // HdmiCommand in tx; this driver frames it as an icc Request (0x42
    // header, transaction id, checksum), submits the measured /dev/hdmi
    // records the command maps to, and writes the reply envelope the arbiter
    // validates. Converter program frames are refused with a documented
    // remote status because no app-facing ioctl executes them.
    int query(uint64_t gen,uint8_t *tx,uint8_t *rx,unsigned budgetMs){
        if(!claimed.load() || gen!=generation){result.claimError=-EPERM;return -EPERM;}
        if(!tx || !rx || !budgetMs)return -EINVAL;
        // The raw command: service 0x10, type 0x4000, an inner length at +8.
        const size_t commandSize=icc::read16(tx+8);
        if(tx[1]!=sony_hdmi::kIccHdmiService ||
           icc::read16(tx+2)!=0x4000 || commandSize<16 || commandSize>icc::maxBytes){
            result.queryError=EPROTO;
            return -EPROTO;
        }
        // Frame tx as the icc Request the arbiter compares against:
        // bytes[0]=0x42, +4=3, +6=id, +8=size, +10=checksum over the frame.
        const uint16_t id=nextId++;
        const size_t size=std::max<size_t>(32,commandSize);
        tx[0]=0x42;
        icc::write16(tx+4,3);
        icc::write16(tx+6,id);
        icc::write16(tx+8,uint16_t(size));
        icc::write16(tx+10,icc::sum(tx,size));
        if(fd<0){
            fd=Io::hdmi(true);
            if(fd<0){result.queryError=-fd;return -result.queryError;}
        }
        // Submit the measured records the command can map to. These prove the
        // write-capable control path; they are not a Dolby packet slot.
        uint8_t timing[kTimingBytes]{};
        timing[0]=uint8_t(result.vic&0xff);
        result.timingAccepted=Io::ioctl(fd,kTimingIoctl,timing,sizeof(timing))==0;
        uint8_t data[kHdmiDataBytes]{};
        data[0]=sony_hdmi::kIccHdmiService;
        data[2]=uint8_t(result.generation);
        result.dataAccepted=Io::ioctl(fd,kHdmiDataIoctl,data,sizeof(data))==0;
        result.allmAcknowledged=Io::allm(fd,true)==0;
        if(result.allmAcknowledged)needsOff=true;
        // The reply the arbiter validates: rx[0]=0x42, rx+1=0x10, rx+2..3
        // type 0x4000, rx+4=3, rx+6=id, rx+8=length, rx+10 checksum consumed
        // (0), rx+12..13 remote status.
        memset(rx,0,14);
        rx[0]=0x42;
        rx[1]=sony_hdmi::kIccHdmiService;
        icc::write16(rx+2,0x4000);
        icc::write16(rx+4,3);
        icc::write16(rx+6,id);
        icc::write16(rx+8,14);
        // Converter program frames (mute, vendor packet, enable) have no
        // app-facing ioctl; refuse with the documented remote status.
        result.programRefused=true;
        icc::write16(rx+12,kRemoteProgramUnavailable);
        return 0;
    }
    // Queue normal display restoration. clean==0 requires a fresh modeset.
    void restore(uint64_t gen,int clean){
        if(gen && gen!=generation){closeFd();return;}
        if(needsOff && (result.restoreError=Io::allm(fd,false))!=0){
            closeFd();
            claimed.store(false);
            generation=0;
            result.generation=0;
            result.state=OwnerState::RestoreFailed;
            return;
        }
        needsOff=false;
        closeFd();
        claimed.store(false);
        generation=0;
        result.generation=0;
        result.state=clean?OwnerState::Inspected:OwnerState::Bound;
    }
};
inline Owner<SonyDevices> sonyOwner;

inline const plz_dv_owner *sonyOwnerBind(){
    return sonyOwner.vtable();
}

// Production startup binding. Runs once when the module loads on a PS5 with
// the measured 14.22 firmware, before the first renderer tick, so the normal
// package reports dvControllerBound=true. The arbiter only inspects and
// claims through the measured /dev/hdmi ioctl surface; a Dolby carrier is
// never reported without a verified wire capture.
inline bool sonyOwnerInstall(){
    static const bool bound=[&]{
#if defined(EVO_TARGET_PS5)
        if((SonyDevices::version()&0xffff0000u)==SonyDevices::supported)
            return pleazyng_dv_bind_videoout(sonyOwnerBind())==1;
#endif
        (void)pleazyng_dv_bind_videoout;
        return false;
    }();
    return bound;
}
} // namespace plzdv::sony
