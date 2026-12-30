// SPDX-License-Identifier: GPL-3.0-or-later
// Read-only qualification for Sony OS. VideoOut supplies the live sample
// and sink. Only a display owner can independently offer the same link.
// Opening the HDMI device or testing ALLM must never occupy that owner's slot.
#pragma once
#include "sony_hdmi.hpp"

namespace plzdv::sony {
// Sample only on the VideoOut thread. The mode can change while fetching
// the display blocks. Reject that sample even if both modes use the same VIC.
template<class Io=SonyDevices> inline Sink readDisplay(int& read){
    std::array<uint8_t,PLZ_VIDEOOUT_EDID_BYTES> reply{};
    read=Io::readVideoOutEdid(reply.data());
    if(read!=PLZ_EDID_READ)return {};
    return parseVideoOutEdid(reply.data(),reply.size());
}

struct Observation {
    int read=PLZ_EDID_UNAVAILABLE;
    Sink live;
    plz_link_report link{};
    bool stable=false;
};
template<class Io=SonyDevices> inline Observation observe(){
    Observation result;
    plz_output_sample before{};
    int rc=Io::readOutputSample(&before);
    result.live=readDisplay<Io>(result.read);
    result.link=pleazyng_videoout_link();
    result.stable=!rc && plz_same_timing(&before,&result.link.active);
    return result;
}

enum class State { NoTransport, Changed, NoEdid, Timing, Sink, Mode, NoOffer, Ready, Armed, Submitted };

struct Output {
    State state;
    unsigned vic;
    size_t edidBytes;
    bool bound;
    bool ready()const{return state==State::Ready;}
    const char *name()const{
        switch(state){
            case State::NoTransport:return "no-transport";
            case State::Changed:return "changed";
            case State::NoEdid:return "no-live-edid";
            case State::Timing:return "timing";
            case State::Sink:return "sink";
            case State::Mode:return "mode";
            case State::NoOffer:return "no-offer";
            case State::Ready:return "ready";
            case State::Armed:return "armed";
            case State::Submitted:return "submitted";
        }
        return "unknown";
    }
    const char *detail()const{
        switch(state){
            case State::NoTransport:return "No driver is available to send Dolby Vision packets. Normal playback and rehearsals are available.";
            case State::Changed:return "The output changed during the check. Refresh after the picture settles.";
            case State::NoEdid:return "VideoOut could not read a valid display identification block.";
            case State::Timing:return "Use fixed 4K output at 23.976, 24, 29.97, 50 or 59.94 Hz.";
            case State::Sink:return "This display does not advertise TV-led Dolby Vision at the current timing.";
            case State::Mode:return "Use fixed SDR output with variable refresh disabled.";
            case State::NoOffer:return "The driver has not offered exclusive control for this display and mode.";
            case State::Ready:return "A matching display is available. Playback must still acquire control.";
            case State::Armed:return "Waiting for a Dolby Vision frame and controller acknowledgement.";
            case State::Submitted:return "The controller accepted the Dolby packet. Verify reception on the display.";
        }
        return "Output unavailable";
    }
};

// Display eligibility can be tested even on a console without a display owner.
inline State displayState(const Sink& live,const plz_output_sample& mode,bool stable){
    const unsigned vic=plz_output_vic(&mode);
    if(live.edid.empty())return State::NoEdid;
    if(!videoOutUhd(vic))return State::Timing;
    if(!stable)return State::Changed;
    if(!live.allowsController(vic))return State::Sink;
    if(mode.dynamicRange!=1 || (mode.flags&1))return State::Mode;
    return State::Ready;
}
inline bool sameDisplay(const Observation& before,const Observation& after){
    return before.stable && after.stable && !before.live.edid.empty() &&
           before.live.edid==after.live.edid &&
           plz_same_timing(&before.link.active,&after.link.active);
}

// A readiness sample expires immediately. The player must reserve again at
// the first picture. An active lease deliberately has no spare offer.
inline Output inspect(const Sink& live,const plz_output_sample& mode,const BridgeReport& session,bool stable){
    auto *driver=icc::platform.load();
    const unsigned vic=plz_output_vic(&mode);
    auto result=[&](State state){return Output{state,vic,live.edid.size(),driver!=nullptr};};
    if(!driver)return result(State::NoTransport);
    const auto display=displayState(live,mode,stable);
    if(display!=State::Ready)return result(display);
    if(session.onboard && !session.rehearsal && session.active()){
        if(!driver->sessionMatches(session.generation,live,mode,session.signalAccepted))
            return result(State::Changed);
        return result(session.signalAccepted?State::Submitted:State::Armed);
    }
    return result(driver->available(live,mode)?State::Ready:State::NoOffer);
}
inline Output inspect(const Observation& sample,const BridgeReport& session){
    return inspect(sample.live,sample.link.active,session,sample.stable);
}
} // namespace plzdv::sony
