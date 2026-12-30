// SPDX-License-Identifier: GPL-3.0-or-later
#include <dirent.h>
#include <pthread.h>
#include <sys/stat.h>
#ifndef PLZ_POD_TEST
#include "app.h"
#include "approot.h"
#include "audio.h"
#include "buttons.h"
#include "extras.h"
#include "font.h"
#include "keyboard_system.h"
#include "net.h"
#endif
#include "podcast.h"

#define POD_TEXT GFX_RGB(233,238,244)
#define POD_FOCUS GFX_RGB(107,230,199)

static struct {
    char folder[560],path[840],temp[850],url[2048],position[840];
    PodEntry *entries;
    int index,count;
    bool feed,busy,loading,paused,ok;
    const char *message;
    Audio *audio;
    int64_t pts;
    PodTransfer transfer;
    pthread_t worker;
    atomic_bool done;
} pod;

static void localFiles(const char *select) {
    pod.index=pod.count=0;
    pod.feed=false;
    pod.message=NULL;
    DIR *dir=opendir(pod.folder);
    if(!dir){pod.message="Cannot read the Audio folder.";return;}
    struct dirent *file;
    while((file=readdir(dir)) && pod.count<POD_CAP) {
        const char *name=file->d_name;
        if(*name=='.' || strlen(name)>=sizeof pod.entries[0].title || strpbrk(name,"/\\:?") ||
           !podExtension(name))continue;
        if(select && !strcmp(select,name))pod.index=pod.count;
        strcpy(pod.entries[pod.count++].title,name);
    }
    closedir(dir);
    if(pod.count==POD_CAP)pod.message="Showing the first 200 audio files.";
}

void plzAudioLibrary(void) {
    pod.feed=false;
    pod.entries=calloc(POD_CAP,sizeof *pod.entries);
    if(!pod.entries){pod.message="Out of memory. Press B to go back.";return;}
    appConfigPath(pod.folder,sizeof pod.folder,"Audio");
    appRootMakeFolder(pod.folder);
    localFiles(NULL);
}

static void stopAudio(bool finished) {
    if(!pod.audio)return;
    audioClose(pod.audio);
    pod.audio=NULL;
    if(finished || pod.pts<=0)remove(pod.position);
    else {
        FILE *mark=fopen(pod.position,"w");
        if(mark) {
            fprintf(mark,"%lld\n",(long long)pod.pts);
            fclose(mark);
        } else pod.message="Could not save the listening position.";
    }
}
static void listenFile(void) {
    char error[128];
    const char *name=pod.entries[pod.index].title;
    snprintf(pod.path,sizeof pod.path,"%s/%s",pod.folder,name);
    pod.audio=audioOpen(pod.path,-1,error,sizeof error);
    if(!pod.audio){pod.message="Cannot play this file. Check the download or audio format.";return;}
    // Key by the exact local name and size. Keep the media folder free of sidecars.
    struct stat st;
    uint64_t key=stat(pod.path,&st)?0:(uint64_t)st.st_size;
    for(const unsigned char *p=(const unsigned char *)name;*p;++p)key=(key^*p)*1099511628211ULL;
    char id[64];
    snprintf(id,sizeof id,"listen-%016llx.txt",(unsigned long long)key);
    appConfigPath(pod.position,sizeof pod.position,id);
    pod.pts=0;
    FILE *mark=fopen(pod.position,"r");
    if(mark) {
        long long pts;
        if(fscanf(mark,"%lld",&pts)==1 && pts>0 && pts<604800000000000LL) {
            pod.pts=pts;
            audioSeek(pod.audio,pod.pts);
        }
        fclose(mark);
    }
    pod.message=NULL;
    pod.paused=false;
    audioSetPaused(pod.audio,false);
}
static void *receive(void *arg) {
    (void)arg;
    PodTransfer *t=&pod.transfer;
    if(pod.loading) {
        t->limit=POD_FEED;
        t->body=malloc(POD_FEED);
        if(t->body && podGet(t,pod.url))
            pod.count=podParse(pod.url,t->body,t->bytes,pod.entries);
        free(t->body);
        t->body=NULL;
        pod.ok=pod.count>0;
    } else {
        t->limit=POD_FILE;
        t->file=fopen(pod.temp,"wb");
        if(t->file) {
            pod.ok=podGet(t,pod.url);
            if(fclose(t->file))pod.ok=false;
            t->file=NULL;
        }
    }
    pod.done=true;
    return NULL;
}
static void startTransfer(bool feed) {
    pod.message=NULL;
    if(feed) {
        char input[2048]={0};
        if(systemKeyboardInput("Public HTTPS podcast RSS feed","",input,sizeof input,1500)!=SYSTEM_KEYBOARD_OK)return;
        if(!podUrl(NULL,input,pod.url)){pod.message="Enter a direct HTTPS RSS URL without login details.";return;}
        pod.index=pod.count=0;
    } else {
        PodEntry *e=&pod.entries[pod.index];
        strcpy(pod.url,e->url);
        char label[129];
        snprintf(label,sizeof label,"%.128s",e->title);
        for(char *p=label;*p;++p)if(strchr("<>:\"/\\|?*.",*p))*p='_';
        // Don't split a UTF-8 sequence at the filesystem boundary.
        size_t n=strlen(label);
        if(n==128) {
            while(n && ((unsigned char)label[n-1]&192)==128)--n;
            if(n && (unsigned char)label[n-1]>=192)--n;
            label[n]=0;
        }
        snprintf(pod.path,sizeof pod.path,"%s/Podcast-%llu-%s%s",pod.folder,
                 (unsigned long long)armGetSystemTick(),label,e->extension);
        snprintf(pod.temp,sizeof pod.temp,"%s.part",pod.path);
        struct stat st;
        if(!stat(pod.path,&st) || !stat(pod.temp,&st)) {
            pod.message="File already exists. Try again.";return;
        }
    }
    pod.loading=feed;
    pod.transfer.bytes=0;
    pod.ok=pod.transfer.stop=pod.done=false;
    if(netInit()) {
        if(!pthread_create(&pod.worker,NULL,receive,NULL)){pod.busy=true;return;}
        netExit();
    }
    pod.message="Network unavailable.";
}

static void joinTransfer(void) {
    pthread_join(pod.worker,NULL);
    netExit();
    pod.busy=false;
    memset(pod.url,0,sizeof pod.url);
    if(pod.loading) {
        if(!pod.ok || pod.transfer.stop)localFiles(NULL);
        else pod.feed=true;
        pod.message=pod.transfer.stop?"Cancelled.":pod.ok?"Select an episode to download and listen.":"No accessible audio in this feed.";
    } else if(!pod.ok || pod.transfer.stop || rename(pod.temp,pod.path)) {
        remove(pod.temp);
        pod.message=pod.transfer.stop?"Download cancelled.":"Cannot save. Check storage, the link and the 512 MiB limit.";
    } else {
        const char *name=strrchr(pod.path,'/')+1;
        localFiles(name);
        if(pod.count && !strcmp(pod.entries[pod.index].title,name)) {
            listenFile();
            if(!pod.audio) {
                remove(pod.path);
                localFiles(NULL);
                pod.message="Downloaded file could not be played. Check the episode format.";
            }
        }
        else pod.message="Saved to the Audio folder. Only the first 200 files are listed.";
    }
}

void plzAudioExit(void) {
    if(pod.busy){pod.transfer.stop=true;joinTransfer();}
    stopAudio(false);
    free(pod.entries);
    pod.entries=NULL;
    pod.index=pod.count=0;
}

bool plzAudioFrame(uint64_t keys) {
    fontDraw(FONT_BOLD,34,74,36,"Audio and podcasts",POD_TEXT);
    if(pod.busy) {
        if(keys&HidNpadButton_B)pod.transfer.stop=true;
        if(pod.done)joinTransfer();
        else {
            char progress[96];
            snprintf(progress,sizeof progress,"%s    %u KiB     B  Cancel",
                     pod.loading?"Reading feed":"Downloading to SD",pod.transfer.bytes/1024);
            fontDraw(FONT_REGULAR,23,74,150,progress,POD_FOCUS);
        }
        return true;
    }
    if(pod.audio) {
        int64_t heard;
        if(audioClock(pod.audio,&heard) && heard>=0)pod.pts=heard;
        if(audioReadFailed(pod.audio)) {
            stopAudio(false);pod.message="Could not read the audio.";return true;
        }
        if(audioFinished(pod.audio)){stopAudio(true);return true;}
        if(keys&HidNpadButton_B){stopAudio(false);return true;}
        if(keys&HidNpadButton_A){pod.paused=!pod.paused;audioSetPaused(pod.audio,pod.paused);}
        if(keys&(BUTTONS_LEFT|BUTTONS_RIGHT)) {
            pod.pts+=(keys&BUTTONS_LEFT)?-15000000000LL:30000000000LL;
            if(pod.pts<0)pod.pts=0;
            audioSeek(pod.audio,pod.pts);
        }
        char stamp[64];
        long long sec=pod.pts/1000000000LL;
        snprintf(stamp,sizeof stamp,"%s   %lld:%02lld:%02lld",pod.paused?"Paused":"Playing",sec/3600,sec/60%60,sec%60);
        fontDrawClipped(FONT_REGULAR,26,74,160,1100,pod.entries[pod.index].title,POD_TEXT);
        fontDraw(FONT_REGULAR,26,74,236,stamp,POD_FOCUS);
        fontDraw(FONT_REGULAR,20,74,630,"A  Pause / resume     Left  Back 15s     Right  Skip 30s     B  Save position and stop",POD_TEXT);
        return true;
    }
    if(keys&HidNpadButton_B) {
        if(pod.feed && pod.entries){localFiles(NULL);return true;}
        plzAudioExit();return false;
    }
    if(pod.entries) {
        if(keys&HidNpadButton_X){startTransfer(true);return true;}
        if(pod.count) {
            pod.index+=keys&BUTTONS_UP?-1:keys&BUTTONS_DOWN?1:keys&BUTTONS_LEFT?-8:keys&BUTTONS_RIGHT?8:0;
            if(pod.index<0)pod.index=0;
            if(pod.index>=pod.count)pod.index=pod.count-1;
            if(keys&HidNpadButton_A) {
                if(pod.feed)startTransfer(false);
                else listenFile();
                return true;
            }
            for(int i=pod.index/8*8;i<pod.count && i<pod.index/8*8+8;++i)
                fontDrawClipped(FONT_REGULAR,24,78,105+60*(i%8),1100,pod.entries[i].title,i==pod.index?POD_FOCUS:POD_TEXT);
        } else fontDrawClipped(FONT_REGULAR,23,74,162,1100,pod.folder,POD_FOCUS);
    }
    if(pod.message)fontDraw(FONT_REGULAR,19,74,597,pod.message,POD_TEXT);
    fontDraw(FONT_REGULAR,20,74,650,pod.feed?"A  Save and play     X  Another RSS feed     B  On this device":
             "A  Play     X  Open RSS feed     Left / Right  Skip eight     B  Back",POD_FOCUS);
    return true;
}
