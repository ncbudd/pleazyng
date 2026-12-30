// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <mutex>

// The UI can sample a decoder while it is blocked on IO or composing a
// picture. Publish all counters for that picture in one short transaction.
struct PictureStats {
    unsigned decodedOnDevice{},mapped{},onGpu{},delivered{},missed{},maximumUs{},enhanced{},generated{};
};

class PictureProgress {
    std::mutex guard;
    PictureStats totals;
public:
    void publish(const PictureStats &frame) {
        std::lock_guard lock(guard);
        ++totals.delivered;
        totals.decodedOnDevice+=frame.decodedOnDevice;
        totals.mapped+=frame.mapped;
        totals.onGpu+=frame.onGpu;
        totals.missed+=frame.missed;
        if(frame.maximumUs>totals.maximumUs)totals.maximumUs=frame.maximumUs;
        totals.enhanced+=frame.enhanced;
        totals.generated+=frame.generated;
    }
    PictureStats snapshot() {
        std::lock_guard lock(guard);
        return totals;
    }
};
