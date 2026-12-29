// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "hdr10plus.h"
#include <atomic>
#include <condition_variable>
#include <mutex>
#include <thread>
#include <system_error>

namespace pleazyng::hdr {
// Single caller per decoder. The caller measures one band while its helpers
// measure the others. A frame (including a borrowed MediaCodec Image) is
// never released until every reader has returned, even on invalid samples.
class PictureAnalyzer {
    struct Band {
        Histogram histogram;
        bool ok=false;
    };
    std::array<Band,5> bands;
    std::array<std::thread,4> threads;
    std::mutex lock;
    std::condition_variable work, done;
    unsigned helpers=0, pending=0, participants=0;
    bool started=false, closing=false, packed=false, accepting=false;
    uint64_t serial=0;
    const uint8_t *const *planes=nullptr;
    const int *pitch=nullptr;
    int width=0, height=0;
    std::atomic<int> nextRow{0};

    void analyze(unsigned index) {
        auto &b=bands[index];
        b.histogram={};
        // Big and little cores finish unequal regions at different rates.
        // Claim short, chroma-aligned strips without sharing any histograms.
        // A late helper can receive no rows, including the merging caller.
        b.histogram.light.count=width*height/10000+1;
        b.ok=true;
        constexpr int rows=32;
        for (;;) {
            const int first=nextRow.fetch_add(rows,std::memory_order_relaxed);
            if (first>=height) break;
            const int end=std::min(first+rows,height);
            b.ok=packed ? measureRows<true>(planes,pitch,width,first,end,b.histogram,height)
                        : measureRows<false>(planes,pitch,width,first,end,b.histogram,height);
            if (!b.ok) break;
        }
    }
    void loop(unsigned index) {
        uint64_t seen=0;
        std::unique_lock<std::mutex> guard(lock);
        for (;;) {
            work.wait(guard,[&]{return closing || (accepting && seen!=serial);});
            if (closing) return;
            seen=serial;
            // A sleeping helper can miss a whole picture. Only readers
            // admitted under the lock may touch or delay release of its planes.
            if (nextRow.load(std::memory_order_relaxed)>=height) continue;
            participants|=1u<<index;
            ++pending;
            guard.unlock();
            analyze(index);
            guard.lock();
            if (!--pending) done.notify_one();
        }
    }

public:
    PictureAnalyzer()=default;
    PictureAnalyzer(const PictureAnalyzer&)=delete;
    ~PictureAnalyzer() {
        {
            std::lock_guard<std::mutex> guard(lock);
            closing=true;
        }
        work.notify_all();
        for (auto& t:threads) if (t.joinable()) t.join();
    }

    template<bool p010=false>
    bool process(const uint8_t *const data[], const int stride[], int w, int h, Statistics& out) {
        if (!validImage<p010>(data,stride,w,h)) return false;
        if (w*h<1920*1080) return measure<p010>(data,stride,w,h,out);
        if (!started) {
            started=true;
            const auto cores=std::thread::hardware_concurrency();
            // The hardware decoder does not consume the software HEVC pool.
            // Reserve at least three cores for presentation and other work.
            const unsigned count=p010 && cores>=8 ? 4 : cores>=6 ? 2 : cores>=4 ? 1 : 0;
            try {
                for (; helpers<count; ++helpers)
                    threads[helpers]=std::thread(&PictureAnalyzer::loop,this,helpers+1);
            } catch (const std::system_error&) {
                // Use just the workers that could be started.
            }
        }
        if (!helpers) return measure<p010>(data,stride,w,h,out);
        {
            std::lock_guard<std::mutex> guard(lock);
            planes=data; pitch=stride; width=w; height=h; packed=p010;
            nextRow.store(0,std::memory_order_relaxed);
            participants=0;
            accepting=true;
            ++serial;
        }
        work.notify_all();
        analyze(0);
        {
            std::unique_lock<std::mutex> guard(lock);
            // All valid rows have now been claimed. Wait for outstanding
            // readers, never for a worker that hasn't been scheduled yet.
            accepting=false;
            done.wait(guard,[&]{return !pending;});
            planes=nullptr;
            pitch=nullptr;
        }
        if (!bands[0].ok) return false;
        for (unsigned i=1;i<=helpers;++i) {
            if (!(participants&(1u<<i))) continue;
            if (!bands[i].ok) return false;
            bands[0].histogram.merge(bands[i].histogram);
        }
        return summarize(bands[0].histogram,w,h,out);
    }
};
}
