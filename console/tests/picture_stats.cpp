// SPDX-License-Identifier: GPL-3.0-or-later
#include "../xbox/PictureStats.h"
#include <cassert>
#include <thread>
#include <initializer_list>

int main() {
    PictureProgress timed;
    PictureStats input{};
    for(auto t:{0,250000,500001,500000})timed.publishAt(input,t);
    auto timing=timed.snapshot().timing;
    assert(timing.pictures==4 && timing.stalls==2 && timing.lastUs==500000);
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
        assert(sample.timing.pictures==sample.delivered);
        assert(sample.enhanced==sample.delivered && sample.decodedOnDevice==sample.delivered);
        assert(sample.onGpu==sample.delivered && !sample.missed && !sample.mapped);
        if(sample.delivered)assert(sample.generated+1==sample.delivered && sample.maximumUs==40000);
        if(sample.delivered==43200)break;
        std::this_thread::yield();
    }
    worker.join();
}
