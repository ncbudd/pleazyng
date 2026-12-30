#define _POSIX_C_SOURCE 200809L
// CI-only Linux ABI probe. Link to the libmpv inside the portable bundle.
#include <mpv/client.h>
#include <mpv/render.h>
#include <stdalign.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static void check(int status) {
    if (status < 0) {
        fprintf(stderr, "libmpv error: %s\n", mpv_error_string(status));
        exit(1);
    }
}

static void make_clip(void) {
    FILE *file = fopen("test.y4m", "wb");
    if (!file) exit(1);
    fputs("YUV4MPEG2 W64 H64 F12:1 Ip A1:1 C420jpeg\n", file);
    unsigned char pixels[64 * 64];
    for (int frame = 0; frame < 36; ++frame) {
        // Limited-range BT.601 red, followed by blue.
        int red = frame < 18;
        fputs("FRAME\n", file);
        memset(pixels, red ? 81 : 41, sizeof pixels);
        fwrite(pixels, 1, sizeof pixels, file);
        memset(pixels, red ? 90 : 240, sizeof pixels / 4);
        fwrite(pixels, 1, sizeof pixels / 4, file);
        memset(pixels, red ? 240 : 110, sizeof pixels / 4);
        fwrite(pixels, 1, sizeof pixels / 4, file);
    }
    if (ferror(file) || fclose(file)) exit(1);
}

static void check_decoder_selection(void) {
    // This handle never loads media. Query the shipped engine's actual
    // option values without implying that the fake render node can decode.
    if (unsetenv("PLEAZYNG_FREEBSD_SOFTWARE") ||
        setenv("PLEAZYNG_FREEBSD_VAAPI_DEVICE", "/dev/dri/renderD131", 1) ||
        setenv("PLEAZYNG_FREEBSD_RENDER_NODE", "/dev/dri/renderD131", 1)) exit(1);
    mpv_handle *player = mpv_create();
    if (!player) exit(1);
    check(mpv_set_option_string(player, "config", "no"));
    check(mpv_set_option_string(player, "hwdec", "auto"));
    check(mpv_initialize(player));
    char *device = mpv_get_property_string(player, "vaapi-device");
    char *policy = mpv_get_property_string(player, "hwdec");
    printf("VA-API option test: device=%s mode=%s\n", device ? device : "-", policy ? policy : "-");
    if (!device || strcmp(device, "/dev/dri/renderD131") ||
        !policy || strcmp(policy, "vaapi-copy,auto")) exit(1);
    mpv_free(device);
    mpv_free(policy);
    mpv_terminate_destroy(player);
}

int main(void) {
    make_clip();
    mpv_handle *player = mpv_create();
    if (!player) return 1;
    check(mpv_set_option_string(player, "config", "no"));
    check(mpv_set_option_string(player, "vo", "libmpv"));
    check(mpv_set_option_string(player, "hwdec", "auto"));
    check(mpv_set_option_string(player, "audio", "no"));
    check(mpv_initialize(player));
    char *policy = mpv_get_property_string(player, "hwdec");
    if (!policy || strcmp(policy, "no")) {
        fprintf(stderr, "Software override failed: %s\n", policy ? policy : "unknown");
        return 1;
    }
    mpv_free(policy);
    mpv_render_context *ctx = NULL;
    mpv_render_param setup[] = {
        {MPV_RENDER_PARAM_API_TYPE, (void *) MPV_RENDER_API_TYPE_SW}, {0}
    };
    check(mpv_render_context_create(&ctx, player, setup));
    alignas(64) unsigned char surface[64 * 64 * 4] = {0};
    int size[2] = {64, 64};
    size_t stride = 64 * 4;
    mpv_render_param target[] = {
        {MPV_RENDER_PARAM_SW_SIZE, size}, {MPV_RENDER_PARAM_SW_FORMAT, "rgb0"},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride}, {MPV_RENDER_PARAM_SW_POINTER, surface}, {0}
    };
    const char *args[] = {"loadfile", "test.y4m", NULL};
    check(mpv_command(player, args));
    int red = 0, blue = 0;
    time_t deadline = time(NULL) + 25;
    while (time(NULL) < deadline && !blue) {
        mpv_event *event = mpv_wait_event(player, 0.015);
        if (event->event_id == MPV_EVENT_END_FILE) break;
        if (!(mpv_render_context_update(ctx) & MPV_RENDER_UPDATE_FRAME)) continue;
        check(mpv_render_context_render(ctx, target));
        const unsigned char *pixel = surface + 32 * stride + 32 * 4;
        if (pixel[0] > 190 && pixel[2] < 60) red = 1;
        if (red && pixel[0] < 60 && pixel[2] > 190) blue = 1;
    }
    mpv_render_context_free(ctx);
    mpv_terminate_destroy(player);
    remove("test.y4m");
    check_decoder_selection();
    printf("Bundled libmpv software render: red=%d blue-after-red=%d\n", red, blue);
    return blue ? 0 : 1;
}
