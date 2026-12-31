// SPDX-License-Identifier: GPL-3.0-or-later
#include <assert.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>
#include "game_wire.h"
#include "midpoint.h"
#include "soak.h"
static int raw(char *dest,int cap,const char *bytes,int n) {
    z_stream z={0};
    z.next_in=(Bytef*)bytes;z.avail_in=n;z.next_out=(Bytef*)dest;z.avail_out=cap;
    if(inflateInit2(&z,-15)!=Z_OK)return -1;
    int ok=inflate(&z,Z_FINISH)==Z_STREAM_END;
    inflateEnd(&z);return ok?(int)z.total_out:-1;
}
#define PLZ_INFLATE raw
#include "novel.h"

static void books(const char *path) {
    PlzBook *book=calloc(1,sizeof *book);
    FILE *f=fopen(path,"rb");assert(f);fseek(f,0,SEEK_END);size_t n=ftell(f);rewind(f);
    uint8_t *data=malloc(n);assert(fread(data,1,n,f)==n);fclose(f);
    assert(plz_book_id(data,n)!=plz_book_id(data,n-1));
    for(size_t i=0;i<n;i++)assert(!plz_book_open(book,path,data,i));
    assert(plz_book_open(book,path,data,n)&&book->count==2);
    uint8_t *part=plz_unzip(book,book->leaf);assert(part);
    if(book->comic)assert(!strcmp((char*)part,"page2"));
    else {
        plz_readable((char*)part);
        assert(!strcmp((char*)part,"One & two\n"));
        assert(plz_line((char*)part,6)==6);
        assert(plz_line("étoile",1)==2);
    }
    free(part);
    data[book->leaf[0].start]^=4;
    assert(!plz_unzip(book,book->leaf));free(book);free(data);
}
#include "record_ts.h"
static void test_ts(void) {
    uint8_t input[188*8]={0},out[PLZ_TS_CHUNK+187];
    for(size_t i=0;i<sizeof input;i+=188){input[i]=0x47;input[i+3]=0x10;input[i+9]=(uint8_t)i;}
    for(size_t split=1;split<sizeof input;++split){
        PlzTs t={0};
        int n=plz_ts_feed(&t,input,split,out);
        assert(n==(int)(split/188*188)&&!memcmp(out,input,(size_t)n));
        int m=plz_ts_feed(&t,input+split,sizeof input-split,out);
        assert(n+m==(int)sizeof input && !memcmp(out,input+n,(size_t)m));
        assert(plz_ts_ready(&t)&&!t.pending);
    }
    PlzTs t={0};t.bytes=PLZ_TS_LIMIT-188;
    assert(plz_ts_feed(&t,input,sizeof input,out)==188&&t.bytes==PLZ_TS_LIMIT&&!t.pending);
    t.bytes=0;input[188]=0;
    assert(plz_ts_feed(&t,input,sizeof input,out)<0&&!plz_ts_ready(&t));
    input[188]=0x47;input[3]=0x90;
    assert(plz_ts_feed(&t,input,sizeof input,out)<0);
    input[3]=0x30;input[4]=183;
    assert(plz_ts_feed(&t,input,sizeof input,out)<0);
    puts("MPEG-TS recording packet splits, limit and damaged inputs passed");
}
static void test_soak(void) {
    assert(plz_uhd(3840,2160)&&!plz_uhd(1920,1080));
    for(unsigned kind=PLZ_FEL;kind<=PLZ_DV_CLOCK;kind++) {
        PlzSoak s={0};s.session=12345;PlzSample p={0};p.kind=kind;
        for(int i=0;i<=360;i++) {
            p.at=i*5000;p.fel=p.midpoints=i*120;
            for(int j=0;j<4;j++){p.position[j]=p.at+j*1000;p.frames[j]=i*120;p.timing[j].pictures=p.frames[j];}
            plz_observe(&s,&p);
        }
        assert(s.best[kind]==1800000 && s.observed==1800000 && s.intervals==360 && !s.breaks);
        assert(s.minMilliFps==(kind<=PLZ_HEVC?24000u:0u) && s.maxMilliFps==s.minMilliFps);
        char report[512];assert(plz_soak_json(&s,report,sizeof report,1,0));
        assert(strstr(report,"1800000") && strstr(report,"\"session\":12345"));
        size_t need=strlen(report)+1;
        assert(plz_soak_json(&s,report,need,1,0));
        assert(!plz_soak_json(&s,report,need-1,1,0));
        p.at+=5000;
        for(int j=0;j<4;j++){p.position[j]+=5000;p.frames[j]+=120;p.timing[j].pictures=p.frames[j];}
        if(kind==PLZ_GRID){
            PlzSoak grid=s;
            PlzSample uneven=p;
            uneven.frames[1]-=10;uneven.frames[2]+=10;
            uneven.timing[1].pictures-=10;uneven.timing[2].pictures+=10;
            plz_observe(&grid,&uneven);
            assert(grid.minMilliFps==22000 && grid.maxMilliFps==26000);
        }
        p.fel+=119;p.midpoints+=100;p.position[3]-=5000;
        if(kind==PLZ_HEVC)p.timing[0].stalls++;
        if(kind==PLZ_DV_CLOCK)p.position[0]+=30000;
        plz_observe(&s,&p);
        assert(s.breaks==1 && s.best[kind]==1800000);
        p.at+=9000;plz_observe(&s,&p);
        assert(s.breaks==2 && s.intervals==361);
        p.kind=0;plz_observe(&s,&p);assert(!s.prev.kind && s.breaks==3);
    }
    puts("Simulated UHD coverage, failed intervals, inactive panes and seek resets passed");
}
int main(int argc,char **argv) {
    test_soak();
    test_ts();
    assert(argc==3);books(argv[1]);books(argv[2]);
    assert(plz_gateway("https://host.local:8443")&&!plz_gateway("https://x@foo")&&!plz_gateway("https://a:65536"));
    assert(!plz_key("invalid")&&plz_key("abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"));
    assert(plz_sequence(" 47\r\n",5)==47 && !plz_sequence("18446744073709551616",20));
    uint8_t jpg[]={255,216},wav[19244]={0};
    memcpy(wav,"RIFF",4);memcpy(wav+8,"WAVEfmt ",8);memcpy(wav+20,"\1\0\2\0\200\273\0\0",8);
    wav[34]=16;memcpy(wav+36,"data\0\113\0\0",8);
    assert(plz_media(wav,sizeof wav,3,2,1)&&!plz_media(wav,42,4,3,1));
    assert(plz_media(jpg,2,2,1,0)&&!plz_media(jpg,2,2,2,0));
    char pad[160];plz_pad(pad,15,1,-32768,1,0,32768,0,32767);
    assert(!strcmp(pad,"{\"mask\":15,\"axes\":[-32767,0,0,32767,0,32767]}"));
    for(int rgb=0;rgb<2;rgb++) {
        const int w=86,h=54,len=rgb?w*h*4:w*h*3/2;
        uint8_t *a=calloc(1,len),*b=malloc(len),*m=malloc(len);
        memset(b,40,len);memset(a,20,len);
        assert(plz_midpoint(a,b,m,w,h,rgb));
        for(int i=0;i<len;i++)assert(m[i]==30);
        memset(b,249,len);assert(!plz_midpoint(a,b,m,w,h,rgb));
        for(int i=0;i<len;i++){a[i]=(i*151+i/7)&255;b[i]=a[i>=4?i-4:0];}
        assert(plz_midpoint(a,b,m,w,h,rgb));
        assert(!plz_midpoint(a,b,m,3842,2160,rgb));
        free(a);free(b);free(m);
    }
    size_t pixels=3840u*2160, bytes=pixels*3/2;
    uint8_t *a=malloc(bytes),*b=malloc(bytes),*out=malloc(bytes);
    assert(a&&b&&out);
    memset(a,21,bytes);memset(b,22,pixels);memset(b+pixels,207,pixels/2);
    assert(plz_midpoint(a,b,out,3840,2160,0));
    for(size_t i=0;i<bytes;i++)assert(out[i]==(i<pixels?22:114));
    assert(plz_midpoint_planes(a,b+pixels,b,b+pixels,out,3840,2160,0));
    assert(out[bytes-1]==207);
    free(a);free(b);free(out);
    puts("EPUB spine, CBZ, deflate, CRC, controller, sequence, PCM and neural midpoint checks passed");
}
