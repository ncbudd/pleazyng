// Compiled with functions from the pinned, patched TV sources. The test
// controls device time and steps the Tizen writer at a condition wait.
#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define MPMIN(a, b) ((a) < (b) ? (a) : (b))
#define MPMAX(a, b) ((a) > (b) ? (a) : (b))
#define MP_TIME_MS_TO_NS(ms) ((int64_t)(ms) * 1000000)
#define MP_TIME_NS_TO_S(ns) ((ns) * 1e-9)
static int64_t now = MP_TIME_MS_TO_NS(1000);
static int64_t mp_time_ns(void) { return now; }
typedef bool mp_mutex;
static void mp_mutex_lock(mp_mutex *lock) { assert(!*lock); *lock = true; }
static void mp_mutex_unlock(mp_mutex *lock) { assert(*lock); *lock = false; }

#ifdef TEST_WEBOS
#include "pcm.inc"
#endif

struct mp_pcm_state { double delay; };
struct buffer_state {
    mp_mutex lock;
    bool playing, paused, streaming, hw_paused, recover_pause;
    int64_t end_time_ns, queued_time_ns;
    struct mp_pcm_state prepause_state;
#ifdef TEST_WEBOS
    struct pause_pcm history;
    int queue, *pending;
#endif
};
struct ao;
struct driver {
    bool write;
    bool (*set_pause)(struct ao *, bool);
    void (*reset)(struct ao *);
    void (*start)(struct ao *);
};
struct ao {
    struct driver *driver;
    struct buffer_state *buffer_state;
    bool stream_silence, untimed;
    int samplerate, sstride;
    void *priv;
    double delay;
    void (*wakeup_cb)(void *);
    void *wakeup_ctx;
};

#define ao_is_playing(ao) ((ao)->buffer_state->playing)
#define ao_drain(ao) assert(false)
#define ao_wakeup(ao) ((void)0)
#define get_dev_state(ao, state) ((state)->delay = (ao)->delay)
#include "pause.inc"

#ifdef TEST_WEBOS
#define mp_async_queue_get_samples(q) (q)
#define mp_aframe_get_size(p) (*(p))
#include "delay.inc"
static bool pause_only(struct ao *ao, bool paused) { (void)ao; return paused; }
static void reset(struct ao *ao) { ao->delay = 0; }

int main(void)
{
    struct driver driver = {.write = true, .set_pause = pause_only, .reset = reset};
    unsigned char data[6], samples[] = {1, 2, 3, 4, 5, 6, 7, 8}, result[4];
    struct buffer_state state = {
        .playing = true, .streaming = true,
        .history = {.capacity = 6, .planes = 1, .stride = 1, .data = data},
    };
    struct ao ao = {.driver = &driver, .buffer_state = &state,
                    .samplerate = 48000, .delay = 4.0 / 48000};
    struct pause_pcm *r = &state.history;
    pause_pcm_copy(r, (void *[]){samples}, 6, true);
    pause_pcm_copy(r, (void *[]){samples + 6}, 2, true);
    ao_set_paused(&ao, true, false);
    assert(state.hw_paused);
    ao_set_paused(&ao, false, false);
    assert(!state.streaming && state.recover_pause && ao.delay == 0);
    assert(fabs(ao_get_delay(&ao) - 4.0 / 48000) < 1e-9 && !r->remaining);
    pause_pcm_recover(r, state.prepause_state.delay, ao.samplerate);
    assert(r->remaining == 4);
    pause_pcm_copy(r, (void *[]){result}, 4, false);
    assert(!memcmp(result, samples + 4, 4));
    puts("PASS webOS rejected device resume, delay and PCM replay across wrap");
}
#else
typedef int audio_out_h, sound_stream_info_h, mp_thread, mp_cond;
#define MP_TIME_S_TO_NS(s) ((int64_t)((s) * 1e9))
#define MPCLAMP(x, lo, hi) MPMIN(MPMAX(x, lo), hi)
#define MP_THREAD_VOID void
#define MP_THREAD_RETURN() return
#define mp_thread_set_name(name) ((void)0)
#define mp_cond_wait(cond, lock) assert(false)
#define mp_cond_broadcast(cond) ((void)0)
#define mp_cond_timedwait(cond, lock, ns) (now += (ns))
#define MP_WARN(...) ((void)0)
#define MP_ERR(...) ((void)0)
#define AUDIO_IO_ERROR_NONE 0
#define audio_out_pause(out) 0
static bool reject, stalled;
static int reads, writes, reloads;
static int audio_out_resume(int out)
{
    (void)out;
    now += MP_TIME_MS_TO_NS(85);
    return reject ? -1 : 0;
}
#define ao_request_reload(ao) (reloads++)
static int mp_cond_timedwait_until(mp_cond *, mp_mutex *, int64_t);
static int ao_read_data(struct ao *, void **, int, int64_t, bool *, bool, bool);
static int audio_out_write(int, void *, int);
#include "tizen.inc"

#define mp_assert assert
static int read_buffer(struct ao *, void **, int, bool *, bool);
#include "read.inc"
static void wakeup(void *ctx) { (void)ctx; }
static struct priv device;
static struct buffer_state state = {.playing = true, .streaming = true};
static struct driver driver = {.set_pause = set_pause, .start = start};
static struct ao ao = {.driver = &driver, .buffer_state = &state,
                        .samplerate = 48000, .sstride = 2, .priv = &device, .wakeup_cb = wakeup};

static int ao_read_data(struct ao *a, void **buf, int count, int64_t end,
                        bool *eof, bool pad, bool blocking)
{
    assert(!device.lock && blocking);
    mp_mutex_lock(&state.lock);
    int n = ao_read_data_locked(a, buf, count, end, eof, pad);
    mp_mutex_unlock(&state.lock);
    return n;
}

static int read_buffer(struct ao *a, void **buf, int count, bool *eof, bool pad)
{
    (void)eof;
    assert(a == &ao && state.lock && !pad && count == 960);
    if (++reads == 1)
        return 0; // a read racing pause must never reach the device
    assert(reads == 2);
    memset(*buf, 7, 480);
    return 240; // partial last chunk
}

static int audio_out_write(int out, void *buf, int bytes)
{
    (void)out;
    assert(!device.device_paused && bytes == 480 && *(char *)buf == 7);
    ++writes;
    device.terminate = true; // stop the synchronous writer after one write
    return bytes;
}

static int mp_cond_timedwait_until(mp_cond *cond, mp_mutex *lock, int64_t deadline)
{
    (void)cond;
    if (stalled) {
        now = deadline;
        return 1;
    }
    mp_mutex_unlock(lock);
    playthread(&ao);
    device.terminate = false;
    mp_mutex_lock(lock);
    return 0;
}

int main(void)
{
    char chunk[1920];
    device.chunk = chunk;
    device.chunk_samples = 960;
    device.state = TZ_PLAYING;
    device.written = 4800;
    state.end_time_ns = now + MP_TIME_MS_TO_NS(100);
    ao_set_paused(&ao, true, false);
    now += MP_TIME_MS_TO_NS(5000);
    ao_set_paused(&ao, false, false);
    assert(device.anchor_ns == now && state.end_time_ns == now + MP_TIME_MS_TO_NS(100));
    assert(!writes && !reloads);

    now += MP_TIME_MS_TO_NS(200);
    ao_set_paused(&ao, true, false);
    ao_set_paused(&ao, false, false);
    assert(reads == 2 && writes == 1 && device.written == 5040 && !device.pending);
    assert(state.end_time_ns == now + MP_TIME_MS_TO_NS(5));
    state.playing = true; // next segment

    now += MP_TIME_MS_TO_NS(200);
    ao_set_paused(&ao, true, false);
    stalled = true;
    int64_t request = now;
    ao_set_paused(&ao, false, false);
    assert(now == request + MP_TIME_MS_TO_NS(85 + 250) && !reloads);

    ao_set_paused(&ao, true, false);
    reject = true;
    int64_t before = state.end_time_ns;
    ao_set_paused(&ao, false, false);
    assert(reloads == 1 && device.state == TZ_PAUSED && !device.anchor_ns);
    assert(state.end_time_ns == before && writes == 1);
    puts("PASS Tizen delayed resume, empty read, partial write, stall and rejected resume");
}
#endif
