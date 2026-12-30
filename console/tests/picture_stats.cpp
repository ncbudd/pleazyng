// SPDX-License-Identifier: GPL-3.0-or-later
#include "../xbox/PictureStats.h"
#include <cassert>
#include <thread>

int main() {
    PictureProgress progress;
    std::thread worker([&] {
        PictureStats frame{};
        frame.enhanced=frame.decodedOnDevice=frame.onGpu=1;
        for(unsigned i=0;i<43200;i++) {
            frame.generated=i!=0;
            frame.maximumUs=40000-i%10000;
            progress.publish(frame);
        }
    });
    for(;;) {
        auto sample=progress.snapshot();
        assert(sample.enhanced==sample.delivered && sample.decodedOnDevice==sample.delivered);
        assert(sample.onGpu==sample.delivered && !sample.missed && !sample.mapped);
        if(sample.delivered)assert(sample.generated+1==sample.delivered && sample.maximumUs==40000);
        if(sample.delivered==43200)break;
        std::this_thread::yield();
    }
    worker.join();
}
