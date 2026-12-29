// SPDX-License-Identifier: GPL-3.0-or-later
// Decode the generator's 24-picture marked P7 MP4. The stream uses real
// nested HEVC packets. No player, TV, kernel service or network is needed.
#include "../../ps5/native/fel.hpp"
#include <libavformat/avformat.h>
#include <libavutil/time.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef PLZ_TEST_MAIN10
#include "../../ps5/tests/main10_fixture.h"
#endif

extern int begin_test(unsigned pictures);
extern int retire_picture(uint64_t token, int64_t pts, int index);

#define REQUIRE(expr) do { \
    if (!(expr)) { \
        fprintf(stderr, "picture %d: %s failed\n", index, #expr); \
        goto cleanup; \
    } \
} while (0)

static int marker(AVFrame *frame, int enhancement) {
    int result = 0;
    for (int bit = 0; bit < 6; bit++) {
        int sample = enhancement ? plz_row(frame, 0, 540)[506 + bit * 40] : plz_row(frame, 0, 96)[88 + bit * 96];
        result |= (sample > (enhancement ? 576 : 480)) << bit;
    }
    return result;
}

int main(int argc, char **argv) {
    int index = 0, status = 1;
    int expected = 24;
    const int timed = argc == 4 && !strcmp(argv[2], "--cycles");
    if (timed) {
        // A cycle is 24 marked pictures, not one second. Keep a continuous
        // decoder timeline even when the virtual analyzer starts a new batch.
        char *end;
        long count = strtol(argv[3], &end, 10);
        if (*end || count < 1 || count > INT_MAX / 24 || !av_gettime_relative_is_monotonic()) return 2;
        expected = (int)count * 24;
    } else if (argc != 2) return 2;
    int over = 0, overlapped = 0;
    int64_t peak = 0, start = 0, last = 0;
    av_log_set_level(AV_LOG_ERROR);
    AVFormatContext *input = NULL;
    AVCodecContext *base = NULL;
    AVFrame *picture = NULL, *el = NULL;
    AVPacket *packet = NULL;
    plz_fel fel = {.auto_output=1};
    AVDictionary *options = NULL;
#ifdef PLZ_TEST_MAIN10
    const int native = getenv("PS5_NATIVE_MAIN10") != NULL;
    main10_fixture fixture = {0};
    AVFrame *display = NULL;
#endif
    av_dict_set(&options, "protocol_whitelist", "file", 0);
    int opened = avformat_open_input(&input, argv[1], av_find_input_format("mov"), &options);
    av_dict_free(&options);
    REQUIRE(opened == 0);
    REQUIRE(avformat_find_stream_info(input, NULL) >= 0 && input->nb_streams == 1);
    AVStream *track = input->streams[0];
    AVCodecParameters *params = track->codecpar;
    REQUIRE(params->codec_id == AV_CODEC_ID_HEVC && params->extradata_size >= 23 && params->extradata[0] == 1);
    const AVCodec *hevc = avcodec_find_decoder(AV_CODEC_ID_HEVC);
    base = avcodec_alloc_context3(hevc);
    REQUIRE(hevc && base && avcodec_parameters_to_context(base, params) == 0);
    base->pkt_timebase = (AVRational){1, 1000000};
    base->thread_type = FF_THREAD_FRAME;
    base->thread_count = timed ? plz_base_threads(params->width,params->height,4,base->thread_type) : 2;
    base->max_pixels = 4096 * 2304;
    REQUIRE(avcodec_open2(base, hevc, NULL) == 0);
    fel.enabled = 1;
    fel.length_bytes = (params->extradata[21] & 3) + 1;
    packet = av_packet_alloc();
    picture = av_frame_alloc();
    REQUIRE(packet && picture);
    if (timed) start = last = av_gettime_relative();
    const int paced = begin_test(expected);
    for (;;) {
        int read = av_read_frame(input, packet);
        REQUIRE(read >= 0 || read == AVERROR_EOF);
        if (read >= 0) av_packet_rescale_ts(packet, track->time_base, base->pkt_timebase);
        REQUIRE(avcodec_send_packet(base, read < 0 ? NULL : packet) == 0);
        plz_fel_feed(&fel, read < 0 ? NULL : packet);
        av_packet_unref(packet);
        int rc;
        while ((rc = avcodec_receive_frame(base, picture)) == 0) {
            REQUIRE(index < expected);
            const int sample = index % 24;
            if (index && !sample) begin_test(expected);
            int64_t pts = picture->best_effort_timestamp;
            REQUIRE(pts == av_rescale_q(index, (AVRational){1001, 24000}, base->pkt_timebase));
            el = plz_fel_take(&fel, pts);
            overlapped += fel.pending;
            REQUIRE(el && picture->width == 3840 && picture->height == 2160 && el->width == 1920 && el->height == 1080);
            REQUIRE(picture->format == AV_PIX_FMT_YUV420P10LE && el->format == AV_PIX_FMT_YUV420P10LE);
            REQUIRE(marker(picture, 0) == sample && marker(el, 1) == sample);
            // Exercise shared HEVC reference frames exactly as playback does.
            const AVFrameSideData *metadata = av_frame_get_side_data(picture, AV_FRAME_DATA_DOVI_METADATA);
            REQUIRE(metadata);
            const AVDOVIMetadata *md = (const AVDOVIMetadata *)metadata->data;
#ifdef PLZ_TEST_MAIN10
            if (native) {
                REQUIRE(fill_main10(&fixture, picture, pts));
                fel.native_chroma = params->chroma_location;
                REQUIRE(plz_compose_main10(&fel, &display, &fixture.slot, el, md, pts));
            } else
#endif
            {
                REQUIRE(plz_compose_timed(&fel, picture, el, md, pts));
            }
            REQUIRE(retire_picture(fel.frameToken, pts, sample));
            av_frame_free(&el);
            av_frame_unref(picture);
            if (timed) {
                int64_t now = av_gettime_relative(), elapsed = now - last;
                REQUIRE(elapsed >= 0);
                if (index >= 8) {
                    if (elapsed > 1001000 / 24) ++over;
                    if (elapsed > peak) peak = elapsed;
                }
                last = now;
            }
            ++index;
        }
        REQUIRE(rc == (read < 0 ? AVERROR_EOF : AVERROR(EAGAIN)));
        if (read < 0) break;
    }
    REQUIRE(index == expected && !fel.count && !fel.pending);
    if (timed && !paced) {
        REQUIRE(last > start);
        printf("{\"pictures\":%d,\"elapsedUs\":%lld,\"fps\":%.3f,\"warmup\":8,"
               "\"baseThreads\":%d,\"elDeferred\":%d,\"overBudget\":%d,\"peakUs\":%lld,\"hardwareVerified\":false}\n",
               index, (long long)(last - start), 1e6 * index / (last - start),
               base->thread_count, overlapped, over, (long long)peak);
    }
    status = 0;
cleanup:
#ifdef PLZ_TEST_MAIN10
    if (native && !status) fprintf(stderr, "%d padded native Main10 surfaces checked\n", index);
    av_free(fixture.storage);
    av_frame_free(&display);
#endif
    av_frame_free(&el);
    av_packet_free(&packet);
    av_frame_free(&picture);
    plz_fel_reset(&fel, 1);
    avcodec_free_context(&base);
    avformat_close_input(&input);
    if (!status && !timed) puts("24 4K base and 1080p enhancement IDs, timestamps, FEL compositions and simulated flips matched");
    return status;
}
