// SPDX-License-Identifier: GPL-3.0-or-later
#include "record_hls.h"
#include "record_window.h"
#include <assert.h>
#include <stdio.h>

#define HEAD "#EXTM3U\r\n#EXT-X-TARGETDURATION:3\r\n"
#define ITEM "#EXTINF:2.250,\npart.ts\n"
#define END "#EXT-X-ENDLIST\n"

int main(void) {
    unsigned delay=10;
    assert(plz_delay_minutes("0",&delay)&&delay==0);
    assert(plz_delay_minutes("1440",&delay)&&delay==1440);
    assert(!plz_delay_minutes("1441",&delay)&&!plz_delay_minutes("-1",&delay));
    assert(!plz_delay_minutes("1x",&delay)&&!plz_delay_minutes("",&delay));
    PlzRecordWindow w;
    assert(!plz_record_plan(&w,INT64_MAX,1,60));
    assert(!plz_record_plan(&w,1,86401,1));
    assert(!plz_record_plan(&w,1,0,0));
    assert(plz_record_plan(&w,100,0,60)&&plz_record_phase(&w,100)==60);
    assert(plz_record_plan(&w,100,60,900));
    assert(!plz_record_phase(&w,99));
    assert(plz_record_phase(&w,100)==-60&&plz_record_phase(&w,159)==-1);
    assert(plz_record_phase(&w,160)==900&&plz_record_phase(&w,1000)==60);
    assert(!plz_record_phase(&w,1060)&&!plz_record_phase(&w,5000));
    PlzHlsCursor cursor;
    memset(&cursor,0,sizeof cursor);
    PlzPlaylist list;
    char edge[]=HEAD "#EXTINF:2.0000001,\na.ts\n#EXTINF:2.001000,\nb.ts\n" END;
    assert(plz_hls_parse(&list,edge,sizeof edge-1,&cursor));
    assert(list.part[0].ms==2001 && list.part[1].ms==2001);
    assert(!plz_hls_fits(&cursor,&list,0,2));
    char over[]=HEAD "#EXTINF:60.00001,\npart.ts\n";
    assert(!plz_hls_parse(&list,over,sizeof over-1,&cursor));
    char live[]=HEAD "#EXT-X-MEDIA-SEQUENCE:10\n" ITEM ITEM ITEM ITEM;
    assert(plz_hls_parse(&list,live,sizeof live-1,&cursor));
    assert(list.first==1&&list.count==4&&list.sequence==10&&list.target==3&&!list.ended);
    for(unsigned i=list.first;i<list.count;i++)plz_hls_advance(&cursor,&list,i);
    assert(cursor.next==14&&cursor.duration==6750);
    char slide[]=HEAD "#EXT-X-MEDIA-SEQUENCE:13\n" ITEM ITEM END;
    assert(plz_hls_parse(&list,slide,sizeof slide-1,&cursor));
    assert(list.first==1&&list.ended);
    assert(plz_hls_fits(&cursor,&list,1,9));
    assert(!plz_hls_fits(&cursor,&list,1,8));
    assert(!plz_hls_fits(&cursor,&list,1,6));
    assert(!plz_hls_fits(&cursor,&list,2,9));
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
