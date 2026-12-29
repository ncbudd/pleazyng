// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../ps5/native/dv_output.hpp"
#include <cstdio>

extern "C" int begin_test(unsigned) {
    plzdv::startSequence({}, 24, 0);
    return 0;
}

extern "C" int retire_profile(uint64_t token, int64_t pts, int index, unsigned profile) {
    using namespace plzdv;
    if (token) pleazyng_dv_sequence_flip(token, pts, index + 1, nullptr, nullptr, nullptr);
    const auto report = sequenceReport();
    if (!token || !report.virtualSink || report.count != unsigned(index + 1) || report.count > report.samples.size()) {
        std::fprintf(stderr, "simulation state %s, %u accepted\n", sequenceName(report.state), report.count);
        return 0;
    }
    const auto& result = report.samples[index];
    const unsigned previous = index ? report.samples[index - 1].metadataId : 0;
    if (result.metadataId != previous && (!index || result.metadataId != (previous + 1) % 16)) return 0;
    const bool last = report.count == report.samples.size();
    return report.state == (last ? SequenceState::Complete : SequenceState::Sampling) &&
           !report.stableTiming && report.vic == 93 && result.pts == pts && result.marker == unsigned(index + 1) &&
           result.packets && result.profile == profile;
}

extern "C" int retire_picture(uint64_t token, int64_t pts, int index) {
    return retire_profile(token, pts, index, 7);
}
