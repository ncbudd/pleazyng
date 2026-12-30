// SPDX-License-Identifier: GPL-3.0-or-later
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#ifndef PLZ_RECORD_HOST_TEST
#include "app.h"
#include "extras.h"
#include "approot.h"
#include "buttons.h"
#include "font.h"
#include "keyboard_system.h"
#include "net.h"
#endif
#include "record_hls.h"
#include "record_window.h"
#include <time.h>

static struct {
    pthread_t worker;
    bool active,error;
    atomic_bool stop,done,discard;
    atomic_uint mib;
    unsigned duration,delay,budget;
    PlzRecordWindow window;
    bool waiting;
    uint64_t start,check;
    char url[2048],path[640],temp[650],folder[560];
    const char *message;
    FILE *file;
    PlzTs ts;
    uint8_t out[PLZ_TS_CHUNK+187];
} rec;

static uint64_t clockNs(void){return armTicksToNs(armGetSystemTick());}
static bool recordStopped(void) {
    return rec.stop||(clockNs()-rec.start)/1000000000ULL>=rec.budget;
}
static bool writeData(const void *data,size_t size,void *unused) {
    (void)unused;
    const uint8_t *src=data;
    while(size) {
        if(recordStopped()||rec.ts.bytes>=PLZ_TS_LIMIT)return false;
        if(rec.ts.bytes>=rec.check) {
            struct statvfs stats;
            if(!statvfs(rec.folder,&stats) && (uint64_t)stats.f_bavail*stats.f_bsize<(128u<<20)) {
                rec.message="Storage low. Capture stopped.";return false;
            }
            rec.check=rec.ts.bytes+(8u<<20);
        }
        size_t len=size>PLZ_TS_CHUNK?PLZ_TS_CHUNK:size;
        int n=plz_ts_feed(&rec.ts,src,len,rec.out);
        if(n<0 || (n && fwrite(rec.out,1,(size_t)n,rec.file)!=(size_t)n)) {
            rec.error=true;rec.message="Storage write failed. Capture stopped.";return false;
        }
        src+=len;size-=len;rec.mib=(unsigned)(rec.ts.bytes>>20);
    }
    return true;
}
typedef struct {
    uint8_t *data;
    size_t size,limit;
    bool rejected;
} RecBuffer;
static bool collectPart(const void *data,size_t size,void *opaque) {
    RecBuffer *b=opaque;
    if(recordStopped()||size>b->limit-b->size){
        b->rejected=true;
        if(!recordStopped())rec.message="HLS playlist or segment exceeds the size limit.";
        return false;
    }
    memcpy(b->data+b->size,data,size);b->size+=size;
    return true;
}
static size_t readPart(NetClient *client,const char *url,uint8_t *data,size_t limit) {
    uint64_t elapsed=(clockNs()-rec.start)/1000000000ULL;
    if(elapsed>=rec.budget||rec.stop)return 0;
    unsigned remaining=rec.budget-(unsigned)elapsed;
    NetRequest req={.url=url,.hls_segment=true,.interrupted=recordStopped,.timeout_s=remaining<20?remaining:20,.stall_s=8};
    RecBuffer b={data,0,limit,false};
    char error[NET_ERROR_MAX];long status=0;
    return netFetch(client,&req,collectPart,&b,&status,error,sizeof error)&&!b.rejected&&status==200?b.size:0;
}
static bool recordHls(NetClient *c,PlzPlaylist *list,uint8_t *body,uint8_t *segment) {
    PlzHlsCursor cursor={0};
    unsigned stale=0;
    while(!recordStopped()) {
        size_t length=readPart(c,rec.url,body,PLZ_HLS_LIST);
        if(recordStopped())break;
        body[length]=0;
        if(!plz_hls_parse(list,(char*)body,length,&cursor))return false;
        for(unsigned i=list->first;i<list->count&&!rec.stop;++i) {
            if(!plz_hls_fits(&cursor,list,i,rec.budget))return true;
            char url[PLZ_HLS_URL];
            if(!plz_hls_path(rec.url,list->part[i].url,url))return false;
            size_t n=readPart(c,url,segment,PLZ_HLS_PART);
            if(recordStopped())return true;
            if(!plz_hls_segment(segment,n))return false;
            if(n>PLZ_TS_LIMIT-rec.ts.bytes){rec.message="Stopped at the file limit.";return true;}
            struct statvfs stats;
            if(!statvfs(rec.folder,&stats)&&(uint64_t)stats.f_bavail*stats.f_bsize<(128u<<20)){
                rec.message="Storage low. Capture stopped.";return true;
            }
            if(fwrite(segment,1,n,rec.file)!=n){rec.error=true;rec.message="Storage write failed. Capture stopped.";return false;}
            rec.ts.bytes+=n;rec.mib=(unsigned)(rec.ts.bytes>>20);
            plz_hls_advance(&cursor,list,i);
            if(cursor.duration>=rec.budget*1000u)return true;
        }
        if(list->ended)break;
        stale=list->first==list->count?stale+1:0;
        if(stale>=8)return false;
        for(unsigned j=0;j<list->target*5&&!recordStopped();++j)svcSleepThread(100000000);
    }
    return true;
}
static void *recordStream(void *unused) {
    (void)unused;
    char error[NET_ERROR_MAX];
    long status=0;
    NetClient *c=netClientOpen();
    if(c) {
        if(plz_hls_url(rec.url)) {
            PlzPlaylist *list=malloc(sizeof *list);
            uint8_t *body=malloc(PLZ_HLS_LIST+1),*segment=malloc(PLZ_HLS_PART);
            if(list&&body&&segment&&recordHls(c,list,body,segment))status=200;
            free(segment);free(body);free(list);
        } else {
            NetRequest req={.url=rec.url,.interrupted=recordStopped,.timeout_s=rec.budget,.stall_s=8};
            bool ok=netFetch(c,&req,writeData,NULL,&status,error,sizeof error);
            if((!ok||rec.ts.pending)&&!recordStopped()&&!rec.message&&rec.ts.bytes<PLZ_TS_LIMIT)
                rec.error=true;
        }
        netClientClose(c);
    }
    bool saved=!fclose(rec.file) && !rec.discard && !rec.error && status==200 && plz_ts_ready(&rec.ts);
    if(!saved || rename(rec.temp,rec.path)) {
        const char *kept=rec.message;
        remove(rec.temp);
        rec.message=rec.discard?"Recording discarded.":kept?kept:"Check storage and use direct TS or a clear HTTPS HLS media playlist.";
    } else if(!rec.message) {
        rec.message=rec.ts.bytes==PLZ_TS_LIMIT?"Saved at the 4095 MiB file limit.":
            rec.stop || (clockNs()-rec.start)/1000000000ULL>=rec.budget?
            "Recording saved. Open it from Files.":"Stream ended early. Saved complete packets.";
    }
    rec.done=true;
    return NULL;
}
#ifndef PLZ_RECORD_HOST_TEST
void plzFinishRecording(void) {
    if(rec.waiting) {
        rec.waiting=false;
        memset(rec.url,0,sizeof rec.url);
        rec.message="Scheduled recording cancelled.";
    }
    if(!rec.active)return;
    rec.stop=true;
    pthread_join(rec.worker,NULL);
    rec.active=false;
    memset(rec.url,0,sizeof rec.url);
    netExit();
}
static void scheduleCapture(void) {
    rec.message="Cannot start recording. Check the address, network and SD card.";
    memset(rec.url,0,sizeof rec.url);
    if(systemKeyboardInput("HTTP(S) MPEG-TS or HTTPS .m3u8 URL","",rec.url,sizeof rec.url,1500)!=SYSTEM_KEYBOARD_OK ||
        (strncmp(rec.url,"http://",7) && strncmp(rec.url,"https://",8)) || strpbrk(rec.url,"\r\n"))return;
    if(plz_hls_url(rec.url)&&(strncmp(rec.url,"https://",8)||strchr(rec.url,'@')))return;
    if(!plz_record_plan(&rec.window,time(NULL),rec.delay*60,rec.duration*60)){
        rec.message="Check the console clock.";return;
    }
    rec.waiting=true;rec.message=NULL;rec.delay=0;
}
static void startCapture(int budget) {
    rec.waiting=false;
    if(!budget) {
        memset(rec.url,0,sizeof rec.url);
        rec.message="Recording window missed. Check the console clock.";return;
    }
    rec.budget=(unsigned)budget;
    rec.message="Cannot start recording. Check the network and SD card.";
    if(!appRootMakeFolder(rec.folder) || !netInit())return;
    rec.start=clockNs();
    snprintf(rec.path,sizeof rec.path,"%s/TV-%llu.ts",rec.folder,(unsigned long long)rec.start);
    snprintf(rec.temp,sizeof rec.temp,"%s.part",rec.path);
    struct stat st;
    if(!stat(rec.path,&st) || !stat(rec.temp,&st) || !(rec.file=fopen(rec.temp,"wb"))){netExit();return;}
    rec.ts=(PlzTs){0};rec.check=rec.mib=0;rec.error=false;rec.stop=rec.done=rec.discard=false;rec.message=NULL;
    if(pthread_create(&rec.worker,NULL,recordStream,NULL)) {
        fclose(rec.file);remove(rec.temp);netExit();rec.message="Recording thread unavailable.";return;
    }
    rec.active=true;
}
void plzInitRecorder(void) {
    rec.message=NULL;rec.duration=60;rec.delay=0;
    appConfigPath(rec.folder,sizeof rec.folder,"Recordings");
}
bool plzRecorder(uint64_t keys) {
    if(rec.active && rec.done)plzFinishRecording();
    if(rec.waiting) {
        if(keys&(HidNpadButton_B|HidNpadButton_Y))plzFinishRecording();
    } else if(rec.active) {
        if(keys&HidNpadButton_Y){rec.discard=true;rec.stop=true;}
        else if(keys&(HidNpadButton_X|HidNpadButton_B))rec.stop=true;
    } else {
        if(keys&HidNpadButton_B){memset(rec.url,0,sizeof rec.url);return false;}
        if(keys&BUTTONS_LEFT && rec.duration>15)rec.duration-=15;
        if(keys&BUTTONS_RIGHT && rec.duration<240)rec.duration+=15;
        if(keys&HidNpadButton_X) {
            char value[16]={0};
            if(systemKeyboardInput("Start in minutes (0–1440, 0 for now)","",value,sizeof value,4)==SYSTEM_KEYBOARD_OK)
                rec.message=plz_delay_minutes(value,&rec.delay)?NULL:"Choose 0 to 1440 whole minutes.";
        } else if(keys&HidNpadButton_A)scheduleCapture();
    }
    int phase=rec.waiting?plz_record_phase(&rec.window,time(NULL)):0;
    if(rec.waiting&&phase>=0)startCapture(phase);
    char line[180];
    if(rec.active)snprintf(line,sizeof line,"%s   %u MiB   /   %llu of %u min",rec.stop?"Finishing…":"Recording",(unsigned)rec.mib,
        (unsigned long long)((clockNs()-rec.start)/60000000000ULL),rec.duration);
    else if(rec.waiting)snprintf(line,sizeof line,"Starts in %d s   •   %u minutes       B or Y   Cancel", -phase,rec.duration);
    else snprintf(line,sizeof line,"Left / Right   %u min     X   Start in %u min     A   Enter stream     B   Back",rec.duration,rec.delay);
    fontDraw(FONT_BOLD,34,74,46,"Record live TV",GFX_RGB(233,238,244));
    fontDraw(FONT_REGULAR,23,74,148,line,GFX_RGB(107,230,199));
    fontDraw(FONT_REGULAR,21,74,211,"Keep this screen open and the console awake. MPEG-TS or HTTPS HLS, up to 4095 MiB.",GFX_RGB(233,238,244));
    fontDrawClipped(FONT_REGULAR,20,74,285,1110,rec.folder,GFX_RGB(158,170,188));
    fontDraw(FONT_REGULAR,20,74,629,rec.active?"X or B   Finish and save     Y   Discard":rec.message?rec.message:"HLS requires a clear .m3u8 media playlist with same-origin TS segments.",GFX_RGB(233,238,244));
    return true;
}
#endif
