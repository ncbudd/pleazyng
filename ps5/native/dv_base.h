// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <libavutil/dovi_meta.h>
#include <libavutil/pixfmt.h>

// A missing or conflicting dvcC must not force an unknown base to PQ.
// Both movie playback and independent previews use the same rule.
static inline enum AVColorTransferCharacteristic plz_compatible_transfer(const AVDOVIDecoderConfigurationRecord *r){
    if(!r || !r->bl_present_flag || !r->rpu_present_flag)return AVCOL_TRC_UNSPECIFIED;
    if(r->dv_profile==7 && r->el_present_flag && r->dv_bl_signal_compatibility_id==6)
        return AVCOL_TRC_SMPTE2084;
    if(r->dv_profile==8 && !r->el_present_flag){
        switch(r->dv_bl_signal_compatibility_id){
        case 1: return AVCOL_TRC_SMPTE2084;
        case 2: return AVCOL_TRC_BT709;
        case 4: return AVCOL_TRC_ARIB_STD_B67;
        }
    }
    return AVCOL_TRC_UNSPECIFIED;
}
