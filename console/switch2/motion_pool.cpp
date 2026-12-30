// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef PLZ_POSIX_MOTION
#define PLZ_POSIX_MOTION
#endif
#include "motion_pool.h"
#include <new>

PlzMotionPool *plzMotionCreate() {return new(std::nothrow) PlzMotionPool(3);}
PlzMotionPool *plzMotionCreateWith(unsigned helpers) {return new(std::nothrow) PlzMotionPool(helpers);}
void plzMotionFree(PlzMotionPool *pool) {delete pool;}
int plzMotionFrame(PlzMotionPool *pool,const uint8_t *a,const uint8_t *au,
                   const uint8_t *b,const uint8_t *bu,uint8_t *out,int w,int h) {
    return pool?pool->compose(a,au,b,bu,out,w,h):plz_midpoint_planes(a,au,b,bu,out,w,h,0);
}
