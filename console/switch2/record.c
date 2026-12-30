// SPDX-License-Identifier: GPL-3.0-or-later
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include "app.h"
#include "extras.h"
#include "approot.h"
#include "buttons.h"
#include "font.h"
#include "keyboard_system.h"
#include "net.h"
#include "record_ts.h"

static struct {
    pthread_t worker;
    bool active,error;
    atomic_bool stop,done;
    atomic_uint mib;
    unsigned duration;
    uint64_t start,check;
    char url[2048],path[640],temp[650],folder[560];
    const char *message;
    FILE *file;
    PlzTs ts;
    uint8_t out[PLZ_TS_CHUNK+187];
} rec;

static uint64_t clockNs(void){return armTicksToNs(armGetSystemTick());}
static bool writeData(const void *data,size_t size,void *unused) {
    (void)unused;
    const uint8_t *src=data;
    while(size) {
        if(rec.stop || rec.ts.bytes>=PLZ_TS_LIMIT ||
            (clockNs()-rec.start)/60000000000ULL>=rec.duration)return false;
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
            rec.error=true;return false;
        }
        src+=len;size-=len;rec.mib=(unsigned)(rec.ts.bytes>>20);
    }
    return true;
}
static void *recordStream(void *unused) {
    (void)unused;
    char error[NET_ERROR_MAX];
    long status=0;
    NetClient *c=netClientOpen();
    if(c) {
        NetRequest req={.url=rec.url,.stall_s=8};
        netFetch(c,&req,writeData,NULL,&status,error,sizeof error);
        netClientClose(c);
    }
    bool saved=!fclose(rec.file) && !rec.error && status==200 && plz_ts_ready(&rec.ts);
    if(!saved || rename(rec.temp,rec.path)) {
        remove(rec.temp);
        rec.message="Could not save. Check free space and use a direct MPEG-TS stream.";
    } else if(!rec.message) {
        rec.message=rec.ts.bytes==PLZ_TS_LIMIT?"Saved at the 4095 MiB file limit.":
            rec.stop || (clockNs()-rec.start)/60000000000ULL>=rec.duration?
            "Recording saved. Open it from Files.":"Stream ended early. Saved complete packets.";
    }
    rec.done=true;
    return NULL;
}
void plzFinishRecording(void) {
    if(!rec.active)return;
    rec.stop=true;
    pthread_join(rec.worker,NULL);
    rec.active=false;
    memset(rec.url,0,sizeof rec.url);
    netExit();
}
static void startCapture(void) {
    rec.message="Cannot start recording. Check the address, network and SD card.";
    memset(rec.url,0,sizeof rec.url);
    if(systemKeyboardInput("Direct HTTP(S) MPEG-TS URL","",rec.url,sizeof rec.url,1500)!=SYSTEM_KEYBOARD_OK ||
        (strncmp(rec.url,"http://",7) && strncmp(rec.url,"https://",8)) || strpbrk(rec.url,"\r\n"))return;
    if(!appRootMakeFolder(rec.folder) || !netInit())return;
    rec.start=clockNs();
    snprintf(rec.path,sizeof rec.path,"%s/TV-%llu.ts",rec.folder,(unsigned long long)rec.start);
    snprintf(rec.temp,sizeof rec.temp,"%s.part",rec.path);
    struct stat st;
    if(!stat(rec.path,&st) || !stat(rec.temp,&st) || !(rec.file=fopen(rec.temp,"wb"))){netExit();return;}
    rec.ts=(PlzTs){0};rec.check=rec.mib=0;rec.error=false;rec.stop=rec.done=false;rec.message=NULL;
    if(pthread_create(&rec.worker,NULL,recordStream,NULL)) {
        fclose(rec.file);remove(rec.temp);netExit();rec.message="Recording thread unavailable.";return;
    }
    rec.active=true;
}
void plzInitRecorder(void) {
    rec.message=NULL;rec.duration=60;
    appConfigPath(rec.folder,sizeof rec.folder,"Recordings");
}
bool plzRecorder(uint64_t keys) {
    if(rec.active && rec.done)plzFinishRecording();
    if(rec.active) {
        if(keys&(HidNpadButton_X|HidNpadButton_B))rec.stop=true;
    } else {
        if(keys&HidNpadButton_B){memset(rec.url,0,sizeof rec.url);return false;}
        if(keys&BUTTONS_LEFT && rec.duration>15)rec.duration-=15;
        if(keys&BUTTONS_RIGHT && rec.duration<240)rec.duration+=15;
        if(keys&HidNpadButton_A)startCapture();
    }
    char line[180];
    if(rec.active)snprintf(line,sizeof line,"%s   %u MiB   /   %llu of %u min",rec.stop?"Finishing…":"Recording",(unsigned)rec.mib,
        (unsigned long long)((clockNs()-rec.start)/60000000000ULL),rec.duration);
    else snprintf(line,sizeof line,"Left / Right   %u minutes       A   Enter stream and record       B   Back",rec.duration);
    fontDraw(FONT_BOLD,34,74,46,"Record live TV",GFX_RGB(233,238,244));
    fontDraw(FONT_REGULAR,23,74,148,line,GFX_RGB(107,230,199));
    fontDraw(FONT_REGULAR,21,74,211,"Keep this screen open and the console awake. One direct MPEG-TS stream, up to 4095 MiB.",GFX_RGB(233,238,244));
    fontDrawClipped(FONT_REGULAR,20,74,285,1110,rec.folder,GFX_RGB(158,170,188));
    fontDraw(FONT_REGULAR,20,74,629,rec.active?"X   Finish and save":rec.message?rec.message:"HLS playlists are playback only.",GFX_RGB(233,238,244));
    return true;
}
