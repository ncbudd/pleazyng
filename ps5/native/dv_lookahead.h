// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "pp_frame.h"
#include "dv_output.h"
#include "evo_dovi.h"

// Only the foreground decoder owns this FIFO. A frame can enter it only
// after reconstruction and carrier packing. The clock, seek and drop
// decisions still run on the original playback thread, in PTS order.
enum { PLZ_DV_PLANES=PLZ_DV_READY+2, PLZ_DV_FILL=3, PLZ_DV_BORROWED=3 };
typedef struct {
    pp_frame picture;
    evo_dovi_params metadata;
    int result;
} plz_decoded;
typedef struct {
    plz_decoded frames[PLZ_DV_READY];
    unsigned head,count;
    int draining;
} plz_lookahead;

static inline int plz_pop_picture(plz_lookahead *q,pp_frame *out){
    const plz_decoded *slot=&q->frames[q->head];
    if(slot->result>0)*out=slot->picture;
    q->head=(q->head+1)%PLZ_DV_READY;
    if(!--q->count)q->draining=0;
    return slot->result;
}

// The eight hardware output slots are independent of AU input slots.
// Skip every outstanding reorder target and the last three Main10
// deliveries (one ahead, the published picture and its predecessor).
static inline unsigned plz_pick_target(const uint8_t *base,size_t bytes,unsigned count,unsigned next,
                                        const uint8_t *const *busy,unsigned n){
    for(unsigned i=0;i<count;i++){
        unsigned slot=(next+i)%count;
        const uint8_t *addr=base+slot*bytes;
        unsigned j=0;
        while(j<n && busy[j]!=addr)++j;
        if(j==n)return slot;
    }
    return count;
}

static inline int plz_picture_due(const plz_lookahead *q,int64_t now,int64_t margin){
    if(!q->count || now==INT64_MIN)return 0;
    const int64_t pts=q->frames[q->head].picture.pts_us;
    return pts<=now || (margin>0 && (uint64_t)pts-(uint64_t)now<=(uint64_t)margin);
}

// Never receive again behind an unprotected hardware surface, an exotic
// format awaiting conversion, a discontinuity or a decoder error. Drain
// those in order. An empty receive while packets remain asks for input.
static inline int plz_stage_picture(plz_lookahead *q,pp_frame *out,int result,int more){
    if(!result)return q->count && !more?plz_pop_picture(q,out):0;
    const evo_dovi_params *m=result==1 && out->dovi && out->dovi_size==sizeof(*m)?out->dovi:NULL;
    const int native=result==1 && out->format==PP_FRAME_NV12_10;
    const int retain=more && m && m->plz_probe_token && out->pts_us!=INT64_MIN &&
                     (native || out->format==PP_FRAME_YUV420P10);
    if(!retain && !q->count)return result;
    plz_decoded *slot=&q->frames[(q->head+q->count)%PLZ_DV_READY];
    slot->result=result;
    // Result 2 borrows FFmpeg's current AVFrame for swscale. The
    // playback clock still reads the frame header before that conversion.
    // Draining prevents another receive from invalidating the AVFrame.
    if(result>0){
        slot->picture=*out;
        if(m){
            slot->metadata=*m;
            slot->picture.dovi=&slot->metadata;
        }
    }
    ++q->count;
    q->draining=!retain;
    // A change from planar FEL to borrowed MEL can temporarily exceed
    // the native depth. Drain before requesting another hardware picture.
    if(native && q->count>2)q->draining=1;
    return retain && q->count<(native?2:PLZ_DV_READY)?PLZ_DV_FILL:plz_pop_picture(q,out);
}
