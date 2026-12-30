// SPDX-License-Identifier: GPL-3.0-or-later
#include "app.h"
#include "audio.h"
#include "approot.h"
#include "buttons.h"
#include "font.h"
#include "video.h"
#include "player.h"
#include "keyboard_system.h"
#include "image_config.h"
#include "stb_image.h"
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/stat.h>
#define PLZ_INFLATE stbi_zlib_decode_noheader_buffer
#include "novel.h"
#include "extras.h"
#include "pane_audio.h"
#include "video_budget.h"

#define PAPER GFX_RGB(233,238,244)
#define MINT GFX_RGB(107,230,199)
#define NIGHT GFX_RGB(12,17,23)
#define DIM GFX_RGB(158,170,188)
static struct {
    enum { CLOSED, SHELF, READING, GAMES, RECORDING, PODCASTS } view;
    char (*titles)[256],folder[640],mark[640],notice[100];
    int count,index,width,height;
    PlzBook *book;
    uint8_t *raw,*part;
    uint32_t *image;
    unsigned leaf,large,rtl;
    size_t at,next;
} library;

static void releasePart(void) {
    if(library.image) {gfxImageChanged(library.image);stbi_image_free(library.image);}
    library.image=NULL;
    free(library.part);library.part=NULL;
}
static void remember(void) {
    if(library.view!=READING || !library.part)return;
    FILE *f=fopen(library.mark,"w");
    if(f) {
        fprintf(f,"%u %zu %u %u\n",library.leaf,library.at,library.large,library.rtl);
        fclose(f);
    }
}
static void closeBook(void) {
    remember();releasePart();
    free(library.raw);free(library.book);
    library.book=NULL;library.raw=NULL;library.view=SHELF;
}
static int titleOrder(const void *a,const void *b){return strcasecmp((const char*)a,(const char*)b);}
void plzShelf(void) {
    appConfigPath(library.folder,sizeof library.folder,"Books");
    appRootMakeFolder(library.folder);
    library.view=SHELF;library.count=library.index=0;library.notice[0]=0;
    library.titles=calloc(1024,sizeof *library.titles);
    DIR *dir=opendir(library.folder);
    if(!dir||!library.titles) {
        if(dir)closedir(dir);
        strcpy(library.notice,"Cannot open the Books folder.");return;
    }
    struct dirent *entry;
    while(library.count<1024 && (entry=readdir(dir))) {
        const char *s=entry->d_name;
        if(*s!='.'&&strlen(s)<256&&(plz_extension(s,".epub")||plz_extension(s,".cbz")||plz_extension(s,".txt")))
            strcpy(library.titles[library.count++],s);
    }
    closedir(dir);
    qsort(library.titles,library.count,sizeof *library.titles,titleOrder);
}
static int loadPart(unsigned n) {
    PlzBook *book=library.book;
    if(n>=book->count)return 0;
    uint8_t *part=plz_unzip(book,book->leaf+n);
    if(!part)return 0;
    uint32_t *img=NULL;
    int w=0,h=0,c;
    if(book->comic) {
        int len=(int)book->leaf[n].length;
        if(!stbi_info_from_memory(part,len,&w,&h,&c)||w<1||h<1||(int64_t)w*h>16000000 ||
            !(img=(uint32_t*)stbi_load_from_memory(part,len,&w,&h,&c,4))){free(part);return 0;}
    } else if(!book->plain)plz_readable((char*)part);
    releasePart();
    library.image=img;library.width=w;library.height=h;
    library.leaf=n;library.at=library.next=0;library.part=part;
    return 1;
}
static void openBook(void) {
    char path[900];
    const char *name=library.titles[library.index];
    snprintf(path,sizeof path,"%s/%s",library.folder,name);
    FILE *f=fopen(path,"rb");
    int ok=0;
    if(f) {
        fseek(f,0,SEEK_END);long size=ftell(f);rewind(f);
        if(size>0 && size<=PLZ_BOOK_CAP && (library.raw=malloc(size)) &&
           fread(library.raw,1,size,f)==(size_t)size && (library.book=malloc(sizeof(PlzBook))) &&
           plz_book_open(library.book,name,library.raw,size)) {
            char mark[56];snprintf(mark,sizeof mark,"book-%016llx.txt",(unsigned long long)plz_book_id(library.raw,size));
            appConfigPath(library.mark,sizeof library.mark,mark);
            FILE *saved=fopen(library.mark,"r");
            unsigned leaf=0,large=0,rtl=0;
            size_t at=0;
            if(saved) {
                if(fscanf(saved,"%u %zu %u %u",&leaf,&at,&large,&rtl)!=4){at=0;leaf=0;}
                fclose(saved);
            }
            library.large=!!large;library.rtl=!!rtl;
            ok=loadPart(leaf)||loadPart(0);
            if(ok && !library.image && at<strlen((char*)library.part))library.at=at;
        }
        fclose(f);
    }
    if(!ok){closeBook();strcpy(library.notice,"Unsupported, corrupt or oversized book.");}
    else {library.view=READING;library.notice[0]=0;}
}
static size_t drawTextPage(size_t at,int draw) {
    const char *text=(char*)library.part;
    unsigned font=library.large?28:22,rows=library.large?15:19;
    for(unsigned r=0;r<rows && text[at];++r) {
        size_t len=plz_line(text+at,library.large?65:84);
        char line[400];
        if(draw) {
            size_t n=len<sizeof line-1?len:sizeof line-1;
            memcpy(line,text+at,n);line[n]=0;
            line[strcspn(line,"\r\n")]=0;
            fontDrawClipped(FONT_REGULAR,font,84,65+r*(font+9),1112,line,PAPER);
        }
        at+=len;
    }
    return at;
}
static void turnPage(int direction,int chapter) {
    if(!library.image && !chapter && direction>0 && library.part[library.next])
        library.at=library.next;
    else if(direction<0 && !chapter && !library.image && (library.at || library.leaf)) {
        size_t target=library.at;
        if(!target) {
            if(!loadPart(library.leaf-1))return;
            target=strlen((char*)library.part);
        }
        size_t pos=0,next;
        while((next=drawTextPage(pos,0))<target && next>pos)pos=next;
        library.at=pos;
    } else if(!loadPart(library.leaf+direction))return;
    remember();
}
void plzPodcasts(void){library.view=PODCASTS;plzAudioLibrary();}
void plzRecord(void){library.view=RECORDING;plzInitRecorder();}
void plzGames(void){library.view=GAMES;library.index=0;library.notice[0]=0;}
bool plzOverlay(uint64_t keys,uint64_t held,PadState *pad) {
    if(library.view==CLOSED)return false;
    gfxClear(NIGHT);
    if(library.view==PODCASTS) {
        if(!plzAudioFrame(keys))library.view=CLOSED;
        return true;
    }
    if(library.view==RECORDING) {
        if(!plzRecorder(keys))library.view=CLOSED;
        return true;
    }
    if(library.view==GAMES) {
        if(!plzGameFrame(keys,held,pad))library.view=CLOSED;
        return true;
    }
    if(keys&HidNpadButton_B) {
        if(library.view==READING)closeBook();
        else {free(library.titles);library.titles=NULL;library.view=CLOSED;}
        return true;
    }
    if(library.view==SHELF) {
        fontDraw(FONT_BOLD,34,74,36,"Reading room",PAPER);
        if(library.count) {
            int delta=keys&BUTTONS_UP?-1:keys&BUTTONS_DOWN?1:keys&BUTTONS_LEFT?-8:keys&BUTTONS_RIGHT?8:0;
            library.index+=delta;
            if(library.index<0)library.index=0;
            if(library.index>=library.count)library.index=library.count-1;
            for(int row=0;row<8;row++) {
                int i=library.index/8*8+row,y=106+row*63;
                if(i>=library.count)break;
                if(i==library.index)gfxFillRoundRect(64,y,1152,57,12,GFX_RGB(24,66,65));
                fontDrawClipped(FONT_REGULAR,24,86,y+12,1090,library.titles[i],i==library.index?MINT:PAPER);
            }
            if(keys&HidNpadButton_A)openBook();
        } else {
            fontDraw(FONT_REGULAR,24,74,148,"Copy EPUB, CBZ or UTF-8 text files to",PAPER);
            fontDrawClipped(FONT_REGULAR,21,74,195,1110,library.folder,MINT);
        }
        fontDraw(FONT_REGULAR,19,74,652,library.notice[0]?library.notice:"A  Read     Left / Right  Skip eight     B  Back",DIM);
    } else {
        if(keys&HidNpadButton_X)library.large^=1;
        if(keys&HidNpadButton_Y)library.rtl^=1;
        if(keys&(HidNpadButton_L|HidNpadButton_R))turnPage(keys&HidNpadButton_L?-1:1,1);
        else if(keys&(BUTTONS_LEFT|BUTTONS_RIGHT|HidNpadButton_A))
            turnPage(keys&HidNpadButton_A?1:((keys&BUTTONS_LEFT)?-1:1)*(library.rtl?-1:1),0);
        if(library.image) {
            float s=1920.f/library.width;
            if(s*library.height>960)s=960.f/library.height;
            float w=s*library.width,h=s*library.height;
            gfxDrawImageScaledFb((1920-w)/2,(960-h)/2,w,h,library.width,library.height,library.image);
        } else library.next=drawTextPage(library.at,1);
        char hint[240];
        snprintf(hint,sizeof hint,"%u / %u     Left / Right  Turn     L / R  Chapter     X  Type size     Y  %s     B  Save and close",
                 library.leaf+1,library.book->count,library.rtl?"RTL":"LTR");
        fontDraw(FONT_REGULAR,19,74,664,hint,MINT);
    }
    return true;
}

// The foreground player owns sound, subtitle state, progress and server recovery.
// One sound stream at a time. The main player retains its timeline and
// provider session even when an independent pane is audible.
static struct {Video *v;uint64_t clock,last;bool started;char path[1024];} panes[3];
static int focus=-1,audible=-1;
static Audio *paneAudio;
static uint64_t audioStart;
static PlzVideoBudget videoBudget = {0, PLZ_VIDEO_BUDGET};
int plz_video_reserve(uint64_t bytes) {
    uint64_t used = __atomic_load_n(&videoBudget.used, __ATOMIC_RELAXED);
    for (;;) {
        if (bytes > videoBudget.limit - used) return 0;
        if (__atomic_compare_exchange_n(&videoBudget.used, &used, used + bytes, 0,
                                        __ATOMIC_RELAXED, __ATOMIC_RELAXED)) return 1;
    }
}
void plz_video_release(uint64_t bytes) {
    __atomic_sub_fetch(&videoBudget.used, bytes, __ATOMIC_RELAXED);
}
uint64_t plz_video_estimate_shared(int w, int h, int pane) {
    return plz_video_estimate(w, h, pane);
}
static void mainAudio(void) {
    if(paneAudio)audioClose(paneAudio);
    paneAudio=NULL;audible=-1;
}
#include "grid_stats.h"
void plzReportPanes(Player *player) {
    if(!player||(!panes[0].v&&!panes[1].v&&!panes[2].v))return;
    char path[1024];
    appConfigPath(path,sizeof path,"last-grid.json");
    FILE *out=fopen(path,"w");
    if(!out)return;
    plzWriteGrid(out,audible,player,plzSoak.session);
    fclose(out);
}
PlzSoak plzSoak;
void plzMeasure(Player *p,uint64_t now,unsigned seeks,bool converted,bool neural) {
    PlzSample sample={0};
    sample.at=(int64_t)(now/1000000);
    bool grid=panes[0].v||panes[1].v||panes[2].v;
    if(!p||converted||playerPaused(p)||focus>=0)goto record;
    if(grid&&(!panes[0].started||!panes[1].started||!panes[2].started))goto record;
    if(plzSoak.prev.kind && sample.at-plzSoak.prev.at<5000)return;
    int w,h;double aspect;
    playerSize(p,&w,&h,&aspect);
    if(!plz_uhd(w,h))goto record;
    VideoStats s=playerStats(p);
    sample.frames[0]=s.shown;sample.fel=s.fel;sample.midpoints=s.midpoints;
    sample.position[0]=playerPosition(p)/1000000;
    sample.faults=s.dropped+s.budget_misses+seeks+playerRebuffers(p);
    if(grid) {
        for(int i=0;i<3;i++) {
            videoSize(panes[i].v,&w,&h,&aspect);
            if(!plz_uhd(w,h))goto record;
            VideoStats tile=videoStats(panes[i].v);
            sample.frames[i+1]=tile.shown;
            sample.position[i+1]=(int64_t)(panes[i].clock/1000000);
            sample.faults+=tile.dropped+tile.budget_misses;
        }
        sample.kind=PLZ_GRID;
    } else if(s.fel)sample.kind=PLZ_FEL;
    else if(neural&&s.midpoints)sample.kind=PLZ_NEURAL;
record:
    plz_observe(&plzSoak,&sample);
}
static const char *paneNote;
static uint64_t noteUntil;
static void closePane(int i) {
    if(i==audible)mainAudio();
    if(panes[i].v)videoClose(panes[i].v);
    memset(&panes[i],0,sizeof panes[i]);focus=-1;
}
static bool pendingZL;
void plzResetChord(void){pendingZL=false;}
void plzClosePanes(void){pendingZL=false;for(int i=0;i<3;++i)closePane(i);}
void plzExit(void) {
    plzClosePanes();plzEndGame();plzFinishRecording();plzAudioExit();
    if(library.view==READING)closeBook();
    free(library.titles);library.titles=NULL;
}
static bool plzPaneInput(Player *player,uint64_t down,uint64_t held,uint64_t now) {
    if(!(held&HidNpadButton_ZL))return false;
    if(down&HidNpadButton_ZR) {
        int i=0;
        while(i<3&&panes[i].v)i++;
        if(i==3){paneNote="Four panes open. Hold ZL and press B to remove one.";noteUntil=now+4000000000ULL;return true;}
        char path[1024],err[160];
        if(systemKeyboardInput("Direct stream URL or SD video path","",path,sizeof path,768)==SYSTEM_KEYBOARD_OK &&
           (!strncmp(path,"https://",8)||!strncmp(path,"http://",7)||!strncmp(path,"sdmc:/",6))) {
            panes[i].v=videoOpenPane(path,err,sizeof err);
            if(panes[i].v)snprintf(panes[i].path,sizeof panes[i].path,"%s",path);
            if(!panes[i].v){paneNote="Cannot open pane. Check the source and decoder budget.";noteUntil=now+6000000000ULL;}
        }
        focus=-1;
        return true;
    }
    if(down&HidNpadButton_A) {
        int next=audible;
        if(focus>=0)next=focus==audible?-1:focus;
        else do {next=next==2?-1:next+1;}while(next>=0&&!panes[next].v);
        mainAudio();
        if(next>=0) {
            int64_t at=videoDuration(panes[next].v)>0?(int64_t)panes[next].clock:0;
            paneAudio=audioOpenPane(panes[next].path,at,playerVolume(player),playerPaused(player));
            if(paneAudio){audible=next;audioStart=now;}
            else {paneNote="No playable audio in this pane. Main sound restored.";noteUntil=now+4000000000ULL;}
        }
        return true;
    }
    if(down&HidNpadButton_B) {
        int i=focus>=0?focus:2;
        while(i>=0&&!panes[i].v)i--;
        if(i>=0)closePane(i);
        return true;
    }
    if(down&HidNpadButton_X) {
        do {focus=focus==2?-1:focus+1;}while(focus>=0&&!panes[focus].v);
        return true;
    }
    return false;
}
// ZL alone rewinds. Wait for release to distinguish it from a grid chord.
uint64_t plzPaneButtons(Player *player,uint64_t pressed,uint64_t down,uint64_t held,uint64_t now) {
    if(down&HidNpadButton_ZL)pendingZL=true;
    if(plzPaneInput(player,down,held,now)){pendingZL=false;return 0;}
    if(held&HidNpadButton_ZL)return pressed&~(uint64_t)HidNpadButton_ZL;
    if(pendingZL){pendingZL=false;pressed|=HidNpadButton_ZL;}
    return pressed;
}
static void fit(const GfxVideoFrame *f,int i,int solo,double aspect) {
    if(!f || aspect<=0)return;
    float w=solo?1920:960,h=solo?1080:540;
    float x=solo?0:(i%2)*960,y=solo?0:(i/2)*540;
    float fw=w,fh=w/aspect;
    if(fh>h){fh=h;fw=h*aspect;}
    gfxDrawVideo(f,x+(w-fw)/2,y+(h-fh)/2,fw,fh);
}
bool plzGrid(Player *player,const GfxVideoFrame *primary,uint64_t now) {
    if(!panes[0].v&&!panes[1].v&&!panes[2].v) {
        if(now<noteUntil)fontDraw(FONT_REGULAR,21,64,640,paneNote,MINT);
        return false;
    }
    int w,h;double aspect;
    playerSize(player,&w,&h,&aspect);
    if(focus<0)fit(primary,0,0,aspect);
    for(int i=0;i<3;++i)if(panes[i].v) {
        Video *v=panes[i].v;
        int64_t stamp;
        if(!panes[i].started && videoNextPts(v,&stamp)) {
            panes[i].clock=stamp>0?(uint64_t)stamp:0;panes[i].started=true;panes[i].last=now;
        }
        if(!playerPaused(player)&&panes[i].started)panes[i].clock+=now-panes[i].last;
        panes[i].last=now;
        if(i==audible&&paneAudio) {
            bool paused=playerPaused(player);
            audioSetPaused(paneAudio,paused);
            audioSetVolume(paneAudio,playerVolume(player));
            int64_t heard;
            if(paused)audioStart=now;
            if(audioFinished(paneAudio)||audioReadFailed(paneAudio)) {
                mainAudio();
                paneNote="Pane audio ended. Main sound restored.";noteUntil=now+4000000000ULL;
            } else if(!paused&&audioClock(paneAudio,&heard)&&heard>=0) {
                uint64_t syncedClock=panes[i].clock,syncedStart=audioStart;
                int sync=plz_pane_audio_sync(heard,panes[i].clock,now,audioStart,&syncedClock,&syncedStart);
                if(sync>0){panes[i].clock=syncedClock;audioStart=syncedStart;}
                else if(sync<0) {
                    mainAudio();
                    paneNote="Pane audio could not sync. Main sound restored.";noteUntil=now+4000000000ULL;
                }
            }
            if(paneAudio&&!paused&&now>audioStart+PLZ_AUDIO_SYNC_TIMEOUT_NS) {
                mainAudio();
                paneNote="Pane audio could not sync. Main sound restored.";noteUntil=now+4000000000ULL;
            }
        }
        const GfxVideoFrame *f=videoFrameAt(v,panes[i].clock);
        videoSize(v,&w,&h,&aspect);
        if(focus<0||focus==i)fit(f,i+1,focus==i,aspect);
        if(videoFinished(v,NULL,0))closePane(i);
    }
    gfxBlendRect(0,666,1280,54,NIGHT,210);
    char controls[160];
    snprintf(controls,sizeof controls,"ZL + ZR  Add     ZL + X  Enlarge / Grid     ZL + B  Remove     ZL + A  Audio  (pane %d)",audible+2);
    fontDraw(FONT_REGULAR,18,52,680,now<noteUntil?paneNote:controls,PAPER);
    return true;
}
