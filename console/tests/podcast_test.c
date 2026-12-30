// SPDX-License-Identifier: GPL-3.0-or-later
// Host adapters replace only the Switch UI and audio sink. Exercise the
// production parser, worker, TLS requests, SD lifecycle and player controls.
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <curl/curl.h>
#include <time.h>
#include "audio.h"

enum { HidNpadButton_A=1,HidNpadButton_B=2,HidNpadButton_X=4,BUTTONS_LEFT=8,
       BUTTONS_RIGHT=16,BUTTONS_UP=32,BUTTONS_DOWN=64,SYSTEM_KEYBOARD_OK=0 };
#define fontDraw(...) ((void)0)
#define fontDrawClipped(...) ((void)0)
#define armGetSystemTick() 123456
static const char *feedAddress;
static int systemKeyboardInput(const char *title,const char *old,char *out,size_t n,size_t max) {
    (void)title;(void)old;(void)max;
    snprintf(out,n,"%s",feedAddress);return 0;
}
static void appConfigPath(char *path,size_t n,const char *name){snprintf(path,n,"./%s",name);}
#define appRootMakeFolder(folder) ((void)0)
static bool netInit(void){return true;}
static void netExit(void){}
struct Audio { int64_t pts; bool paused,closed; };
static Audio sink;
Audio *audioOpen(const char *path,int track,char *error,size_t cap) {
    (void)track;(void)error;(void)cap;
    FILE *f=fopen(path,"rb");
    assert(f);
    char bytes[6]={0};
    size_t len=fread(bytes,1,5,f);
    fclose(f);
    sink=(Audio){0};
    return len==5 && !strcmp(bytes,"ID3ok")?&sink:NULL;
}
void audioClose(Audio *a){a->closed=true;}
void audioSetPaused(Audio *a,bool value){a->paused=value;}
void audioSeek(Audio *a,int64_t at){a->pts=at;}
bool audioClock(Audio *a,int64_t *at){*at=a->pts;return true;}
bool audioReadFailed(Audio *a){(void)a;return false;}
bool audioFinished(Audio *a){(void)a;return false;}

#include "podcast.c"

static void finish(void) {
    assert(pod.busy);
    for(int i=0;pod.busy && i<5000;++i) {
        nanosleep(&(struct timespec){0,1000000},NULL);
        plzAudioFrame(0);
    }
    assert(!pod.busy);
}
int main(int argc,char **argv) {
    assert(argc==2 && curl_global_init(CURL_GLOBAL_DEFAULT)==CURLE_OK);
    feedAddress=argv[1];
    char url[2048];
    assert(!podUrl(NULL,"http://a/x",url));
    assert(!podUrl(NULL,"https://secret@a/x",url));
    assert(!podUrl(feedAddress,"file:///device",url));
    assert(!podUrl(feedAddress,"//host/a",url));
    assert(!podUrl(feedAddress,"../a#token",url));
    assert(!podUrl(feedAddress,"https://host/audio\n",url));
    assert(podUrl(feedAddress,"../a.m4a",url) && strstr(url,"/a.m4a"));
    assert(!strcmp(podExtension("test.M4B?t=1"),".m4b"));
    assert(podExtension("test.exe?track=x.mp3")==NULL);
    const char atom[]="<feed xmlns='http://www.w3.org/2005/Atom'><entry><title>A &amp; B</title>"
        "<link href='index.mp3'/><link rel='alternate' href='ignore.mp3'/>"
        "<link rel='enclosure' type='audio/mpeg' href='../episode.mp3'/></entry>"
        "<entry><link rel='enclosure' href='http://host/wrong.mp3'/></entry></feed>";
    PodEntry entries[2]={0};
    assert(podParse(feedAddress,atom,strlen(atom),entries)==1);
    assert(!strcmp(entries[0].title,"A & B") && strstr(entries[0].url,"/episode.mp3"));
    PodTransfer t={.limit=4,.body=url};
    assert(podWrite("123",1,3,&t)==3 && podWrite("45",1,2,&t)==0 && t.bytes==3);
    assert(podWrite("123",SIZE_MAX,2,&t)==0);
    plzAudioLibrary();
    assert(!pod.count);
    plzAudioFrame(HidNpadButton_X);
    finish();
    assert(pod.feed && pod.count==4);
    assert(!strcmp(pod.entries[0].title,"A & B"));
    assert(!strcmp(pod.entries[1].title,"Broken"));
    struct stat st;
    for(int i=1;i<4;++i) {
        pod.index=i;
        plzAudioFrame(HidNpadButton_A);
        if(i==3)plzAudioFrame(HidNpadButton_B);
        finish();
        assert(!pod.audio && stat(pod.temp,&st) && stat(pod.path,&st));
    }
    pod.index=0;
    plzAudioFrame(HidNpadButton_A);
    finish();
    assert(pod.audio && !pod.feed && pod.count==1 && !sink.paused);
    plzAudioFrame(HidNpadButton_A);
    assert(sink.paused);
    plzAudioFrame(BUTTONS_RIGHT);
    plzAudioFrame(BUTTONS_LEFT);
    assert(sink.pts==15000000000LL);
    plzAudioFrame(HidNpadButton_B);
    assert(sink.closed && !plzAudioFrame(HidNpadButton_B));
    plzAudioLibrary();
    plzAudioFrame(HidNpadButton_A);
    assert(pod.audio && !sink.paused && sink.pts==15000000000LL);
    plzAudioExit();
    curl_global_cleanup();
    puts("Switch 2 RSS, Atom, TLS, SD download, cancellation, playback and resume passed");
}
