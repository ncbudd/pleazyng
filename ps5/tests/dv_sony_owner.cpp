// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_sony_owner.hpp"
#include "edid.hpp"
#include <cassert>
#include <cstdio>

struct Io {
    static inline uint32_t fw=0x14220001;
    static inline int handles=0,deny=0,ioctlError=0;
    static inline bool acceptTiming=true,acceptData=true;
    static inline bool rejectOff=false;
    static inline std::vector<bool> allmLog;
    static inline std::vector<uint32_t> ioctlLog;
    static inline std::vector<uint8_t> edidReply;
    static inline plz_output_sample sample{};
    static inline int edidRc=PLZ_EDID_READ;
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
        return (rejectOff && !on)?EIO:0;
    }
    static int ioctl(int fd,uint32_t request,const void *arg,size_t size){
        (void)arg;
        assert(!fd && handles==1 && size>=4);
        ioctlLog.push_back(request);
        if(request==plzdv::sony::kTimingIoctl)return acceptTiming?0:EIO;
        if(request==plzdv::sony::kHdmiDataIoctl)return acceptData?0:EIO;
        return ioctlError?ioctlError:0;
    }
    static int readVideoOutEdid(uint8_t *reply){
        assert(reply && edidReply.size()<=PLZ_VIDEOOUT_EDID_BYTES);
        if(edidRc!=PLZ_EDID_READ)return edidRc;
        if(edidReply.empty()){
            // Default: a block-count-prefixed standard EDID from the fixture.
            auto e=fixture::standard();
            fixture::fix(e);
            std::copy(e.begin(),e.end(),reply+1);
            reply[0]=uint8_t(e.size()/128);
            return PLZ_EDID_READ;
        }
        std::copy(edidReply.begin(),edidReply.end(),reply);
        return PLZ_EDID_READ;
    }
    static int readOutputSample(plz_output_sample *out){
        if(out)*out=sample;
        return 0;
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

static void qualifiedSample(){
    Io::sample={};
    Io::sample.modeRc=Io::sample.portRc=Io::sample.outputRc=0;
    Io::sample.mode.size=sizeof(Io::sample.mode);
    Io::sample.mode.resolution=12;
    Io::sample.mode.refresh=Io::sample.portRefresh=Io::sample.outputRefresh=3;
    Io::sample.width=3840;Io::sample.height=2160;
    Io::sample.dynamicRange=1;
    Io::sample.flags=0;
}

static void rawCommand(uint8_t *tx,size_t size){
    memset(tx,0,128);
    tx[0]=0;                    // HdmiCommand leaves the header byte clear
    tx[1]=plzdv::sony_hdmi::kIccHdmiService;
    tx[2]=0;tx[3]=0x40;         // type 0x4000
    tx[8]=uint8_t(size);tx[9]=uint8_t(size>>8);
    tx[12]=1;                   // FLAVA3 program discriminator
    tx[13]=uint8_t(size-12);
}

int main(){
    using plzdv::sony::Owner;
    using plzdv::sony::OwnerState;
    using namespace plzdv;
    {
        Owner<Io> owner;
        const auto *v=owner.vtable();
        assert(v->version==PLZ_OWNER_ABI && v->bytes==sizeof(plz_dv_owner));
        assert(v->context==&owner && v->inspect && v->claim && v->query && v->restore);
    }
    plz_dv_snapshot snap{};
    Io::fw=0;
    {
        // Unsupported firmware inspects as unavailable.
        Io::handles=0;Io::deny=0;
        Owner<Io> owner;
        assert(owner.inspect(42,&snap)==-ENODEV);
        assert(!owner.report().known());
    }
    Io::fw=0x14220000;
    qualifiedSample();
    {
        // A live qualified sample and EDID yield a real snapshot with the
        // normalized EDID, the VIC and the required properties.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(owner.report().state==OwnerState::Inspected);
        assert(snap.generation && snap.properties==PLZ_OWNER_REQUIRED);
        assert(snap.vic==97 && snap.edid_bytes && snap.edid_bytes<=sizeof(snap.edid));
        assert(!Io::handles);
        // A bad live sample settles with -EAGAIN.
        Io::sample.portRc=PLZ_VO_NO_PORT;
        assert(owner.inspect(42,&snap)==-EAGAIN);
        qualifiedSample();
    }
    {
        // Read-only capability probe succeeds; the write-capable open is
        // refused at query with a clear error and no lease.
        Io::deny=2;
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(owner.report().state==OwnerState::Inspected);
        assert(!owner.claim(snap.generation));
        uint8_t tx[128]{},rx[2048]{};
        rawCommand(tx,48);
        assert(owner.query(snap.generation,tx,rx,100)==-EACCES);
        assert(!owner.report().allmAcknowledged && !owner.report().programRefused);
        assert(!Io::handles);
        owner.restore(snap.generation,0);
        Io::deny=0;
    }
    Io::deny=0;
    {
        // Claim reserves the generation; query frames the raw command as an
        // icc Request, submits the measured records and refuses the converter
        // program with a documented remote status. Dolby is never implied.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(!owner.claim(snap.generation) && owner.report().generation==snap.generation);
        assert(owner.report().state==OwnerState::Armed);
        uint8_t tx[128]{},rx[2048]{};
        rawCommand(tx,48);
        Io::allmLog.clear();Io::ioctlLog.clear();
        assert(!owner.query(snap.generation,tx,rx,100));
        // tx was framed as a Request.
        assert(tx[0]==0x42 && plzdv::icc::read16(tx+4)==3);
        assert(plzdv::icc::read16(tx+6) && plzdv::icc::read16(tx+8)>=32);
        assert(plzdv::icc::sum(tx,plzdv::icc::read16(tx+8))==plzdv::icc::read16(tx+10));
        // Reply envelope matches what the arbiter's complete() validates.
        assert(rx[0]==0x42 && rx[1]==sony_hdmi::kIccHdmiService);
        assert(plzdv::icc::read16(rx+2)==0x4000 && plzdv::icc::read16(rx+4)==3);
        assert(plzdv::icc::read16(rx+6)==plzdv::icc::read16(tx+6));
        assert(plzdv::icc::read16(rx+8)==14 && plzdv::icc::read16(rx+10)==0);
        assert(plzdv::icc::read16(rx+12)==sony::kRemoteProgramUnavailable);
        assert(owner.report().programRefused && owner.report().allmAcknowledged &&
               owner.report().dataAccepted && owner.report().timingAccepted);
        assert(!owner.report().dolbyVsifSubmitted);
        assert(Io::handles==1);
        assert(Io::ioctlLog==std::vector<uint32_t>{sony::kTimingIoctl,sony::kHdmiDataIoctl});
        owner.restore(snap.generation,0);
        assert(!Io::handles && !owner.report().generation);
    }
    {
        // Claim against the wrong generation is refused.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(owner.claim(snap.generation+1)==-EINVAL);
    }
    {
        // Restore with ALLM off failure surfaces as RestoreFailed.
        Io::rejectOff=true;Io::allmLog.clear();
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(!owner.claim(snap.generation));
        uint8_t tx[128]{},rx[2048]{};
        rawCommand(tx,48);
        assert(!owner.query(snap.generation,tx,rx,100) && owner.report().allmAcknowledged);
        owner.restore(snap.generation,0);
        assert(owner.report().state==OwnerState::RestoreFailed && !Io::handles);
        Io::rejectOff=false;
    }
    {
        // Double claim is refused.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(!owner.claim(snap.generation) && owner.claim(snap.generation)==-EBUSY);
        owner.restore(snap.generation,1);
    }
    {
        // A malformed raw command is refused before any ioctl.
        Owner<Io> owner;
        assert(!owner.inspect(42,&snap));
        assert(!owner.claim(snap.generation));
        uint8_t tx[128]{},rx[2048]{};
        rawCommand(tx,48);
        tx[1]=0xff;
        Io::ioctlLog.clear();
        assert(owner.query(snap.generation,tx,rx,100)==-EPROTO);
        assert(Io::ioctlLog.empty());
        owner.restore(snap.generation,0);
    }
    puts("Sony OS owner passed measured-ioctl binding and framing tests");
}
