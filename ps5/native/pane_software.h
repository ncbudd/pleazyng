// SPDX-License-Identifier: GPL-3.0-or-later
// One per software pane. The demux packet and the decoded frame use
// stream timestamps here, including after a native decoder rollback.
#pragma once
#include "evo_dovi.h"
#include "fel.hpp"
typedef struct {
    plz_fel layer;
    evo_dovi_params colour;
    int profile;
} plz_pane_sw;

void *pleazyng_pane_sw_open(const AVCodecParameters *par){
    if(!par || par->codec_id!=AV_CODEC_ID_HEVC || !evo_dovi_stream_has_rpu(par))return NULL;
    int profile=evo_dovi_stream_profile(par);
    if(!plz_base_transfer(par) && !plz_p7_layers(par) && !evo_dovi_stream_needs_reshape(par))return NULL;
    plz_pane_sw *p=av_mallocz(sizeof(*p));
    if(!p)return NULL;
    p->profile=profile;
    p->layer.enabled=pleazyng_fel_enabled() && plz_p7_layers(par);
    if(par->extradata && par->extradata_size>=23 && par->extradata[0]==1)
        p->layer.length_bytes=(par->extradata[21]&3)+1;
    return p;
}
void pleazyng_pane_sw_close(void *handle){
    plz_pane_sw *p=handle;
    if(!p)return;
    while(p->layer.count)av_frame_free(&p->layer.queue[--p->layer.count]);
    avcodec_free_context(&p->layer.ctx);
    if(p->layer.workers)avpriv_slicethread_free(&p->layer.workers);
    av_free(p);
}
void pleazyng_pane_sw_packet(void *handle,const AVPacket *pkt){
    plz_pane_sw *p=handle;
    if(p)plz_fel_feed(&p->layer,pkt);
}
const evo_dovi_params *pleazyng_pane_sw_frame(void *handle,AVFrame *b){
    plz_pane_sw *p=handle;
    if(!p || !plz_fel_pair_valid(b,b))return NULL;
    const int64_t pts=b->best_effort_timestamp!=AV_NOPTS_VALUE?b->best_effort_timestamp:b->pts;
    AVFrame *el=plz_fel_take(&p->layer,pts);
    const AVFrameSideData *sd=av_frame_get_side_data(b,AV_FRAME_DATA_DOVI_METADATA);
    // av_frame_make_writable can replace the side data while the slice
    // workers still need the original mapping curves.
    AVBufferRef *hold=sd && sd->buf && sd->size>=sizeof(AVDOVIMetadata)?av_buffer_ref(sd->buf):NULL;
    int mapped=0;
    if(hold){
        const AVDOVIMetadata *md=(const AVDOVIMetadata*)sd->data;
        if(plz_single_layer(md,p->profile,&p->colour)){
            plz_curve *t=av_malloc(3*sizeof(*t));
            if(t && plz_mapping_tables(md,t,p->profile) && av_frame_make_writable(b)>=0){
                plz_map_rows(&p->layer,b,NULL,t,NULL,NULL);
                mapped=1;
            }
            av_free(t);
        }else if(el && p->profile==7 && el->pts==pts && evo_dovi_params_from_av(md,&p->colour)==0){
            mapped=plz_compose(&p->layer,b,el,md);
        }
        av_buffer_unref(&hold);
    }
    av_frame_free(&el);
    if(!mapped){
        if(p->profile!=5)return NULL;
        evo_dovi_params_default(&p->colour);
    }
    b->color_trc=AVCOL_TRC_SMPTE2084;
    return &p->colour;
}
