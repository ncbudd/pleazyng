// SPDX-License-Identifier: GPL-3.0-or-later
// Link against the integrated engine's evo_dovi.c and matching FFmpeg.
#include "evo_dovi.h"
#include <assert.h>
#include <libavcodec/avcodec.h>
#include <libavutil/dovi_meta.h>
#include <libavutil/mem.h>
#include <stdio.h>
int main(void){
    AVDOVIDecoderConfigurationRecord cfg={.dv_profile=8,.rpu_present_flag=1,.bl_present_flag=1};
    AVPacketSideData side={.data=(uint8_t*)&cfg,.size=sizeof cfg,.type=AV_PKT_DATA_DOVI_CONF};
    AVCodecParameters par={.coded_side_data=&side,.nb_coded_side_data=1};
    assert(!plz_base_transfer(&par));
    cfg.dv_bl_signal_compatibility_id=4;assert(plz_base_transfer(&par)==AVCOL_TRC_ARIB_STD_B67);
    cfg.dv_bl_signal_compatibility_id=2;assert(plz_base_transfer(&par)==AVCOL_TRC_BT709);
    cfg.dv_bl_signal_compatibility_id=1;assert(plz_base_transfer(&par)==AVCOL_TRC_SMPTE2084);
    cfg.el_present_flag=1;assert(!plz_base_transfer(&par));
    cfg.dv_profile=7;cfg.dv_bl_signal_compatibility_id=6;
    assert(plz_base_transfer(&par)==AVCOL_TRC_SMPTE2084);
    assert(plz_p7_layers(&par));
    cfg.dv_bl_signal_compatibility_id=0;
    assert(plz_p7_layers(&par) && !plz_base_transfer(&par));
    cfg.el_present_flag=0;
    assert(!plz_p7_layers(&par));
    cfg.el_present_flag=1;cfg.dv_bl_signal_compatibility_id=4;
    assert(!plz_p7_layers(&par));
    AVDOVIMetadata *md=av_dovi_metadata_alloc(NULL);
    AVDOVIRpuDataHeader *h=av_dovi_get_header(md);
    AVDOVIDataMapping *m=av_dovi_get_mapping(md);
    AVDOVIColorMetadata *c=av_dovi_get_color(md);
    h->bl_bit_depth=10;h->coef_log2_denom=20;h->disable_residual_flag=1;
    c->signal_eotf=65535;
    for(int j=0;j<9;j++)c->ycc_to_rgb_matrix[j]=c->rgb_to_lms_matrix[j]=(AVRational){j%4==0,1};
    for(int j=0;j<3;j++){
        c->ycc_to_rgb_offset[j]=(AVRational){0,1};
        AVDOVIReshapingCurve *r=&m->curves[j];
        r->num_pivots=2;r->pivots[1]=1023;r->mapping_idc[0]=AV_DOVI_MAPPING_POLYNOMIAL;
        r->poly_order[0]=1;r->poly_coef[0][1]=1<<20;
        m->nlq[j].vdr_in_max=1<<20;
    }
    evo_dovi_params a,b;
    assert(!plz_single_layer(md,5,&a));
    h->bl_video_full_range_flag=1;
    c->signal_color_space=2;
    assert(plz_single_layer(md,5,&a));
    assert(!plz_single_layer(md,8,&b));
    h->vdr_rpu_profile=1;
    assert(!plz_single_layer(md,5,&b));
    h->vdr_rpu_profile=0;
    h->disable_residual_flag=0;
    assert(!plz_single_layer(md,5,&b));
    evo_dovi_params_default(&b);
    assert(!b.plz_probe_token && !b.off[0] && b.off[1]==.5f && b.off[2]==.5f);
    for(int i=0;i<3;i++){
        assert(b.ycc[i][0]==1.f && b.lohi[i][2]==0);
        float white=b.lms[i][0]+b.lms[i][1]+b.lms[i][2];
        assert(white>.999f && white<1.001f);
    }
    assert(b.ycc[0][1]==799.f/8192 && b.ycc[2][2]==-5545.f/8192);
    h->bl_video_full_range_flag=0;
    c->signal_color_space=0;
    h->disable_residual_flag=1;
    assert(plz_single_layer(md,8,&a));
    m->curves[1].poly_coef[0][1]=1<<19;
    assert(plz_single_layer(md,8,&b));
    assert(a.lohi[0][3]==b.lohi[0][3] && a.coef[8][1]==1 && b.coef[8][1]==.5f);
    h->disable_residual_flag=0;m->nlq_method_idc=AV_DOVI_NLQ_LINEAR_DZ;
    assert(!plz_single_layer(md,8,&a) && plz_single_layer(md,7,&a));
    for(int j=0;j<3;j++){
        m->nlq[j].linear_deadzone_slope=1;
        assert(!plz_single_layer(md,7,&b));
        m->nlq[j].linear_deadzone_slope=0;
    }
    m->curves[2].mapping_idc[0]=AV_DOVI_MAPPING_MMR;
    m->curves[2].mmr_order[0]=4;
    assert(!plz_single_layer(md,7,&b));
    m->curves[2].mmr_order[0]=2;
    assert(plz_single_layer(md,7,&b));
    m->curves[0].pivots[1]=0;
    assert(!plz_single_layer(md,7,&b));
    av_free(md);
    puts("Profile 5 IPT, Profile 8 base transfers, independent reshape, invalid pivots and P7 MEL channel checks passed");
}
