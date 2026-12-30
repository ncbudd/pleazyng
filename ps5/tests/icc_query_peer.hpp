// SPDX-License-Identifier: GPL-3.0-or-later
// Host tests only. Use the same model with the staged decoder headers
// and the standalone reference query harness.
#pragma once
#if __has_include("pleazyng/dv_rehearsal.hpp")
#include "pleazyng/dv_rehearsal.hpp"
#else
#include "../native/dv_rehearsal.hpp"
#endif
#include <cassert>

extern "C" void test_query_reset(void*,int (*)(void*,const uint8_t*,unsigned));
extern "C" int test_query(uint8_t*,uint8_t*,unsigned);

namespace fixture {
inline void connectQuery(plzdv::FlavaRehearsal& device,const plzdv::Sink& tv,unsigned vic){
    auto lease=device.reserve(tv,vic);
    assert(lease.generation==1);
    test_query_reset(&device,[](void *context,const uint8_t *bytes,unsigned count)->int{
        return static_cast<plzdv::FlavaRehearsal*>(context)->decodeFrame(bytes,count);
    });
}
}
