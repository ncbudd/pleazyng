// SPDX-License-Identifier: GPL-3.0-or-later
// Included in audio.c after Audio is defined. Exactly one stream writes to
// audout. A muted main stream keeps decoding against a bounded virtual queue,
// so progress, seek, rebuffer and track changes keep their own timeline.
static Mutex outputLock;
static Audio *selectedPane;
static unsigned outputEpoch;

static bool ownsOutput(const Audio *a) {
    return selectedPane ? a==selectedPane : !a->side;
}

static u64 outputFrames(bool silent) {
    if(silent) {
        u64 now=armTicksToNs(armGetSystemTick());
        return (now/1000000000)*g_out_rate+(now%1000000000)*g_out_rate/1000000000;
    }
    u64 count=0;
    audoutGetAudioOutPlayedSampleCount(&count);
    return count;
}

static void changeOutput(Audio *a) {
    // Caller holds outputLock. Never free a stream until its writer has exited.
    bool flushed=false;
    audoutFlushAudioOutBuffers(&flushed);
    selectedPane=a;
    ++outputEpoch;
}

static bool routeBuffer(Audio *a,int i,AudioOutBuffer *b,bool *silent,unsigned *epoch) {
    mutexLock(&outputLock);
    *silent=!ownsOutput(a);
    *epoch=outputEpoch;
    bool ok=true;
    if(*silent) {
        u64 now=outputFrames(true);
        if(a->tail<now)a->tail=now;
        a->due[i]=a->tail+=BUFFER_FRAMES;
    } else {
        a->due[i]=a->tail=0;
        ok=R_SUCCEEDED(audoutAppendAudioOutBuffer(b));
    }
    mutexUnlock(&outputLock);
    return ok;
}

static void reap(Audio *a) {
    mutexLock(&outputLock);
    bool muted=!ownsOutput(a);
    if(!muted) {
        AudioOutBuffer *released=NULL;
        u32 count=0;
        audoutWaitPlayFinish(&released,&count,WAIT_TIMEOUT_NS);
    }
    u64 now=outputFrames(true);
    for(int i=0;i<BUFFER_COUNT;i++)if(a->queued[i]) {
        if(a->due[i]) {
            if(!muted||now>=a->due[i])a->queued[i]=false;
        } else {
            bool contains=true;
            if(R_SUCCEEDED(audoutContainsAudioOutBuffer(&a->buffers[i],&contains))&&!contains)
                a->queued[i]=false;
        }
    }
    mutexUnlock(&outputLock);
    if(muted)svcSleepThread(WAIT_TIMEOUT_NS);
}

static bool anyQueued(const Audio *a) {
    for(int i=0;i<BUFFER_COUNT;i++)if(a->queued[i])return true;
    return false;
}

static void flushOutput(Audio *a) {
    mutexLock(&outputLock);
    if(ownsOutput(a)) {
        bool flushed=false;
        audoutFlushAudioOutBuffers(&flushed);
    }
    mutexUnlock(&outputLock);
    a->tail=0;
    for(int i=0;i<BUFFER_COUNT;i++){a->queued[i]=false;a->due[i]=0;}
}

static void releaseOutput(Audio *a) {
    mutexLock(&outputLock);
    if(selectedPane==a)changeOutput(NULL);
    else if(ownsOutput(a)) {
        bool flushed=false;
        audoutFlushAudioOutBuffers(&flushed);
    }
    mutexUnlock(&outputLock);
}
