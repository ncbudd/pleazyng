// SPDX-License-Identifier: GPL-3.0-or-later
// Build twice, each time with a different motion.hpp supplied by -include.
// Each version owns its decoder and frames. Both use the same GPU callback.
#include <assert.h>
#include "anvil_uhd.h"

const AVFrame *PLZ_PAIR_RUN(plz_compute *gpu,int index,int64_t *us){
    static plz_motion m;
    static AVFrame *source[2];
    if(index<0){
        plz_motion_reset(&m);
        av_frame_free(&source[0]);
        av_frame_free(&source[1]);
        return NULL;
    }
    if(!index){
        init_uhd_pair(source);
        m=(plz_motion){.enabled=1,.quality=gpu->quality,.compute=gpu};
    }
    int64_t start=av_gettime_relative();
    int ok=plz_interpolate(&m,source[index%2],(int64_t)index*1000000/24,0);
    *us=av_gettime_relative()-start;
    assert(index?(ok && m.anvil_used && m.anvil_gpu && m.anvil_factor==1 && !m.anvil_skipped):!ok);
    return m.middle;
}
