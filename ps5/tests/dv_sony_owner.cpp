// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_sony_owner.hpp"
#include <cassert>
#include <cstdio>

struct Io {
    static inline uint32_t fw=0x14220001;
    static inline int handles=0,deny=0,ioctlError=0;
    static inline bool acceptTiming=true,acceptData=true;
    static inline bool rejectOff=false,restoreAllm=false;
    static inline std::vector<bool> allmLog;
    static inline std::vector<uint32_t> ioctlLog;
    static uint32_t version(){return fw;}
    static int hdmi(bool control){
        assert(!handles);
        if(deny && (control || deny==1))return -EACCES;
        ++handles;
        return 0;
    }
    static void done(int fd){assert(fd==0 && handles==1);--handles;}
    static int allm(int fd,bool on){
        assert(!fd && handles==1);
        allmLog.push_back(on);
        return (restoreAllm && !on)?EIO:0;
    }
    static int ioctl(int fd,uint32_t request,const void *arg,size_t size){
        (void)arg;
        assert(!fd && handles==1 && size>=4);
        ioctlLog.push_back(request);
        if(request==plzdv::sony::kTimingIoctl)return acceptTiming?0:EIO;
        if(request==plzdv::sony::kHdmiDataIoctl)return acceptData?0:EIO;
        return ioctlError?ioctlError:0;
    }
    // Re-expose the constants the adapter reads through this namespace.
    static constexpr uint32_t kAllmIoctl=plzdv::sony::kAllmIoctl;
    static constexpr uint32_t kContentTypeIoctl=plzdv::sony::kContentTypeIoctl;
    static constexpr uint32_t kHdmiDataIoctl=plzdv::sony::kHdmiDataIoctl;
    static constexpr uint32_t kTimingIoctl=plzdv::sony::kTimingIoctl;
    static constexpr uint32_t kLinkConfigIoctl=plzdv::sony::kLinkConfigIoctl;
    static constexpr size_t kHdmiDataBytes=plzdv::sony::kHdmiDataBytes;
    static constexpr size_t kTimingBytes=plzdv::sony::kTimingBytes;
};

int main(){
    using plzdv::sony::Owner;
    using plzdv::sony::OwnerState;
    {
        // ABI shape matches the owner contract.
        Owner<Io> owner;
        const auto *v=owner.vtable();
        assert(v->version==PLZ_OWNER_ABI && v->bytes==sizeof(plz_dv_owner));
        assert(v->context==&owner && v->inspect && v->claim && v->query && v->restore);
    }
    plz_dv_snapshot snap{};
    {
        // Unsupported firmware inspects as a bound-but-unsupported owner.
        Io::fw=0;Io::handles=0;Io::deny=0;Io::allmLog.clear();
        Owner<Io> owner;
        assert(owner.inspect(42,&snap)==-ENODEV);
        assert(!owner.report().known());
    }
    Io::fw=0x14220000;
    {
        // Read-only capability probe succeeds without a lease.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(owner.report().state==OwnerState::Inspected && !owner.report().generation);
        assert(!Io::handles);
    }
    {
        // Read-only capability probe succeeds; the write-capable open is
        // refused later at query with a clear error and no lease.
        Io::deny=2;
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(owner.report().state==OwnerState::Inspected);
        assert(!owner.claim(9));
        uint8_t tx[512]{},rx[512]{};
        assert(owner.query(9,tx,rx,sizeof(rx))==-EACCES);
        assert(!owner.report().allmAcknowledged && !owner.report().dolbyVsifSubmitted);
        assert(!Io::handles);
        owner.restore(9,0);
    }
    Io::deny=0;
    {
        // Claim reserves the generation; query submits the measured records
        // and reports real ioctl acceptance. Dolby is never implied.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(!owner.claim(7) && owner.report().generation==7);
        assert(owner.report().state==OwnerState::Armed);
        uint8_t tx[512]{},rx[512]{};
        Io::allmLog.clear();Io::ioctlLog.clear();
        assert(!owner.query(7,tx,rx,sizeof(rx)));
        assert(owner.report().allmAcknowledged && owner.report().dataAccepted &&
               owner.report().timingAccepted);
        assert(!owner.report().dolbyVsifSubmitted);
        assert(Io::handles==1);
        assert(Io::ioctlLog==std::vector<uint32_t>{plzdv::sony::kTimingIoctl,plzdv::sony::kHdmiDataIoctl});
        owner.restore(7,0);
        assert(!Io::handles && !owner.report().generation);
    }
    {
        // Refused record lanes still prove the control path via ALLM; the
        // query succeeds but reports the unverified lanes and never claims
        // a Dolby slot.
        Owner<Io> owner;
        plz_dv_snapshot s{};
        owner.inspect(42,&s);
        owner.claim(1);
        Io::acceptTiming=Io::acceptData=false;
        Io::allmLog.clear();
        uint8_t tx[512]{},rx[512]{};
        assert(!owner.query(1,tx,rx,sizeof(rx)));
        assert(owner.report().allmAcknowledged && !owner.report().dataAccepted &&
               !owner.report().timingAccepted && !owner.report().dolbyVsifSubmitted);
        owner.restore(1,0);
        Io::acceptTiming=Io::acceptData=true;
    }
    {
        // Restore with ALLM off failure surfaces as RestoreFailed.
        Io::restoreAllm=true;Io::allmLog.clear();
        Owner<Io> owner;
        plz_dv_snapshot s{};
        owner.inspect(42,&s);
        owner.claim(3);
        uint8_t tx[512]{},rx[512]{};
        assert(!owner.query(3,tx,rx,sizeof(rx)) && owner.report().allmAcknowledged);
        owner.restore(3,0);
        assert(owner.report().state==OwnerState::RestoreFailed && !Io::handles);
        Io::restoreAllm=false;
    }
    {
        // Double claim is refused; claiming cannot race into a second lease.
        Owner<Io> owner;
        plz_dv_snapshot s{};
        owner.inspect(42,&s);
        assert(!owner.claim(5) && owner.claim(6)==-EBUSY && owner.report().generation==5);
        owner.restore(5,1);
    }
    puts("Sony OS owner passed measured-ioctl binding tests");
}