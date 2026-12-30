// FreeBSD 15.2 maps Linux CLOCK_MONOTONIC_RAW to CLOCK_UPTIME_FAST.
// That clock can stay unchanged across mpv's timer initialization and first
// deadline. Use Linux CLOCK_MONOTONIC (CLOCK_UPTIME) for those reads so mpv
// gets high resolution elapsed time. Leave every other clock unchanged.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

typedef int (*clock_reader)(clockid_t, struct timespec *);
static clock_reader next_clock;

__attribute__((constructor)) static void init_clock(void) {
    next_clock = (clock_reader)dlsym(RTLD_NEXT, "clock_gettime");
}

int clock_gettime(clockid_t id, struct timespec *result) {
    if (id == CLOCK_MONOTONIC_RAW)
        id = CLOCK_MONOTONIC;
    if (next_clock)
        return next_clock(id, result);
    // A loader constructor can call clock_gettime before init_clock runs.
    return (int)syscall(SYS_clock_gettime, id, result);
}
