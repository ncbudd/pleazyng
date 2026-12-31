"""Apply the pane-specific playback adaptations to the pinned KaiVideo sources."""
from pathlib import Path
from shutil import copy


def prepare_panes(src, edit):
    # Distinguish a playback pane from the low-thread thumbnail reader.
    edit("video.h", "Video *videoOpenLimited(", """Video *videoOpenPane(const char *path, char *error, size_t error_size);
Video *videoOpenLimited(""")
    edit("video.c", "struct Video {", "struct Video {\n    bool pane;")
    edit("video.c", "    v->max_threads = max_threads;", """    v->pane = max_threads < 0;
    if (v->pane) max_threads = 2;
    v->max_threads = max_threads;""")
    edit("video.c", "Video *videoOpen(const char *path,", """Video *videoOpenPane(const char *path, char *error, size_t error_size)
{
    return videoOpenLimited(path, -1, error, error_size);
}

Video *videoOpen(const char *path,""")
    edit("video.c", "g_fel_auto && !max_threads", "g_fel_auto && (!max_threads || v->pane)")
    edit("video.c", "!v->tried && !v->max_threads", "!v->tried && (!v->max_threads || v->pane)")

    copy(Path(__file__).with_name("pane_output.h"), src)
    copy(Path(__file__).with_name("grid_stats.h"), src)
    copy(Path(__file__).with_name("measure.h"), src)
    copy(Path(__file__).with_name("pane_audio.h"), src)
    copy(Path(__file__).with_name("video_budget.h"), src)
    edit("video.c", '#include "fel_policy.h"', '#include "fel_policy.h"\n#include "video_budget.h"')
    edit("video.c", "    VideoStats stats;", "    uint64_t budget;\n    VideoStats stats;")
    edit("video.c", "    if (!openDecoder(v, st, error, error_size)) {", """    v->budget = plz_video_estimate_shared(v->width, v->height, v->pane);
    if (v->budget && !plz_video_reserve(v->budget)) {
        snprintf(error, error_size, "%s", T("Decoder memory budget reached. Close a pane or choose a smaller source."));
        videoClose(v);
        return NULL;
    }
    if (!openDecoder(v, st, error, error_size)) {""")
    edit("video.c", """void videoClose(Video *v)
{
    if (!v)
        return;""", """void videoClose(Video *v)
{
    if (!v)
        return;
    if (v->budget) { plz_video_release(v->budget); v->budget = 0; }""")
    edit("audio.h", "void audioClose(Audio *a);", """void audioClose(Audio *a);
Audio *audioOpenPane(const char *path, int64_t position, int volume, bool paused);""")
    edit("audio.c", "    bool queued[BUFFER_COUNT];", """    bool queued[BUFFER_COUNT];
    bool side, virtual_clock;
    u64 due[BUFFER_COUNT], tail;
    unsigned epoch;""")
    audio = (src / "audio.c").read_text()
    old = audio[audio.index("static u64 played(void)"):audio.index("// --- Decoding ---")]
    edit("audio.c", old, "")
    edit("audio.c", "bool audioSystemInit(void)", '#include "pane_output.h"\n\nbool audioSystemInit(void)')
    edit("audio.c", "    if (R_FAILED(audoutInitialize()))", """    mutexInit(&outputLock);
    if (R_FAILED(audoutInitialize()))""")
    edit("audio.c", "    if (R_FAILED(audoutAppendAudioOutBuffer(b)))", """    bool muted;
    unsigned epoch;
    if (!routeBuffer(a,i,b,&muted,&epoch))""")
    edit("audio.c", "    if (!a->clock_valid && !a->seek_pending)", """    if (a->epoch!=epoch) {
        a->clock_valid=false;
        a->epoch=epoch;
    }
    if (!a->clock_valid && !a->seek_pending)""")
    edit("audio.c", "a->base_played = played();", """a->virtual_clock = muted;
        a->base_played = outputFrames(muted);""")
    edit("audio.c", "a->clock_valid ? played() - a->base_played : 0;", """a->clock_valid ? outputFrames(a->virtual_clock) : 0;
    heard = heard > a->base_played ? heard - a->base_played : 0;""")
    edit("audio.c", "Audio *audioOpen(const char *path, int track,", "static Audio *openStream(bool side, const char *path, int track,")
    edit("audio.c", "    mutexInit(&a->lock);", "    a->side=side;\n    mutexInit(&a->lock);")
    edit("audio.c", "    if (g_ready)\n        flushOutput(a);", "    if (g_ready)\n        releaseOutput(a);")
    edit("audio.c", "void audioClose(Audio *a)", """Audio *audioOpen(const char *path, int track, char *error, size_t error_size)
{
    return openStream(false,path,track,error,error_size);
}

Audio *audioOpenPane(const char *path, int64_t position, int volume, bool paused)
{
    char error[160];
    Audio *a=openStream(true,path,-1,error,sizeof error);
    if(!a)return NULL;
    audioSetVolume(a,volume);
    if(position>0)audioSeek(a,position);
    mutexLock(&outputLock);
    changeOutput(a);
    mutexUnlock(&outputLock);
    audioSetPaused(a,paused);
    return a;
}

void audioClose(Audio *a)""")
