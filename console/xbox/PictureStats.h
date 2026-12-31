// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <mutex>
#include <chrono>
#include "../common/picture_timing.h"

// The UI can sample a decoder while it is blocked on IO or composing a
// picture. Publish all counters for that picture in one short transaction.
struct PictureStats {
    PlzPictureTiming timing{};
    unsigned decodedOnDevice{},mapped{},onGpu{},delivered{},missed{},maximumUs{},enhanced{},generated{};
};

class PictureProgress {
    std::mutex guard;
    PictureStats totals;
public:
    void publish(const PictureStats &frame) {
        publishAt(frame, std::chrono::duration_cast<std::chrono::microseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count());
    }
    void publishAt(const PictureStats &frame, uint64_t nowUs) {
        std::lock_guard lock(guard);
        plz_picture_at(&totals.timing,nowUs);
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
