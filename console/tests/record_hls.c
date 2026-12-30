// SPDX-License-Identifier: GPL-3.0-or-later
#include "record_hls.h"
#include <assert.h>
#include <stdio.h>

#define HEAD "#EXTM3U\r\n#EXT-X-TARGETDURATION:3\r\n"
#define ITEM "#EXTINF:2.250,\npart.ts\n"
#define END "#EXT-X-ENDLIST\n"

int main(void) {
    PlzHlsCursor cursor;
    memset(&cursor,0,sizeof cursor);
    PlzPlaylist list;
    char live[]=HEAD "#EXT-X-MEDIA-SEQUENCE:10\n" ITEM ITEM ITEM ITEM;
    assert(plz_hls_parse(&list,live,sizeof live-1,&cursor));
    assert(list.first==1&&list.count==4&&list.sequence==10&&list.target==3&&!list.ended);
    for(unsigned i=list.first;i<list.count;i++)plz_hls_advance(&cursor,&list,i);
    assert(cursor.next==14&&cursor.duration==6750);
    char slide[]=HEAD "#EXT-X-MEDIA-SEQUENCE:13\n" ITEM ITEM END;
    assert(plz_hls_parse(&list,slide,sizeof slide-1,&cursor));
    assert(list.first==1&&list.ended);
    const char *bad[]={
        HEAD "#EXT-X-MEDIA-SEQUENCE:16\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:18446744073709551615\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\n#EXT-X-KEY:METHOD=AES-128\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\n#EXT-X-MAP:URI=\"map\"\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\n#EXT-X-STREAM-INF:BANDWIDTH=50000\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\n#EXT-X-DISCONTINUITY\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\n#EXT-X-BYTERANGE:5000\n" ITEM,
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\n#EXTINF:0,\nx.ts\n",
        HEAD "#EXT-X-MEDIA-SEQUENCE:14\nx.ts\n",HEAD ITEM
    };
    for(size_t i=0;i<sizeof bad/sizeof *bad;++i) {
        char temp[256];
        strcpy(temp,bad[i]);
        assert(!plz_hls_parse(&list,temp,strlen(temp),&cursor));
    }
    char child[PLZ_HLS_URL];
    const char *base="https://test.local:9000/tv/list.m3u8?key=source";
    assert(plz_hls_url(base)&&!plz_hls_url("x.ts?k=.m3u8"));
    assert(plz_hls_path(base,"abc.ts",child)&&!strcmp(child,"https://test.local:9000/tv/abc.ts"));
    assert(plz_hls_path(base,"/abc.ts",child)&&!strcmp(child,"https://test.local:9000/abc.ts"));
    assert(plz_hls_path(base,"https://test.local:9000/abc.ts",child));
    const char *foreign[]={"//other/x.ts","https://test.local:90001/x.ts","http://test.local:9000/x.ts",
        "../x.ts","foo/../b.ts","/?secret.ts","/x.y","x.ts\n","\\x.ts","x.ts?token=one.ts","/%2f%2fother/x.ts"};
    for(size_t i=0;i<sizeof foreign/sizeof *foreign;++i)assert(!plz_hls_path(base,foreign[i],child));
    uint8_t bytes[188]={0x47,0x1f,0xff,0x10};
    assert(plz_hls_segment(bytes,188)&&!plz_hls_segment(bytes,187));
    bytes[1]|=0x80;
    assert(!plz_hls_segment(bytes,188));
    puts("HLS live overlap, sequence gaps, URL boundaries, unsupported tags and segment validation passed");
}
