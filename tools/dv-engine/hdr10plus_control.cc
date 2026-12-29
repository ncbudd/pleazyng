// SPDX-License-Identifier: GPL-3.0-or-later
// Test fixture helper. Input is the portable generator's final UHD Main 10
// limited BT.2020 PQ base in planar little-endian presentation order.
#include "../../native/video/hdr10plus_parallel.h"
#include <cstdio>

extern "C" int render_sdr(const uint8_t *const [], const int [], int, int, uint8_t *);

int main(int argc, char **argv) {
    if (argc!=2) return 2;
    FILE *metadata=std::fopen(argv[1],"wbx");
    if (!metadata) return 1;
    using namespace pleazyng::hdr;
    constexpr int w=3840, h=2160, pixels=w*h;
    std::vector<uint16_t> image(pixels*3/2);
    const auto *y=reinterpret_cast<const uint8_t*>(image.data());
    const uint8_t *planes[]={y, y+pixels*2, y+pixels*5/2};
    const int strides[]={w*2, w, w};
    PictureAnalyzer analyzer;
    std::vector<uint8_t> rgb(pixels*4);
    for (;;) {
        const auto n=std::fread(image.data(),1,image.size()*2,stdin);
        if (!n && std::feof(stdin) && !std::ferror(stdin)) break;
        Statistics stats;
        if (n!=image.size()*2 || !analyzer.process(planes,strides,w,h,stats)) return 1;
        const auto sei=prefixSei(stats);
        if (sei.empty() || sei.size()>255 || std::fputc(int(sei.size()),metadata)==EOF ||
            std::fwrite(sei.data(),1,sei.size(),metadata)!=sei.size()) return 1;
        if (!render_sdr(planes,strides,w,h,rgb.data()) ||
            std::fwrite(rgb.data(),1,rgb.size(),stdout)!=rgb.size()) return 1;
    }
    return std::fclose(metadata)!=0 || std::fflush(stdout)!=0;
}
