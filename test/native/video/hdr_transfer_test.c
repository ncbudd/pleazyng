// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../../scripts/tv_mpv/hdr_transfer.h"
#include <assert.h>
#include <string.h>

int main(void) {
    uint16_t y[6] = {64, 721, 42, 940, 721, 42}, u = 512, v = 512;
    struct pz_planes p = {{(uint8_t *)y, (uint8_t *)&u, (uint8_t *)&v}, {6,2,2}, 2,2,false};
    struct pz_pq_buffer buffer = {0};
    assert(pz_hlg_to_pq(&p, &buffer, false));
    // 75% HLG reference white is ~203 nits. 100% HLG is 1000 nits.
    assert(buffer.data[0] == 64 && abs(buffer.data[1]-573) <= 1);
    assert(abs(buffer.data[2]-723) <= 1 && buffer.data[1] == buffer.data[3]);
    assert(buffer.data[4] == 512 && buffer.data[5] == 512 && y[2] == 42);
    uint8_t sdr[20], match[16];
    memset(sdr, 42, sizeof(sdr));
    assert(pz_hdr_to_sdr(&p, true, sdr, 10, 2, 2));
    assert(sdr[0] == 0 && sdr[3] == 255 && sdr[8] == 42 && sdr[10] == 255);
    assert(sdr[4] > 200 && sdr[4] < 230 && sdr[4] == sdr[5] && sdr[5] == sdr[6]);
    struct pz_planes converted = {{(uint8_t *)buffer.data,(uint8_t *)&u,(uint8_t *)&v}, {4,2,2},2,2,false};
    assert(pz_hdr_to_sdr(&converted, false, match, 8, 2, 2));
    for (int i = 0; i < 16; i++) assert(abs(match[i] - sdr[i+(i>=8 ? 2 : 0)]) <= 1);
    assert(pz_map_hdr_to_sdr(&p, true, 4000, match, 8, 2, 2));
    assert(match[4]==sdr[4] && match[8]==255);
    assert(pz_map_hdr_to_sdr(&p, false, 4000, match, 8, 2, 2));
    assert(match[4]<255 && match[8]==255);
    assert(pz_map_hdr_to_sdr(&p, false, NAN, match, 8, 2, 2));
    assert(match[4]>=254);
    p.data[0] = (uint8_t *)(y+3);
    p.stride[0] = -6;
    assert(pz_hdr_to_sdr(&p, true, match, 8, 2, 2) && match[0] == 255 && match[8] == 0);
    int prev = 0;
    for (int i = 64; i <= 940; ++i) {
        y[3] = i;
        assert(pz_hlg_to_pq(&p, &buffer, true));
        assert(buffer.data[0] >= prev);
        prev = buffer.data[0];
    }
    y[3] = 500; v = 750; u = 380;
    assert(pz_hdr_to_sdr(&p, true, match, 8, 2, 2) && match[0] > match[1] && match[0] > match[2]);
    uint16_t py[6],uv[2]={u<<6,v<<6};
    for(int i=0;i<6;i++) py[i]=y[i]<<6;
    struct pz_planes packed={{(uint8_t *)(py+3),(uint8_t *)uv,NULL},{-6,4,0},2,2,true};
    assert(pz_hdr_to_sdr(&packed,true,sdr,8,2,2) && !memcmp(match,sdr,16));
    assert(pz_planar_pq(&packed,&buffer,false,false,NULL));
    assert(buffer.data[0]==500 && buffer.data[4]==u && buffer.data[5]==v);
    assert(pz_hlg_to_pq(&p,&buffer,true));
    uint16_t expected[6];
    memcpy(expected,buffer.data,sizeof(expected));
    assert(pz_hlg_to_pq(&packed,&buffer,true) && !memcmp(expected,buffer.data,sizeof(expected)));
    packed.stride[1]=2;
    assert(!pz_hlg_to_pq(&packed,&buffer,false));
    struct pz_pool *pool=NULL;
    uint8_t a[4*257*7],b[4*257*7];
    for (int i=0;i<6;i++) {
        assert(pz_render_sdr(&pool,&p,i%2,1800,a,28,7,257));
        assert(pz_map_hdr_to_sdr(&p,i%2,1800,b,28,7,257));
        assert(!memcmp(a,b,sizeof(a)));
    }
    pz_pool_close(&pool);
    p.stride[0] = 2;
    assert(!pz_hlg_to_pq(&p, &buffer, false));
    assert(!pz_hdr_to_sdr(&p, false, match, 8, 2, 2));
    p.stride[0] = 4;
    p.w = 1;
    assert(!pz_hlg_to_pq(&p, &buffer, false));
    free(buffer.data);
}
