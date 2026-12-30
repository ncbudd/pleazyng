#include "routes.h"
#include <cassert>
using namespace pleazyng;
int main() {
    Capabilities c{true,true,true,true,true};
    Source s{3840,2160,7,6,true,true,true,true};
    assert(select(s,c)==Path::base);
    c.hdr=false;
    assert(select(s,c)==Path::convert);
    c.server=false;
    assert(select(s,c)==Path::unavailable);
    c.server=c.hdr=true;
    s.profile=5;
    assert(select(s,c)==Path::convert);
    s.profile=8; s.compatibility=1;
    assert(select(s,c)==Path::convert);
    s.el=false;
    assert(select(s,c)==Path::base);
    s.transfer=Transfer::sdr;
    assert(select(s,c)==Path::convert);
    s.compatibility=2;
    assert(select(s,c)==Path::base);
    c.automatic=false;
    assert(select(s,c)==Path::convert);
    s={1920,1080};
    assert(select(s,c)==Path::original);
    s.hevc=true; c.main10=false;
    assert(select(s,c)==Path::convert);
    s.audio=true;
    assert(select(s,c)==Path::original);
}
