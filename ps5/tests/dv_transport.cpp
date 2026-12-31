// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/dv_output.hpp"
#include "edid.hpp"
#include "SDL_ps5tilemap.inc"
extern "C" void test_arm(void){
    auto data=fixture::standard();
    pleazyng_dv_set_tilemap(PS5_tilemap);
    plzdv::requestProbe(plzdv::parseEdid(data.data(),data.size()));
}
#include <cassert>

static plz_dv_stream output;
static std::optional<plzdv::Scanout> inFlight;
extern "C" plz_dv_stream *test_channel(){return &output;}
extern "C" void test_acquire(int64_t pts){
    auto data=fixture::standard();
    auto sink=plzdv::parseEdid(data.data(),data.size());
    inFlight=output.acquire(output.epoch(),pts,sink,93);
    assert(inFlight && inFlight->pts==pts && inFlight->width==3840 && inFlight->height==2160);
}
extern "C" void test_luma(int x,int y,unsigned code){
    assert(inFlight && x>=0 && y>=0 && x<3840 && y<2160);
    uint32_t pixel=inFlight->raster.get()[3840*y+x];
    assert(((pixel>>4&0xff0)|(pixel&15))==code);
}
extern "C" void test_expected(int64_t pts,unsigned code){
    test_acquire(pts);
    test_luma(3839,2159,code);
}
extern "C" void test_present(int64_t pts){test_expected(pts,2049);}
extern "C" void test_complete(int valid){
    assert(inFlight && output.complete(inFlight->ticket,true)==bool(valid));
    inFlight.reset();
}
