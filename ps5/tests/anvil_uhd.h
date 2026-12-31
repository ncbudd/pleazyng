// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

static int pattern(int x,int y){
    return ((x*117+y*79+x*y*13)^(x*x+5*y))&255;
}

// Use the same moving 10-bit pair for CPU and GPU midpoint measurements.
static void init_uhd_pair(AVFrame *f[2]){
    f[0]=av_frame_alloc();
    f[1]=av_frame_alloc();
    for(int i=0;i<2;i++){
        AVFrame *a=f[i];assert(a);
        a->width=3840;a->height=2160;a->format=AV_PIX_FMT_YUV420P10LE;
        assert(av_frame_get_buffer(a,32)>=0);
        for(int c=0;c<3;c++)for(int y=0;y<(a->height>>!!c);y++){
            uint16_t *row=(uint16_t*)(a->data[c]+y*a->linesize[c]);
            for(int x=0;x<(a->width>>!!c);x++)
                row[x]=c?512:4*pattern(x+4*i,y)+((x+y)&3);
        }
    }
}
