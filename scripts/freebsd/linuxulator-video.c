// Linuxulator adapter, loaded only by the FreeBSD archive. Apply the chosen
// render node at the embedded player's normal automatic decoder setup.
// Runtime changes, including disabling acceleration in Settings, pass through.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct mpv_handle mpv_handle;
typedef int (*set_option_fn)(mpv_handle *, const char *, const char *);

int mpv_set_option_string(mpv_handle *player, const char *key, const char *value) {
    set_option_fn apply = (set_option_fn)dlsym(RTLD_NEXT, "mpv_set_option_string");
    if (!apply) return -1;
    if (key && value && !strcmp(key, "hwdec") && !strcmp(value, "auto")) {
        const char *software = getenv("PLEAZYNG_FREEBSD_SOFTWARE");
        if (software && !strcmp(software, "1")) return apply(player, key, "no");

        const char *node = getenv("PLEAZYNG_FREEBSD_VAAPI_DEVICE");
        const char prefix[] = "/dev/dri/renderD";
        if (node && !strncmp(node, prefix, sizeof(prefix) - 1)) {
            const char *id = node + sizeof(prefix) - 1;
            if (*id && !id[strspn(id, "0123456789")]) {
                if (apply(player, "vaapi-device", node) < 0) {
                    fputs("Pleazyng: mpv rejected the VA-API device. Using automatic selection.\n", stderr);
                } else if (getenv("PLEAZYNG_FREEBSD_RENDER_NODE")) {
                    // Requested decoder may be on a different GPU from Wayland.
                    if (apply(player, key, "vaapi-copy,auto") >= 0) return 0;
                }
            }
        }
    }
    return apply(player, key, value);
}
