// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the Switch writer with real files and controlled network and time.
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#define PLZ_RECORD_HOST_TEST
#define NET_ERROR_MAX 128
typedef int NetClient;
typedef struct {
    const char *url;
    bool hls_segment;
    bool (*interrupted)(void);
    long timeout_s,stall_s;
} NetRequest;
typedef bool (*Sink)(const void *,size_t,void *);
static bool netFetch(NetClient *,const NetRequest *,Sink,void *,long *,char *,size_t);
static NetClient client;
static NetClient *netClientOpen(void){return &client;}
static void netClientClose(NetClient *c){assert(c==&client);}
static uint64_t ticks;
static uint64_t armGetSystemTick(void){return ticks;}
static uint64_t armTicksToNs(uint64_t value){return value;}
static void svcSleepThread(uint64_t delay){ticks+=delay;}

#include "../switch2/record.c"

enum Mode { RAW, TRUNCATED, INTERRUPTED, DEADLINE, VOD, STOP, DISCARD, SHORT_WINDOW };
static enum Mode mode;
static unsigned requests;
static uint8_t packets[188*10];
static bool netFetch(NetClient *c,const NetRequest *req,Sink sink,void *user,long *code,char *err,size_t n) {
    (void)err;(void)n;
    assert(c==&client&&req->interrupted&&!req->interrupted());
    ++requests;
    *code=200;
    if(plz_hls_url(req->url)) {
        const char *list="#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:1.5,\na.ts\n#EXTINF:1.5,\nb.ts\n#EXT-X-ENDLIST\n";
        return sink(list,strlen(list),user);
    }
    if(strstr(req->url,"/b.ts")&&(mode==STOP||mode==DISCARD)) {
        assert(sink(packets,17,user));
        rec.discard=mode==DISCARD;
        rec.stop=true;
        assert(req->interrupted());
        return false;
    }
    assert(sink(packets,137,user));
    assert(sink(packets+137,sizeof packets-137,user));
    if(mode==TRUNCATED||mode==DEADLINE)assert(sink(packets,17,user));
    if(mode==DEADLINE) {
        ticks+=req->timeout_s*UINT64_C(1000000000);
        assert(req->interrupted());
        return false;
    }
    return mode!=INTERRUPTED;
}
static void check(enum Mode test,unsigned calls,unsigned copies) {
    mode=test;requests=0;
    rec.stop=rec.discard=rec.error=rec.done=false;
    rec.ts=(PlzTs){0};rec.start=ticks;rec.check=0;rec.message=NULL;
    rec.budget=mode==SHORT_WINDOW?2:60;
    strcpy(rec.folder,".");
    strcpy(rec.path,"saved.ts");strcpy(rec.temp,"recording.part");
    strcpy(rec.url,test>=VOD?"https://tv.invalid/list.m3u8":"https://tv.invalid/raw.ts");
    rec.file=fopen(rec.temp,"wbx");
    assert(rec.file);
    recordStream(NULL);
    struct stat st;
    assert(rec.done&&requests==calls&&stat(rec.temp,&st)!=0);
    FILE *file=fopen(rec.path,"rb");
    if(!copies){assert(!file);return;}
    assert(file);
    uint8_t data[sizeof packets];
    for(unsigned i=0;i<copies;++i) {
        assert(fread(data,1,sizeof data,file)==sizeof data);
        assert(!memcmp(data,packets,sizeof data));
    }
    assert(fgetc(file)==EOF&&!ferror(file));
    fclose(file);assert(!remove(rec.path));
}
int main(void) {
    for(size_t i=0;i<sizeof packets;i+=188){packets[i]=0x47;packets[i+3]=0x10;}
    check(RAW,1,1);
    check(TRUNCATED,1,0);
    check(INTERRUPTED,1,0);
    check(DEADLINE,1,1);
    check(VOD,3,2);
    check(STOP,3,1);
    check(DISCARD,3,0);
    check(SHORT_WINDOW,2,1);
    puts("Switch recorder deadlines, duration, transport failures, save and discard passed");
    return 0;
}
