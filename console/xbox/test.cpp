#include "routes.h"
#include <cassert>
using namespace pleazyng;
constexpr bool routes_work() {
    Capabilities c{true,true,true,true,true};
    Source s{3840,2160,7,6,true,true,true,true};
    if (!(select(s,c)==Path::base)) return false;
    c.hdr=false;
    if (!(select(s,c)==Path::convert)) return false;
    c.server=false;
    if (!(select(s,c)==Path::unavailable)) return false;
    c.server=c.hdr=true;
    s.profile=5;
    if (!(select(s,c)==Path::convert)) return false;
    s.el=false;s.compatibility=0;
    if(select(s,c)!=Path::reshape)return false;
    c.hdr=false;
    if(select(s,c)!=Path::convert)return false;
    c.hdr=true;s.el=true;
    s.profile=8; s.compatibility=1;
    if (!(select(s,c)==Path::convert)) return false;
    s.el=false;
    if (!(select(s,c)==Path::base)) return false;
    s.transfer=Transfer::sdr;
    if (!(select(s,c)==Path::convert)) return false;
    s.compatibility=2;
    if (!(select(s,c)==Path::base)) return false;
    c.automatic=false;
    if (!(select(s,c)==Path::convert)) return false;
    s={1920,1080};
    if (!(select(s,c)==Path::original)) return false;
    s.hevc=true; c.main10=false;
    if (!(select(s,c)==Path::convert)) return false;
    s.audio=true;
    if (!(select(s,c)==Path::original)) return false;
    return true;
}
static_assert(routes_work());
static_assert(paneRecovery(PanePath::embedded,false,true)==PanePath::original);
static_assert(paneRecovery(PanePath::embedded,true,true)==PanePath::convert);
static_assert(paneRecovery(PanePath::embedded,true,false)==PanePath::unavailable);
static_assert(paneRecovery(PanePath::original,false,true)==PanePath::convert);
static_assert(paneRecovery(PanePath::convert,false,true)==PanePath::unavailable);
static_assert(nativeTrack(5,L"dvhe",true)&&nativeTrack(8,L"dvh1",true));
static_assert(!nativeTrack(5,L"hevc",true)&&!nativeTrack(8,L"p010",true));
static_assert(!nativeTrack(7,L"dvhe",true)&&!nativeTrack(5,L"dvhe",false));
