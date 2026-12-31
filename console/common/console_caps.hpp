// SPDX-License-Identifier: GPL-3.0-or-later
// Measured console media capabilities, from the pinned reverse-engineered
// reference sources (see docs/maintainers/console-ports.md). Pure logic:
// the host tests and both console probes share this model. Nothing here
// claims a shipping port or native Dolby Vision signaling.
#pragma once
#include <array>
#include <cstdint>
#include <string>

namespace plz::console {

enum class Platform { Unknown, Switch2, XboxSeries, None };
enum class Codec { H264, Hevc, Vp9, Av1, Vp8, Count };

inline const char* codecName(Codec c){
    switch(c){
        case Codec::H264:return "h264";
        case Codec::Hevc:return "hevc";
        case Codec::Vp9:return "vp9";
        case Codec::Av1:return "av1";
        case Codec::Vp8:return "vp8";
        default:return "?";
    }
}

struct Dimensions { uint32_t width=0, height=0, fps=0; };
inline uint64_t pixelsPerSecond(const Dimensions& d){
    return uint64_t(d.width)*uint64_t(d.height)*uint64_t(d.fps);
}

// Switch 2 hardware decoder (libounce viddec, measured).
// Codecs exposed: H264, VP9, AV1, VP8. GSV1/HW contains H.265, but GSV1
// rejects it through a codec bitmask before decode; the public viddec API
// therefore has no HEVC case.
// Service-wide pixel rate cap: 3840x2160@30 exactly.
// Per-decoder frame rate cap: 60.
// HDR (RGBA) output is VP9/AV1 only.
// Block-linear layout is required for AV1.
struct Switch2Viddec {
    static constexpr uint64_t kPixelRate=248832000ULL;
    static constexpr uint32_t kMaxFrameRate=60;
    static constexpr uint32_t kMaxImages=8;
    static constexpr uint32_t kDefaultImages=4;
    static constexpr bool hasHardware(Codec c){
        return c==Codec::H264 || c==Codec::Vp9 || c==Codec::Av1 || c==Codec::Vp8;
    }
    static constexpr bool hasHdrOutput(Codec c){
        return c==Codec::Vp9 || c==Codec::Av1;
    }
    static constexpr bool requiresBlockLinear(Codec c){return c==Codec::Av1;}
    // 4K work memory measured by the service documentation, MiB.
    static constexpr uint32_t kWorkMemory4kPitchLinear=272;
    static constexpr uint32_t kWorkMemory4kBlockLinear=308;
    static constexpr uint32_t kImageMemory4k=12;
    static uint32_t workMemoryMiB(bool blockLinear, const Dimensions& d){
        if(d.width<=1920 && d.height<=1080)return blockLinear?40:32;
        if(d.width<=3840 && d.height<=2160)return blockLinear?kWorkMemory4kBlockLinear:kWorkMemory4kPitchLinear;
        return blockLinear?kWorkMemory4kBlockLinear*2:kWorkMemory4kPitchLinear*2;
    }
    // Whether one decoder at these dimensions fits the service-wide cap.
    static bool fitsRate(const Dimensions& d){
        return d.fps<=kMaxFrameRate && pixelsPerSecond(d)<=kPixelRate;
    }
};

// Xbox Developer Mode media capability (measured).
// rescap:hevcPlayback grants 3.25 GB and enables 4K/HDR10. The documented
// codec table: H264 1080p60, HEVC 4K60 Main/Main10, VP9 4K60 Profile 2.
// 120 Hz modes are not supported for media playback.
struct XboxMedia {
    static constexpr uint32_t kMemoryWithHevcPlaybackMb=3250;
    static constexpr uint32_t kMemoryWithoutMb=1024;
    static constexpr uint32_t kMaxFps=60;
    static constexpr bool hwMaxFps(Codec c){
        return c==Codec::H264 || c==Codec::Hevc || c==Codec::Vp9;
    }
    // Documented table: H264 1920x1080@60, HEVC and VP9 3840x2160@60.
    // AV1 and VP8 have no documented hardware path.
    static constexpr bool hwMaxHeightOk(Codec c, uint32_t height){
        if(c==Codec::Hevc || c==Codec::Vp9)return height<=2160;
        if(c==Codec::H264)return height<=1080;
        return false;
    }
    static constexpr bool hwMaxWidthOk(Codec c, uint32_t width){
        if(c==Codec::Hevc || c==Codec::Vp9)return width<=3840;
        if(c==Codec::H264)return width<=1920;
        return false;
    }
    // Feature string for ProtectionCapabilities.IsTypeSupported.
    static std::string playreadyFeature(Codec c, const Dimensions& d, bool hdr,
                                        bool display, uint32_t displayBpc=8);
    static bool fits(Codec c, const Dimensions& d){
        return d.fps<=kMaxFps && hwMaxWidthOk(c,d.width) && hwMaxHeightOk(c,d.height);
    }
};

// One capability probe result.
struct ProbeResult {
    Platform platform=Platform::None;
    std::array<bool,static_cast<size_t>(Codec::Count)> hardware{};
    std::array<bool,static_cast<size_t>(Codec::Count)> hdrOutput{};
    bool pixelRateFits4k30=false, pixelRateFits4k60=false;
    uint32_t memoryMb=0;
    std::string detail;
    bool hasHw(Codec c)const{return hardware[static_cast<size_t>(c)];}
    bool hasHdr(Codec c)const{return hdrOutput[static_cast<size_t>(c)];}
};

// The expected probe outcome from the measured facts. The console probes
// compare their live result against this so a mismatch is a finding, not
// a silent assumption.
inline ProbeResult expectedSwitch2(){
    ProbeResult r;
    r.platform=Platform::Switch2;
    for(size_t i=0;i<static_cast<size_t>(Codec::Count);++i){
        auto c=static_cast<Codec>(i);
        r.hardware[i]=Switch2Viddec::hasHardware(c);
        r.hdrOutput[i]=Switch2Viddec::hasHdrOutput(c);
    }
    r.pixelRateFits4k30=Switch2Viddec::fitsRate({3840,2160,30});
    r.pixelRateFits4k60=Switch2Viddec::fitsRate({3840,2160,60});
    r.memoryMb=Switch2Viddec::workMemoryMiB(false,{3840,2160,30});
    return r;
}

inline ProbeResult expectedXbox(){
    ProbeResult r;
    r.platform=Platform::XboxSeries;
    for(size_t i=0;i<static_cast<size_t>(Codec::Count);++i){
        auto c=static_cast<Codec>(i);
        r.hardware[i]=XboxMedia::hwMaxFps(c);
        r.hdrOutput[i]=c==Codec::Hevc || c==Codec::Vp9;
    }
    r.pixelRateFits4k30=XboxMedia::fits(Codec::Hevc,{3840,2160,30});
    r.pixelRateFits4k60=XboxMedia::fits(Codec::Hevc,{3840,2160,60});
    r.memoryMb=XboxMedia::kMemoryWithHevcPlaybackMb;
    return r;
}

} // namespace plz::console
