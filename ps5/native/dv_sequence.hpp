// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "dv_display_port.hpp"
#include "videoout_mode.h"

namespace plzdv {
// These are packet images, never addresses or a device command buffer.
// FLAVA3 uses a complete HDMI InfoFrame. VERDE's candidate slot omits
// HB0. The DP experiment replaces the header and checksum with an SDP.
using Sdp=std::array<uint8_t,36>;
struct VendorImages {
    std::array<uint8_t,31> flava3{};
    std::array<uint8_t,30> verde{};
    Sdp gsp3{},gsp6{};

    template<size_t N> static Sdp pack(const std::array<uint8_t,N>& wire){
        static_assert(N==31 || N==17);
        Sdp bytes{0,wire[0],0x1d,0x4c,wire[1],wire[2]};
        std::copy(wire.begin()+4,wire.end(),bytes.begin()+6);
        return bytes;
    }
    template<size_t N> static bool matches(const Sdp& bytes,const std::array<uint8_t,N>& wire){
        if(bytes[0] || bytes[2]!=0x1d || bytes[3]!=0x4c || bytes[5]!=N-4 ||
           std::any_of(bytes.begin()+N+2,bytes.end(),[](uint8_t b){return b!=0;}))return false;
        std::array<uint8_t,N> unpacked{bytes[1],bytes[4],bytes[5]};
        std::copy_n(bytes.begin()+6,N-4,unpacked.begin()+4);
        unpacked[3]=checksum(unpacked.data(),N);
        return unpacked==wire;
    }
    explicit VendorImages(const HdmiFrames& frames):flava3(frames.vendor),
            gsp3(pack(frames.vendor)),gsp6(pack(frames.avi)){
        std::copy_n(frames.vendor.begin()+1,verde.size(),verde.begin());
    }
    bool valid(unsigned vic)const{
        if(!nominalHz(vic))return false;
        HdmiFrames expected{uint8_t(vic)};
        return expected.intact() && flava3==expected.vendor &&
            std::equal(verde.begin(),verde.end(),expected.vendor.begin()+1) &&
            matches(gsp3,expected.vendor) && matches(gsp6,expected.avi);
    }
};

enum class SequenceState { Idle, Sampling, Complete, Cancelled, Expired, Discontinuity, DisplayChanged,
                           MissedFlip, Unsupported, NoMemory };
inline const char *sequenceName(SequenceState state){
    switch(state){
        case SequenceState::Sampling:return "Sampling";
        case SequenceState::Complete:return "Complete";
        case SequenceState::Cancelled:return "Stopped";
        case SequenceState::Expired:return "Expired";
        case SequenceState::Discontinuity:return "Playback changed";
        case SequenceState::DisplayChanged:return "Display changed";
        case SequenceState::MissedFlip:return "Frame missed";
        case SequenceState::Unsupported:return "No matching carrier";
        case SequenceState::NoMemory:return "Out of memory";
        default:return "Start";
    }
}
struct SequenceSample {
    int64_t pts=0;
    uint64_t marker=0;
    uint32_t prefixCrc=0;
    unsigned packets=0,metadataId=0,profile=0;
    uint32_t rasterCrc=0;
};
struct SequenceReport {
    SequenceState state=SequenceState::Idle;
    bool virtualSink=false;
    bool analyzer=false;
    unsigned vic=0,count=0,stableTiming=0;
    std::array<SequenceSample,24> samples{};
    bool active()const{return state==SequenceState::Sampling;}
};
SequenceReport sequenceReport();
void startSequence(const Sink& connected,unsigned hz,unsigned activeVic);
bool armAnalyzerSequence(const Sink& connected,const plz_output_sample& mode);
void stopSequence();

// Deliberately separate from the normal probe and simulation. This is a
// single test picture for an external HDMI analyzer, never a playback mode.
enum class WireState { Idle, Armed, Ready, Submitted, Retired, Cancelled, Expired, Refused, Changed };
struct WireReport {
    WireState state=WireState::Idle;
    uint64_t token=0,marker=0;
    bool waiting()const{return state==WireState::Armed || state==WireState::Ready;}
};
inline const char *wireName(WireState s){
    switch(s){
        case WireState::Armed:return "Waiting for picture";
        case WireState::Ready:return "Waiting for flip";
        case WireState::Submitted:return "Awaiting retirement";
        case WireState::Retired:return "Frame retired";
        case WireState::Cancelled:return "Cancelled";
        case WireState::Expired:return "Expired";
        case WireState::Refused:return "No test frame sent";
        case WireState::Changed:return "Link changed";
        default:return "Review";
    }
}
inline bool wireEligible(const Sink& sink,const plz_output_sample& s){
    return !sink.edid.empty() && sink.allows(plz_output_vic(&s)) && s.dynamicRange==1 && !(s.flags&1);
}
inline bool bridgeEligible(const Sink& sink,const plz_output_sample& mode,bool controller){
    if(!sink.legacy())return wireEligible(sink,mode);
    return controller && sink.allowsController(plz_output_vic(&mode)) &&
           mode.dynamicRange==1 && !(mode.flags&1);
}
enum class BridgeState { Idle, Armed, Playing, Stopped, Expired, Changed, Missed, Unsupported, NoMemory, SignalFailed, Recovery, Complete };
struct BridgeReport {
    uint64_t generation=0;
    BridgeState state=BridgeState::Idle;
    unsigned surfaces=0;
    unsigned vic=0,profile=0,queued=0,shown=0,held=0,skipped=0,metadataChanges=0;
    uint32_t metadataCrc=0;
    unsigned felShown=0;
    uint64_t marker=0;
    int64_t pts=INT64_MIN;
    icc::Report controller{};
    // History survives handback but does not imply current readiness.
    unsigned offerEdidBytes=0,firstReplies=0;
    uint64_t firstAcceptedMarker=0;
    unsigned dmVersion=0;
    bool onboard=false,signalAccepted=false,rehearsal=false,automatic=false,legacy=false;
    bool modelEnabled=false,modelRevealed=false,modelRestored=false;
    uint64_t spanUs=0,sourceUs=0,longestGapUs=0;
    unsigned overBudget=0,directFrames=0,missedNextPts=0;
    uint64_t maxLateUs=0,maxEarlyUs=0,minIntervalUs=0,maxIntervalUs=0;
    // Inputs are relative to the first unique retired picture. Keep one
    // origin so the timer never discards a backlog or accumulates rounding.
    void recordTime(uint64_t elapsed,uint64_t source){
        const auto gap=elapsed-spanUs;
        const auto interval=source-sourceUs;
        if(gap>interval)++overBudget;
        longestGapUs=std::max(longestGapUs,gap);
        minIntervalUs=minIntervalUs?std::min(minIntervalUs,interval):interval;
        maxIntervalUs=std::max(maxIntervalUs,interval);
        // Only now is the previous picture's actual deadline known for VFR.
        if(spanUs>source)++missedNextPts;
        if(elapsed>source)maxLateUs=std::max(maxLateUs,elapsed-source);
        else maxEarlyUs=std::max(maxEarlyUs,source-elapsed);
        spanUs=elapsed;
        sourceUs=source;
    }
    bool directRequested=false,directOffered=false;
    int directRc=0;
    bool active()const{return state==BridgeState::Armed || state==BridgeState::Playing;}
};
inline const char *bridgeName(BridgeState s){
    switch(s){
        case BridgeState::Complete:return "Complete";
        case BridgeState::SignalFailed:return "HDMI signal declined";
        case BridgeState::Recovery:return "HDMI reset required";
        case BridgeState::Armed:return "Waiting for video";
        case BridgeState::Playing:return "Sending packed RGB";
        case BridgeState::Stopped:return "Stopped";
        case BridgeState::Expired:return "Expired";
        case BridgeState::Changed:return "Output changed";
        case BridgeState::Missed:return "Frame lost";
        case BridgeState::Unsupported:return "Unsupported video";
        case BridgeState::NoMemory:return "Out of memory";
        default:return "Off";
    }
}
BridgeReport bridgeReport();
bool armBridge(const Sink&,const plz_output_sample&);
// The HDMI owner outlives the session and serializes its own commands.
bool armOnboard(const Sink&,const plz_output_sample&,DisplayOwner&);
bool armTransmitter(const Sink&,const plz_output_sample&);
bool armDirect(const Sink&,const plz_output_sample&);
bool armRehearsal(const Sink&,const plz_output_sample&,bool direct=false);
void stopBridge();
enum class BarState { Idle, Running, Ended, Interrupted, Cancelled, Refused, Recovery };
enum class BarRoute { External, Rehearsal, Onboard };
struct BarReport {
    BarState state=BarState::Idle;
    unsigned vic=0,retired=0;
    uint32_t crc[2]={};
    BarRoute route=BarRoute::External;
    bool revealed=false,restored=false,legacy=false;
    icc::Report controller{};
};
inline const char *barName(BarState state){
    switch(state){
        case BarState::Refused:return "Controller refused";
        case BarState::Recovery:return "Display recovery needed";
        case BarState::Running:return "Running";
        case BarState::Ended:return "Timer ended";
        case BarState::Interrupted:return "Interrupted";
        case BarState::Cancelled:return "Cancelled";
        default:return "Review";
    }
}
bool startBars(const Sink&,const plz_output_sample&,BarRoute route=BarRoute::External);
void cancelBars();
BarReport barReport();
bool armWire(const Sink&,const plz_output_sample&);
void cancelWire();
WireReport wireReport();
}
