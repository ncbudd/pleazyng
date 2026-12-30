// SPDX-License-Identifier: GPL-3.0-or-later
// Sony OS HDMI control experiment. Operates in the application's existing
// context only. No writes to the ICC diagnostic node, no register access.
#pragma once
#include "dv_sequence.hpp"
#include "dv_output.h"
#include <cerrno>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>
#if defined(EVO_TARGET_PS5) && __has_include(<sys/sysctl.h>)
#include <sys/types.h>
#include <sys/sysctl.h>
#endif

namespace plzdv {
struct SonyDevices {
    static constexpr uint32_t supported=0x14220000;
    static uint32_t version(){
#if defined(EVO_TARGET_PS5) && __has_include(<sys/sysctl.h>)
        uint32_t sdk=0;
        size_t size=sizeof(sdk);
        if(!sysctlbyname("kern.sdk_version",&sdk,&size,nullptr,0) && size==sizeof(sdk))return sdk;
#endif
        return 0;
    }
    static int device(const char *path,int flags){
        int fd=::open(path,flags|O_NONBLOCK|O_CLOEXEC);
        if(fd<0)return -errno;
        struct stat s{};
        int error=::fstat(fd,&s)<0?errno:S_ISCHR(s.st_mode)?0:ENODEV;
        if(error){::close(fd);return -error;}
        return fd;
    }
    static int hdmi(bool control){return device("/dev/hdmi",control?O_RDWR:O_RDONLY);}
    static void done(int fd){::close(fd);}
    static int inspectIcc(bool known,int& value){
        int fd=device("/dev/icc_hdmi",O_RDONLY);
        if(fd<0)return -fd;
        // Service 0x10, type 0x100. Meaning of the single byte is unknown.
        uint8_t byte=0;
        int rc=0;
        if(known){
            errno=0;
            int status=::ioctl(fd,0x4001c301UL,&byte);
            if(status)rc=status==-1 && errno?errno:status;
            else value=byte;
        }
        done(fd);
        return rc;
    }
    static int allm(int fd,bool on){
        // PS5 14.22: direction INOUT, exactly one unsigned 16-bit field.
        uint16_t arg=on?1:0;
        errno=0;
        int rc=::ioctl(fd,0xc0028d29UL,&arg);
        return rc==-1 && errno?errno:rc;
    }
    // Measured PS5 13.60/14.22 /dev/hdmi ioctl surface (type 0x8d, INOUT).
    // The kernel parses the argument records at the sizes below; see
    // vendor-path.md "Measured kernel HDMI interface".
    static constexpr uint32_t kAllmIoctl=0xc0028d29;
    static constexpr uint32_t kContentTypeIoctl=0xc0028d32;
    static constexpr uint32_t kHdmiDataIoctl=0xc0088d0b;
    static constexpr uint32_t kTimingIoctl=0xc01e8d02;
    static constexpr uint32_t kLinkConfigIoctl=0xc0108d2a;
    static constexpr size_t kHdmiDataBytes=0x3ac;
    static constexpr size_t kTimingBytes=30;
    static int ioctl(int fd,uint32_t request,const void *arg,size_t size){
        // The measured kernel dispatch copies the record by request size.
        // Pass the record straight through; size documents the record.
        (void)size;
        errno=0;
        int rc=::ioctl(fd,request,arg);
        return rc==-1 && errno?errno:rc;
    }
    // Live platform state for the display owner. Declared by the renderer's
    // videoout headers; guarded so host builds link without the PS5 module.
    static int readVideoOutEdid(uint8_t *reply){
#if defined(EVO_TARGET_PS5)
        return pleazyng_read_videoout_edid(reply);
#else
        (void)reply;
        return PLZ_EDID_UNAVAILABLE;
#endif
    }
    static int readOutputSample(plz_output_sample *out){
#if defined(EVO_TARGET_PS5)
        if(!out)return -EINVAL;
        *out=pleazyng_videoout_link().active;
        return 0;
#else
        (void)out;
        return -ENODEV;
#endif
    }
};

enum class ControlState { Unchecked, Inspected, Running, Complete, Cancelled, Changed, Refused, RestoreFailed };
struct SonyReport {
    ControlState state=ControlState::Unchecked;
    uint32_t firmware=0;
    int hdmiError=0,iccError=0,iccByte=-1,controlError=0,offError=0;
    unsigned vic=0,acknowledged=0;
    std::array<int64_t,3> atMs{};
    int64_t endedMs=0;
    bool known()const{return (firmware&0xffff0000u)==SonyDevices::supported;}
    const char *status()const{
        switch(state){
            case ControlState::Inspected:return hdmiError?"HDMI unavailable":known()?"Ready to check":"Access only";
            case ControlState::Running:return acknowledged==2?"ALLM on":"ALLM off";
            case ControlState::Complete:return "3 requests accepted";
            case ControlState::Cancelled:return "Cancelled";
            case ControlState::Changed:return "Display changed";
            case ControlState::Refused:return "Request refused";
            case ControlState::RestoreFailed:return "Check ALLM setting";
            default:return "Inspect";
        }
    }
};

template<class Io=SonyDevices> class SonyControl {
    int fd=-1;
    bool needsOff=false;
    plz_output_sample mode{};
    Sink sink;
    SonyReport result;
    int64_t next=0;
    void finish(ControlState state,int64_t now){
        if(needsOff && (result.offError=Io::allm(fd,false))!=0)state=ControlState::RestoreFailed;
        if(fd>=0)Io::done(fd);
        fd=-1;
        needsOff=false;
        result.endedMs=now;
        result.state=state;
        sink={};
    }
    void advance(int64_t now){
        unsigned i=result.acknowledged;
        if(i==3){finish(ControlState::Complete,now);return;}
        if(i==1)needsOff=true; // a failed command can be partially applied
        result.controlError=Io::allm(fd,i==1);
        if(result.controlError){finish(ControlState::Refused,now);return;}
        if(i==2)needsOff=false;
        result.atMs[i]=now;
        ++result.acknowledged;
        next=now+2000;
    }
public:
    SonyControl()=default;
    SonyControl(const SonyControl&)=delete;
    SonyControl& operator=(const SonyControl&)=delete;
    ~SonyControl(){cancel(0);}
    const SonyReport& report()const{return result;}
    bool running()const{return fd>=0;}
    void inspect(){
        if(running())return;
        result={};
        result.state=ControlState::Inspected;
        result.firmware=Io::version();
        int h=Io::hdmi(false);
        if(h<0)result.hdmiError=-h;
        else Io::done(h);
        result.iccError=Io::inspectIcc(result.known(),result.iccByte);
    }
    bool eligible(const Sink& tv,const plz_output_sample& active)const{
        return result.state==ControlState::Inspected && result.known() && !result.hdmiError &&
               tv.allm && wireEligible(tv,active) && plz_output_vic(&active)==97;
    }
    bool start(const Sink& tv,const plz_output_sample& active,int64_t now){
        if(!eligible(tv,active) || Io::version()!=result.firmware)return false;
        mode=active;sink=tv;
        result.vic=plz_output_vic(&active);
        fd=Io::hdmi(true);
        if(fd<0){
            result.controlError=-fd;
            finish(ControlState::Refused,now);
            return false;
        }
        result.state=ControlState::Running;
        advance(now);
        return running();
    }
    void cancel(int64_t now){if(running())finish(ControlState::Cancelled,now);}
    bool due(int64_t now)const{return running() && now>=next;}
    void tick(int64_t now,const Sink& live,const plz_output_sample& active){
        if(!due(now))return;
        if(now-next>1000 || live.edid!=sink.edid || !live.allm ||
           !plz_same_timing(&mode,&active) || !wireEligible(live,active))
            finish(ControlState::Changed,now);
        else advance(now);
    }
};
}
