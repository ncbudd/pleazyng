// SPDX-License-Identifier: GPL-3.0-or-later
// Switch 2 (kaiHEN) hardware decode probe. On a console this opens the
// native viddec service for every measured codec at 4K30 and reports which
// decoders create; on a host build it prints the expected matrix from the
// shared model so CI checks the same decisions.
#include "switch2_probe.h"
#include <cstdio>

int main(){
    using namespace plz::console;
    auto r=plz::console::switch2probe::probeSwitch2(true);
    std::printf("platform=%d memory=%uMiB 4k30=%s 4k60=%s\n",
                static_cast<int>(r.platform),r.memoryMb,
                r.pixelRateFits4k30?"yes":"no",r.pixelRateFits4k60?"yes":"no");
    for(size_t i=0;i<static_cast<size_t>(Codec::Count);++i){
        Codec c=static_cast<Codec>(i);
        std::printf("  %-4s hw=%s hdr=%s\n",codecName(c),
                    r.hasHw(c)?"yes":"no",r.hasHdr(c)?"yes":"no");
    }
    std::printf("  %s\n",r.detail.empty()?"(host: expected matrix)":r.detail.c_str());
    return 0;
}
