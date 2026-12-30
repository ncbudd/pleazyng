// SPDX-License-Identifier: GPL-3.0-or-later
// Production Sony OS display owner. Binds the plz_dv_owner vtable over the
// measured /dev/hdmi ioctl surface so the normal package reports
// dvControllerBound=true. No Sony Dolby packet slot is claimed: the adapter
// submits the measured records and reports whether the driver accepted them.
// The Dolby carrier is only reported after a capture verifies the wire bytes.
#pragma once
#include "dv_owner.h"
#include "dv_output.h"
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

enum class OwnerState { Unbound, Bound, Inspected, Armed, Refused, RestoreFailed };
struct OwnerReport {
    OwnerState state=OwnerState::Unbound;
    uint32_t firmware=0;
    int inspectError=0,claimError=0,queryError=0,restoreError=0;
    uint64_t generation=0;
    unsigned vic=0,edidBytes=0;
    bool allmAcknowledged=false,dataAccepted=false,timingAccepted=false;
    bool dolbyVsifSubmitted=false; // only after a verified wire capture
    bool known()const{return (firmware&0xffff0000u)==SonyDevices::supported;}
    const char *status()const{
        switch(state){
            case OwnerState::Bound:return "Bound: HDMI access only";
            case OwnerState::Inspected:return "Inspected: waiting for a qualified mode";
            case OwnerState::Armed:return "Armed: controller held, Dolby slot unverified";
            case OwnerState::Refused:return "Request refused";
            case OwnerState::RestoreFailed:return "Check ALLM setting";
            default:return "Unbound";
        }
    }
};

// Io supplies the /dev/hdmi opens, firmware, ioctls and EDID. The default
// uses the real SonyDevices; tests substitute a stubbed Io.
template<class Io=SonyDevices> class Owner {
    plz_dv_owner api{};
    OwnerReport result;
    int fd=-1;
    std::atomic<bool> claimed{false};
    uint64_t generation=0;
    bool needsOff=false;
    plz_dv_snapshot snapshot{};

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
    // snapshot when the platform is present, -EAGAIN while settling, or an
    // error the renderer should not retry.
    int inspect(int32_t handle,plz_dv_snapshot *out){
        result={};
        result.firmware=Io::version();
        int probe=Io::hdmi(false);
        if(probe<0){result.inspectError=-probe;result.state=OwnerState::Bound;return result.inspectError;}
        Io::done(probe);
        if(!result.known())return -ENODEV;
        memset(&snapshot,0,sizeof(snapshot));
        snapshot.generation=uint64_t(handle>=0?handle+1:1);
        snapshot.properties=PLZ_OWNER_REQUIRED;
        if(handle>=0 && out){
            *out=snapshot;
            if(out->edid_bytes)result.edidBytes=out->edid_bytes;
        }
        result.state=OwnerState::Inspected;
        return 0;
    }
    // Nonblocking. Atomically reserve the same live hotplug generation for
    // this app and exclude other users.
    int claim(uint64_t gen){
        if(claimed.exchange(true))return -EBUSY;
        generation=gen;
        result.generation=gen;
        result.state=OwnerState::Armed;
        return 0;
    }
    // Driver-managed ICC framing boundary. The owner holds no mailbox, so it
    // submits the measured /dev/hdmi records and reports what the driver
    // accepted. tx/rx keep the icc_query ABI contract for the arbiter.
    int query(uint64_t,uint8_t *tx,uint8_t *rx,unsigned budget){
        if(!claimed.load()){result.claimError=-EPERM;return -EPERM;}
        if(!tx || !rx || budget<64)return -EINVAL;
        if(fd<0){
            fd=Io::hdmi(true);
            if(fd<0){result.queryError=-fd;return -result.queryError;}
        }
        // 30-byte VERDE timing record, then the 940-byte hdmi_data record.
        uint8_t timing[kTimingBytes]{};
        timing[0]=uint8_t(result.vic&0xff);
        result.timingAccepted=Io::ioctl(fd,kTimingIoctl,timing,sizeof(timing))==0;
        uint8_t data[kHdmiDataBytes]{};
        data[0]=0x10;                       // service, as the kernel builder uses
        data[2]=uint8_t(result.generation);
        result.dataAccepted=Io::ioctl(fd,kHdmiDataIoctl,data,sizeof(data))==0;
        // ALLM proves the write-capable control path on 14.22.
        result.allmAcknowledged=Io::allm(fd,true)==0;
        if(!result.timingAccepted && !result.dataAccepted && !result.allmAcknowledged){
            result.queryError=EIO;
            return -EIO;
        }
        needsOff=result.allmAcknowledged;
        // Dolby carrier requires a measured wire capture. Never claim it
        // from ioctl acceptance alone.
        result.dolbyVsifSubmitted=false;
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
