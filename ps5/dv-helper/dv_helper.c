// SPDX-License-Identifier: GPL-3.0-or-later
// Sony OS HDMI ICC transport for Pleazyng's onboard Dolby Vision path.
// Runs as a payload launched by the in-app host through the loopback ELF
// loader. It only submits framed service-0x10 type-0 HDMI commands.
// Build with DV_FW_SERIES=1360 for 13.60 and DV_FW_SERIES=1400 for 14.xx.
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
#include <ps5/kernel.h>

#define DV_HELPER_PORT 19124
#define REQ_MAGIC 0x31515644u /* "DVQ1" */
#define RSP_MAGIC 0x31525644u /* "DVR1" */
#define ICC_MAX 0x7f0u
#ifndef DV_FW_SERIES
#define DV_FW_SERIES 1360
#endif
#if DV_FW_SERIES == 1360
#define ICC_STATE_GLOBAL_OFF 0x3bef3c0ULL
#define ICC_DBOFF_GLOBAL_OFF 0x3bef3c8ULL
#define ICC_SERIES_NAME "13.60"
static bool icc_fw_match(uint32_t fw) { return (fw >> 16) == 0x1360u; }
#elif DV_FW_SERIES == 1400
/* 14.22 kernel decompilation: state global 0xffffffff83e2f440 and doorbell
 * offset 0xffffffff83e2f448 at text link base 0xffffffff80210000; the SDK
 * shares this kernel map for 14.00, 14.10, 14.20 and 14.22. */
#define ICC_STATE_GLOBAL_OFF 0x3c1f440ULL
#define ICC_DBOFF_GLOBAL_OFF 0x3c1f448ULL
#define ICC_SERIES_NAME "14.xx"
static bool icc_fw_match(uint32_t fw) {
    const uint32_t f = fw >> 16;
    return f == 0x1400u || f == 0x1410u || f == 0x1420u || f == 0x1422u;
}
#else
#error "DV_FW_SERIES must be 1360 or 1400"
#endif

typedef struct __attribute__((packed)) {
    uint32_t magic;
    uint16_t len;
    uint16_t reserved;
} req_hdr_t;
typedef struct __attribute__((packed)) {
    uint32_t magic;
    int32_t status;
    uint16_t len;
    uint16_t reserved;
} rsp_hdr_t;

static FILE *logf;
static uint64_t icc_state, icc_base, icc_dbreg, icc_avail;
static uint8_t icc_saved_avail = 1;
static struct timespec start_ts;

static void logline(const char *fmt, ...) {
    if (!logf) return;
    va_list ap; va_start(ap, fmt); vfprintf(logf, fmt, ap); va_end(ap);
    fputc('\n', logf); fflush(logf);
}
static int64_t ms_since_start(void) {
    struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)(ts.tv_sec - start_ts.tv_sec) * 1000 +
           (int64_t)(ts.tv_nsec - start_ts.tv_nsec) / 1000000;
}
static uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | (uint16_t)p[1] << 8); }
static uint16_t r16k(uint64_t a, int *rc) {
    uint16_t v = 0; int r = kernel_copyout((intptr_t)a, &v, sizeof(v));
    if (rc) *rc = r; return v;
}
static int w16k(uint64_t a, uint16_t v) { return kernel_copyin(&v, (intptr_t)a, sizeof(v)); }
static int w32k(uint64_t a, uint32_t v) { return kernel_copyin(&v, (intptr_t)a, sizeof(v)); }
static int rdk(uint64_t a, void *b, size_t n) { return kernel_copyout((intptr_t)a, b, n); }
static int wrk(uint64_t a, const void *b, size_t n) { return kernel_copyin(b, (intptr_t)a, n); }

static bool canonical(uint64_t a) { return a && (a >> 48) == 0xffff; }

static int icc_setup(void) {
    uint32_t fw = kernel_get_fw_version();
    if (!icc_fw_match(fw)) {
        logline("unsupported firmware 0x%08x for %s helper", fw, ICC_SERIES_NAME);
        return -ENOTSUP;
    }
    uint64_t tg = (uint64_t)KERNEL_ADDRESS_TEXT_BASE + ICC_STATE_GLOBAL_OFF;
    uint64_t dg = (uint64_t)KERNEL_ADDRESS_TEXT_BASE + ICC_DBOFF_GLOBAL_OFF;
    icc_avail = tg - 8;
    /* Check the availability byte before following the state pointer. On a
     * firmware whose layout differs, a wrong global offset then fails here
     * instead of dereferencing an unrelated value as a state pointer. */
    uint8_t avail = 0;
    if (rdk(icc_avail, &avail, 1) || avail != 1) {
        logline("ICC unavailable or unrecognized layout avail=%u", avail);
        return -ENOTSUP;
    }
    uint64_t state = 0, dboff = 0;
    uint32_t dboff32 = 0;
    if (rdk(tg, &state, 8) || rdk(dg, &dboff32, sizeof(dboff32))) return -EIO;
    dboff = dboff32;
    if (!canonical(state) || dboff > 0x1000000ULL) {
        logline("bad state global 0x%016llx off 0x%llx", (unsigned long long)state,
                (unsigned long long)dboff);
        return -EIO;
    }
    uint64_t base = 0, dbp = 0, flag = 0, dbflag = 0, dbbase = 0;
    if (rdk(state + 8, &flag, 8) || rdk(state + 0x10, &base, 8) ||
        rdk(state + 0x18, &dbp, 8) || !canonical(base) || !canonical(dbp) ||
        rdk(dbp + 8, &dbflag, 8) || rdk(dbp + 0x10, &dbbase, 8) ||
        !canonical(dbbase)) return -EIO;
    if (!flag || !dbflag) {
        logline("ICC is I/O-port based (state=0x%llx db=0x%llx)", (unsigned long long)flag,
                (unsigned long long)dbflag);
        return -ENOTSUP;
    }
    icc_state = state; icc_base = base; icc_dbreg = dbbase + dboff;
    uint8_t busy = 0;
    rdk(icc_state + 0x1080, &busy, 1);
    logline("ready series=%s fw=0x%08x state=0x%llx base=0x%llx dbreg=0x%llx busy=%u",
            ICC_SERIES_NAME, fw, (unsigned long long)icc_state, (unsigned long long)icc_base,
            (unsigned long long)icc_dbreg, busy);
    return 0;
}

static uint16_t request_sum(const uint8_t *p, size_t n) {
    uint16_t s = 0;
    for (size_t i = 0; i < n; i++) if (i != 10 && i != 11) s = (uint16_t)(s + p[i]);
    return s;
}

static void icc_unquiesce(void);

static int icc_quiesce(int idle_ms) {
    uint8_t avail = 0, flags[4] = {0, 0, 0, 0};
    if (rdk(icc_avail, &avail, 1)) return -EIO;
    if (avail != 1) return -ENOTSUP;
    /* 0x1081 selects the kernel slow path, 0x1082 makes the dispatcher
     * reject a query and 0x1084 is the crash/power flag. Do not share the
     * mailbox while any of those states is active. */
    if (rdk(icc_state + 0x1081, flags, sizeof(flags))) return -EIO;
    if (flags[0] || flags[1] || flags[3]) return -EBUSY;

    /* Only clear the availability gate. Setting 0x1082 here would redirect
     * kernel callers that race with us into icc_query_wait_response, which
     * ignores that flag and still sends through the mailbox. Leaving the
     * flag alone keeps dispatcher mode intact and blocks new callers at the
     * availability check while existing ones drain through the busy byte.
     * We also require the kernel ICC mutex (state+0x70) to stay unlocked for
     * a short quiet period before taking the mailbox. */
    icc_saved_avail = avail;
    const uint8_t zero = 0;
    if (wrk(icc_avail, &zero, 1)) return -EIO;
    const int64_t deadline = ms_since_start() + idle_ms;
    int stable = 0;
    for (;;) {
        uint8_t busy = 1, now_flags[4] = {0, 0, 0, 0}, regs[8] = {0};
        uint64_t mutex = 1;
        const int r1 = rdk(icc_state + 0x70, &mutex, sizeof(mutex));
        const int r2 = rdk(icc_state + 0x1080, &busy, 1);
        const int r3 = rdk(icc_state + 0x1081, now_flags, sizeof(now_flags));
        const int r4 = rdk(icc_base + 0x7f0, regs, sizeof(regs));
        if (now_flags[0] || now_flags[1] || now_flags[3]) {
            icc_unquiesce();
            return -EBUSY;
        }
        if (!r1 && !r2 && !r3 && !r4 && mutex == 0 && !busy &&
            rd16(regs) == 0 && rd16(regs + 4) != 0) {
            if (++stable >= 15) return 0;
        } else {
            stable = 0;
        }
        if (ms_since_start() >= deadline) {
            icc_unquiesce();
            return -EBUSY;
        }
        usleep(100);
    }
}

static void icc_unquiesce(void) {
    if (!icc_state) return;
    wrk(icc_avail, &icc_saved_avail, 1);
}

static int icc_submit_once(const uint8_t *req, size_t n, uint8_t *rep, size_t cap,
                           size_t *out_len, int idle_ms, int reply_ms) {
    int rc = icc_quiesce(idle_ms);
    if (rc) return rc;
    int result = -EIO;
    if (w16k(icc_base + 0x7f4, 0)) goto out;
    for (size_t off = 0; off < n; off += 32) {
        size_t chunk = n - off; if (chunk > 32) chunk = 32;
        if (wrk(icc_base + off, req + off, chunk)) goto out;
        uint8_t ack = 0; if (rdk(icc_base + 0x3600, &ack, 1)) goto out;
    }
    if (w16k(icc_base + 0x7f0, 1)) goto out;
    if (w32k(icc_dbreg + 0x04, 1)) goto out;

    const uint16_t want_type = (uint16_t)(rd16(req + 2) | 0x4000);
    const uint16_t want_id = rd16(req + 6);
    const int64_t reply_deadline = ms_since_start() + reply_ms;
    for (;;) {
        uint8_t hdr[12];
        if (!rdk(icc_base + 0x800, hdr, sizeof(hdr)) && hdr[0] == 0x42 &&
            hdr[1] == 0x10 && rd16(hdr + 2) == want_type && rd16(hdr + 6) == want_id) {
            const size_t len = rd16(hdr + 8);
            if (len < 14 || len > ICC_MAX || len > cap) { result = -EPROTO; goto out; }
            if (rdk(icc_base + 0x800, rep, len)) goto out;
            *out_len = len;
            result = 0;
            goto out;
        }
        if (ms_since_start() >= reply_deadline) { result = -ETIMEDOUT; goto out; }
    }
out:
    icc_unquiesce();
    return result;
}

/* Submit one framed request. Only service 0x10 type 0 (HDMI command) is
 * accepted. Returns the raw reply in rep/out_len, or a negative errno.
 * Kernel ICC entry points are quiesced for each attempt so another driver
 * request cannot share the mailbox. */
static int icc_submit(const uint8_t *req, size_t n, uint8_t *rep, size_t cap, size_t *out_len) {
    if (n < 32 || n > ICC_MAX || req[0] != 0x42 || req[1] != 0x10 ||
        (rd16(req + 2) != 0 && rd16(req + 2) != 0x100) || rd16(req + 4) != 3 || rd16(req + 8) != n ||
        request_sum(req, n) != rd16(req + 10)) return -EINVAL;
    int rc = icc_submit_once(req, n, rep, cap, out_len, 10, 15);
    if (rc == -ETIMEDOUT || rc == -EBUSY) {
        usleep(500);
        rc = icc_submit_once(req, n, rep, cap, out_len, 10, 15);
    }
    return rc;
}

static int read_all(int fd, void *buf, size_t n) {
    uint8_t *p = (uint8_t *)buf;
    while (n) {
        ssize_t r = recv(fd, p, n, 0);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return -1;
        p += r; n -= (size_t)r;
    }
    return 0;
}
static int write_all(int fd, const void *buf, size_t n) {
    const uint8_t *p = (const uint8_t *)buf;
    while (n) {
        ssize_t r = send(fd, p, n, MSG_NOSIGNAL);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) return -1;
        p += r; n -= (size_t)r;
    }
    return 0;
}

static void serve_client(int fd) {
    uint8_t req[ICC_MAX], rep[ICC_MAX];
    for (;;) {
        req_hdr_t h;
        if (read_all(fd, &h, sizeof(h))) return;
        if (h.magic != REQ_MAGIC || h.reserved != 0 || h.len < 32 || h.len > ICC_MAX) {
            rsp_hdr_t r = {RSP_MAGIC, -EINVAL, 0, 0};
            write_all(fd, &r, sizeof(r));
            return;
        }
        if (read_all(fd, req, h.len)) return;
        size_t rep_len = 0;
        int rc = icc_submit(req, h.len, rep, sizeof(rep), &rep_len);
        logline("query id=%04x len=%u rc=%d rep=%zu", rd16(req + 6), h.len, rc, rep_len);
        rsp_hdr_t r = {RSP_MAGIC, rc, (uint16_t)rep_len, 0};
        if (write_all(fd, &r, sizeof(r))) return;
        if (!rc && write_all(fd, rep, rep_len)) return;
    }
}

int main(void) {
    clock_gettime(CLOCK_MONOTONIC, &start_ts);
    logf = fopen("/data/pleazyng-dv-helper.log", "a");
    setvbuf(logf, NULL, _IONBF, 0);
    logline("=== start %s helper fw=0x%08x ===", ICC_SERIES_NAME, kernel_get_fw_version());
    int rc = icc_setup();
    if (rc) { logline("icc setup failed: %d", rc); if (logf) fclose(logf); return 1; }
    int owner_fd = open("/tmp/pleazyng-icc-helper.lock", O_RDWR | O_CREAT, 0600);
    if (owner_fd < 0 || flock(owner_fd, LOCK_EX | LOCK_NB) != 0) {
        logline("another ICC helper owns the mailbox: %s", strerror(errno));
        if (owner_fd >= 0) close(owner_fd);
        if (logf) fclose(logf);
        return 1;
    }

#ifdef DV_HELPER_SELFTEST
    uint8_t req[32] = {0};
    req[0] = 0x42; req[1] = 0x10; req[2] = 0; req[3] = 1;
    req[4] = 3; req[6] = 0x34; req[7] = 0x12; req[8] = 32;
    uint16_t s = request_sum(req, sizeof(req)); req[10] = (uint8_t)s; req[11] = (uint8_t)(s >> 8);
    uint8_t rep[ICC_MAX]; size_t rep_len = 0;
    rc = icc_submit(req, sizeof(req), rep, sizeof(rep), &rep_len);
    logline("selftest read rc=%d len=%zu", rc, rep_len);
    if (!rc) {
        for (size_t i = 0; i < rep_len && i < 32; i++)
            fprintf(logf, "%02x ", rep[i]);
        fputc('\n', logf); fflush(logf);
    }
    if (logf) fclose(logf);
    return 0;
#else
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) { logline("socket: %d", errno); return 1; }
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in a; memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_port = htons(DV_HELPER_PORT);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) < 0) {
        logline("bind %d: %d", DV_HELPER_PORT, errno);
        close(srv); return 1;
    }
    if (listen(srv, 2) < 0) { logline("listen: %d", errno); close(srv); return 1; }
    logline("listening %d", DV_HELPER_PORT);
    int cli = accept(srv, NULL, NULL);
    if (cli < 0) { logline("accept: %d", errno); close(srv); return 1; }
    serve_client(cli);
    close(cli);
    close(srv);
    logline("client ended");
    if (logf) fclose(logf);
    return 0;
#endif
}
