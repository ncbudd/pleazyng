// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "dual.hpp"

// Join split-track pictures before either pane decoder sees its codec
// parameters. A pane owns its own bounded window and seek lifetime.
void *pleazyng_pane_tracks(AVFormatContext *fmt,int base){
    if(!pleazyng_fel_enabled() || plz_find_el(fmt,base,0)<0)return NULL;
    plz_dual *d=av_mallocz(sizeof(*d));
    if(!d)return NULL;
    if(plz_find_el(fmt,base,1)<0){av_free(d);return NULL;}
    plz_dual_begin(d,fmt,base,1);
    if(d->enhance<0){plz_dual_reset(d,1);av_free(d);return NULL;}
    return d;
}
int pleazyng_pane_read(void *tracks,AVFormatContext *fmt,AVPacket *packet){
    return tracks?plz_dual_read(tracks,fmt,packet):av_read_frame(fmt,packet);
}
void pleazyng_pane_flush(void *tracks,int close){
    if(!tracks)return;
    plz_dual_reset(tracks,close);
    if(close)av_free(tracks);
}
