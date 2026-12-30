// SPDX-License-Identifier: GPL-3.0-or-later
// Test the exact device output policy using a deterministic sample clock.
#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
typedef uint64_t u64;
typedef uint32_t u32;
typedef struct {bool live;} AudioOutBuffer;
typedef int Mutex;
#define BUFFER_FRAMES 2048
#define BUFFER_COUNT 6
#define WAIT_TIMEOUT_NS 10000000
#define R_SUCCEEDED(n) ((n)==0)
typedef struct {
    bool side,queued[BUFFER_COUNT];
    u64 due[BUFFER_COUNT],tail;
    AudioOutBuffer buffers[BUFFER_COUNT];
} Audio;
static const u32 g_out_rate=48000;
static u64 now;
static AudioOutBuffer *live;
static unsigned flushes;
static void mutexLock(int *m){assert(*m==0);*m=1;}
static void mutexUnlock(int *m){assert(*m==1);*m=0;}
static u64 armGetSystemTick(void){return now;}
static u64 armTicksToNs(u64 x){return x;}
static void svcSleepThread(u64 ns){now+=ns;}
static void audoutGetAudioOutPlayedSampleCount(u64 *out){*out=1200;}
static void audoutFlushAudioOutBuffers(bool *out){
    if(live)live->live=false;
    live=NULL;*out=true;++flushes;
}
static int audoutAppendAudioOutBuffer(AudioOutBuffer *b){
    assert(!live);
    live=b;live->live=true;return 0;
}
static void audoutWaitPlayFinish(AudioOutBuffer **out,u32 *count,u64 timeout){
    *out=live;*count=live!=NULL;now+=timeout;
    if(live)live->live=false;
    live=NULL;
}
static int audoutContainsAudioOutBuffer(AudioOutBuffer *b,bool *result){*result=b->live;return 0;}
#include "../switch2/pane_output.h"

static void submit(Audio *a,int i,bool virtual,unsigned sequence) {
    bool muted=false;unsigned epoch=99;
    assert(!a->queued[i]);
    assert(routeBuffer(a,i,&a->buffers[i],&muted,&epoch));
    assert(muted==virtual&&epoch==sequence);
    a->queued[i]=true;
}
int main(void) {
    Audio primary={0},pane={.side=true},failed={.side=true};
    assert(outputFrames(false)==1200);
    submit(&primary,0,false,0);
    releaseOutput(&failed);
    assert(live==primary.buffers&&!flushes);
    mutexLock(&outputLock);changeOutput(&pane);mutexUnlock(&outputLock);
    assert(!live&&flushes==1);
    reap(&primary);assert(!anyQueued(&primary));
    submit(&pane,0,false,1);
    for(int i=0;i<BUFFER_COUNT;i++)submit(&primary,i,true,1);
    assert(live==pane.buffers&&primary.due[5]==primary.due[0]+5*BUFFER_FRAMES);
    reap(&primary);assert(primary.queued[0]);
    now+=50000000;reap(&primary);assert(!primary.queued[0]&&primary.queued[1]);
    flushOutput(&primary);releaseOutput(&failed);
    assert(!anyQueued(&primary)&&live==pane.buffers&&flushes==1);
    submit(&primary,1,true,1);
    releaseOutput(&pane);
    assert(!selectedPane&&!live&&flushes==2);
    reap(&primary);
    assert(!anyQueued(&primary));
    submit(&primary,0,false,2);
    assert(live==primary.buffers);
    releaseOutput(&primary);
    assert(!live&&flushes==3&&!outputLock);
    puts("Pane audio ownership, bounded muted queue, seek isolation and recovery passed");
}
