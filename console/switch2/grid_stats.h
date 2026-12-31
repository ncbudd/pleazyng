// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdio.h>
#include "native_hdr.h"

// The same writer runs against the device's VideoStats and the host fixture.
static void plzWriteGrid(FILE *out,int audible,Player *player,long long session) {
    PlzHdrGridStats grid=plzHdrGridStats();
    fprintf(out,"{\"schema\":1,\"platform\":\"switch2\",\"session\":%lld,\"audioPane\":%d,"
        "\"hdrSwaps\":%u,\"hdrSwapFailures\":%u,"
        "\"hdrGridSwaps\":%u,\"hdrGridLongestGapMs\":%u,\"panes\":[",
        session,audible+1,plzHdrSwaps(),plzHdrSwapFailures(),grid.swaps,grid.longestGapMs);
    for(int i=-1;i<3;i++) {
        if(i>=0&&!panes[i].v)continue;
        int w,h;double aspect;
        if(i<0)playerSize(player,&w,&h,&aspect);
        else videoSize(panes[i].v,&w,&h,&aspect);
        VideoStats st=i<0?playerStats(player):videoStats(panes[i].v);
        fprintf(out,"%s{\"index\":%d,\"width\":%d,\"height\":%d,\"decoded\":%u,\"shown\":%u,"
            "\"dropped\":%u,\"fel\":%u,\"rpuOnly\":%u,\"midpoints\":%u,\"midpointMisses\":%u,"
            "\"hevcHardware\":%u,\"hevcSoftware\":%u,\"tenBit\":%u,\"baseTenBit\":%u,"
            "\"nativeHdr\":%u,\"hdrFallbacks\":%u,\"toneMapped\":%u,\"unmappedTenBit\":%u}",
            i<0?"":",",i+1,w,h,st.decoded,st.shown,st.dropped,st.fel,st.rpu,st.midpoints,st.budget_misses,
            st.hevc_hw,st.hevc_sw,st.ten_bit,st.base_ten_bit,st.native_hdr,st.hdr_fallbacks,
            st.tone_mapped,st.unmapped_ten_bit);
    }
    fputs("]}\n",out);
}
