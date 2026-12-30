// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <string_view>

namespace pleazyng {
// Lowercase subtype of the selected, fully supported compressed video
// track. HEVC and P010 alone must never select a Dolby Vision HDMI mode.
constexpr bool nativeTrack(unsigned profile,std::wstring_view subtype,bool complete) {
    if(!complete || (profile!=5 && profile!=8))return false;
    return subtype==L"dvhe"||subtype==L"dvh1"||subtype==L"dolbyvision"||
           subtype==L"65687664-0000-0010-8000-00aa00389b71"||
           subtype==L"31687664-0000-0010-8000-00aa00389b71";
}
enum class Path { original, base, reshape, toneMap, convert, unavailable };
enum class PanePath { embedded, original, convert, unavailable };
// A failed P5 reshape can never fall through to the original IPT signal.
constexpr PanePath paneRecovery(PanePath attempted, bool needsReshape, bool server) {
    if(attempted==PanePath::embedded && !needsReshape)return PanePath::original;
    if(server&&(attempted==PanePath::embedded||attempted==PanePath::original))return PanePath::convert;
    return PanePath::unavailable;
}
enum class Transfer { unknown, sdr, pq, hlg };
struct Source {
    unsigned width{}, height{}, profile{}, compatibility{};
    bool hevc{}, dolby{}, el{}, rpu{}, audio{};
    Transfer transfer{};
};
struct Capabilities {
    bool main10{}, uhd{}, hdr{}, automatic{true}, server{};
};

constexpr Path select(Source s, Capabilities c) {
    if (s.audio) return Path::original;
    const Path recover = c.server ? Path::convert : Path::unavailable;
    if (s.width > 3840 || s.height > 2160 ||
        ((s.width > 1920 || s.height > 1080) && !c.uhd) ||
        (s.hevc && !c.main10)) return recover;
    if (s.profile || s.dolby) {
        // The OS player never exposes a decoded enhancement plane. Only
        // negotiate bases identified by the container or server metadata.
        if (!c.automatic || !s.hevc || !s.rpu) return recover;
        if (s.profile==5 && !s.el && !s.compatibility &&
            (s.transfer==Transfer::unknown||s.transfer==Transfer::pq)) return c.hdr ? Path::reshape : Path::toneMap;
        Transfer base = Transfer::unknown;
        if (s.profile == 7 && s.el && s.compatibility == 6) base = Transfer::pq;
        if (s.profile == 8 && !s.el) {
            if (s.compatibility == 1) base = Transfer::pq;
            if (s.compatibility == 2) base = Transfer::sdr;
            if (s.compatibility == 4) base = Transfer::hlg;
        }
        if (base == Transfer::unknown || (s.transfer != Transfer::unknown && s.transfer != base))
            return recover;
        if (base == Transfer::hlg) return recover;
        if (base == Transfer::pq && !c.hdr) return Path::toneMap;
        return Path::base;
    }
    if (s.transfer == Transfer::hlg) return recover;
    if (s.transfer == Transfer::pq && !c.hdr)
        return s.hevc && c.automatic ? Path::toneMap : recover;
    return Path::original;
}
}
