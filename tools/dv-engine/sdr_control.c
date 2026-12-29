// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../scripts/tv_mpv/hdr_transfer.h"

// The TV compositor writes an sRGB UI texture. Preserve its gamut and
// convert the transfer to BT.709 before limited-range YCbCr encoding.
int render_sdr(const uint8_t *const src[3], const int pitch[3], int w, int h, uint8_t *out) {
    struct pz_planes image = {{src[0],src[1],src[2]}, {pitch[0],pitch[1],pitch[2]}, w,h,false};
    if (!pz_hdr_to_sdr(&image,false,out,4*w,w,h)) return 0;
    uint8_t transfer[256];
    for (int i=0;i<256;i++) {
        double s=i/255.0;
        double l=s<=0.04045 ? s/12.92 : pow((s+0.055)/1.055,2.4);
        transfer[i]=(uint8_t)lround(255*(l<0.018 ? 4.5*l : 1.099*pow(l,0.45)-0.099));
    }
    for (int i=0;i<w*h*4;i+=4)
        for (int c=0;c<3;c++) out[i+c]=transfer[out[i+c]];
    return 1;
}
