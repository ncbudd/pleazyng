// SPDX-License-Identifier: GPL-3.0-or-later
// Host CPU comparison only. Read an unpaced stream of tightly packed UHD24 NV12.
#include "motion_pool.h"
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <vector>

using Clock = std::chrono::steady_clock;
using Micros = std::chrono::microseconds;
static int64_t elapsed(Clock::time_point start) {
    return std::chrono::duration_cast<Micros>(Clock::now() - start).count();
}

int main() {
    constexpr int w = 3840, h = 2160, uv = w*h, bytes = uv*3/2;
    std::vector<uint8_t> a(bytes), b(bytes), mid(bytes);
    PlzMotionPool pool;
    if (std::fread(a.data(), 1, bytes, stdin) != bytes) return 1;
    std::vector<int64_t> samples;
    int applied = 0, late = 0, pipeMisses = 0;
    const auto start = Clock::now();
    for (;;) {
        const auto begin = Clock::now();
        size_t got = std::fread(b.data(), 1, bytes, stdin);
        if (!got && std::feof(stdin)) break;
        if (got != bytes || samples.size() >= 24*1860-1) return 2;
        const auto compose = Clock::now();
        applied += pool.compose(a.data(), a.data()+uv, b.data(), b.data()+uv, mid.data(), w, h);
        const auto cost = elapsed(compose);
        late += cost*24 > 1000000;
        pipeMisses += elapsed(begin)*24 > 1000000;
        samples.push_back(cost);
        a.swap(b);
    }
    auto total = elapsed(start);
    if (std::ferror(stdin) || samples.empty()) return 3;
    std::sort(samples.begin(), samples.end());
    const size_t n = samples.size();
    std::printf("{\"pairs\":%zu,\"applied\":%d,\"p50Ms\":%.3f,\"p95Ms\":%.3f,\"peakMs\":%.3f,"
                "\"interpolationMisses\":%d,\"readAndInterpolationMisses\":%d,\"elapsedSeconds\":%.3f}\n",
                n, applied, samples[n/2]*.001, samples[n*95/100]*.001, samples.back()*.001,
                late, pipeMisses, total*.000001);
}
