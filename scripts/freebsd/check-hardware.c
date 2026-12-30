// Decode a local video with the packaged libmpv. Copy-back avoids needing
// a display or taking a DRM lease. No mpv config, scripts or audio outputs.
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

// Stable libmpv client ABI. Packaging uses only the release .so, never
// distro libmpv. CI also compiles against client.h to check the declarations.
typedef struct mpv_handle mpv_handle;
extern mpv_handle *mpv_create(void);
extern int mpv_set_option_string(mpv_handle *, const char *, const char *);
extern int mpv_initialize(mpv_handle *);
extern int mpv_command(mpv_handle *, const char **);
extern char *mpv_get_property_string(mpv_handle *, const char *);
extern void mpv_free(void *);
extern void mpv_terminate_destroy(mpv_handle *);

int main(int argc, char **argv) {
    struct stat input;
    if (argc != 2 || argv[1][0] != '/' || stat(argv[1], &input) || !S_ISREG(input.st_mode)) {
        fputs("Expected an absolute path to a local video.\n", stderr);
        return 1;
    }
    mpv_handle *mpv = mpv_create();
    if (!mpv) return 1;
    int status = 1;
    const char *args[] = {"loadfile", argv[1], NULL};
    const char *opts[][2] = {{"config","no"}, {"load-scripts","no"}, {"audio","no"},
                             {"vo","null"}, {"hwdec-codecs","all"}, {"hwdec","auto"}};
    for (size_t i = 0; i < sizeof(opts) / sizeof(*opts); ++i) {
        if (mpv_set_option_string(mpv, opts[i][0], opts[i][1]) < 0) {
            fprintf(stderr, "Rejected option: %s\n", opts[i][0]);
            goto done;
        }
    }
    if (mpv_initialize(mpv) < 0 || mpv_command(mpv, args) < 0) goto done;
    for (int i = 0; i < 200; ++i) {
        nanosleep(&(struct timespec){.tv_nsec = 50000000}, NULL);
        char *fmt = mpv_get_property_string(mpv, "video-params/pixelformat");
        if (!fmt) continue;
        char *decoder = mpv_get_property_string(mpv, "hwdec-current");
        char *transfer = mpv_get_property_string(mpv, "video-params/gamma");
        char *gamut = mpv_get_property_string(mpv, "video-params/primaries");
        printf("Decoded %s, transfer=%s, primaries=%s, hwdec-current=%s\n", fmt,
               transfer ? transfer : "unknown", gamut ? gamut : "unknown", decoder ? decoder : "unavailable");
        status = decoder && *decoder && strcmp(decoder,"no") && strcmp(decoder,"auto") ? 0 : 2;
        mpv_free(decoder);
        mpv_free(transfer);
        mpv_free(gamut);
        mpv_free(fmt);
        break;
    }
done:
    if (status == 1) fputs("No decoded video frame.\n", stderr);
    if (status == 2) fputs("Hardware decoding was not confirmed for this file.\n", stderr);
    mpv_terminate_destroy(mpv);
    return status;
}
