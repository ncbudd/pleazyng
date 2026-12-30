// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace pleazyng {
enum class Path { original, base, reshape, convert, unavailable };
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
        if (s.profile==5 && !s.el && !s.compatibility && c.hdr &&
            (s.transfer==Transfer::unknown||s.transfer==Transfer::pq)) return Path::reshape;
        Transfer base = Transfer::unknown;
        if (s.profile == 7 && s.el && s.compatibility == 6) base = Transfer::pq;
        if (s.profile == 8 && !s.el) {
            if (s.compatibility == 1) base = Transfer::pq;
            if (s.compatibility == 2) base = Transfer::sdr;
            if (s.compatibility == 4) base = Transfer::hlg;
        }
        if (base == Transfer::unknown || (s.transfer != Transfer::unknown && s.transfer != base))
            return recover;
        if (base == Transfer::hlg || (base == Transfer::pq && !c.hdr)) return recover;
        return Path::base;
    }
    if (s.transfer == Transfer::hlg || (s.transfer == Transfer::pq && !c.hdr)) return recover;
    return Path::original;
}
}
