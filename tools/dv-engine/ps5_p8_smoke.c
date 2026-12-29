// SPDX-License-Identifier: GPL-3.0-or-later
// Feed generated P8 and P7 MEL fixtures to the console's single-layer
// composer, Dolby packetizer and virtual sink in batches of 24.
#include "../../ps5/native/fel.hpp"
#include "../../ps5/native/dual.hpp"
#include "../../ps5/native/dv_base.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void begin_test(void);
extern int retire_profile(uint64_t, int64_t, int, unsigned);

#define REQUIRE(expr) do { \
    if (!(expr)) { \
        fprintf(stderr, "picture %d: %s failed\n", index, #expr); \
        goto cleanup; \
    } \
} while (0)

// Independent 12-bit limited-range ST 2084 reference points from the
// BT.1886 card at 100 cd/m². Check actual pixels and parsed coefficients.
static int check_bars(AVFrame *frame, const AVDOVIMetadata *md) {
    static const int sdr[] = {64, 100, 160, 256, 400, 620, 940, 940};
    static const int pq[] = {256, 413, 666, 973, 1307, 1669, 2036, 2036};
    plz_curve t[3];
    if (!plz_mapping_tables(md, t, 8)) return 0;
    for (int i = 0; i < 8; ++i) {
        const int x = frame->width * (2 * i + 1) / 16;
        int y = plz_row(frame, 0, frame->height / 2)[x];
        int u = plz_row(frame, 1, frame->height / 4)[x / 2];
        int v = plz_row(frame, 2, frame->height / 4)[x / 2];
        uint16_t code;
        plz_both(t, y, 0, y, u, v, &code);
        if (y != sdr[i] || u != 512 || v != 512 || abs((int)code - pq[i]) > 1) return 0;
    }
    return 1;
}

int main(int argc, char **argv) {
    int index = 0, status = 1;
    const int first_cycle = argc == 3 && !strcmp(argv[2], "--first-cycle");
    if (argc != 2 && !first_cycle) return 2;
    av_log_set_level(AV_LOG_ERROR);
    AVFormatContext *input = NULL;
    AVCodecContext *decoder = NULL;
    AVFrame *picture = av_frame_alloc();
    AVPacket *packet = av_packet_alloc();
    AVDictionary *options = NULL;
    plz_fel state = {0};
    av_dict_set(&options, "protocol_whitelist", "file", 0);
    int opened = avformat_open_input(&input, argv[1], av_find_input_format("mov"), &options);
    av_dict_free(&options);
    REQUIRE(picture && packet && opened == 0);
    REQUIRE(avformat_find_stream_info(input, NULL) >= 0 && input->nb_streams == 1);
    AVStream *track = input->streams[0];
    AVCodecParameters *params = track->codecpar;
    const AVDOVIDecoderConfigurationRecord *cfg = plz_dv_config(params);
    enum AVColorTransferCharacteristic transfer = plz_compatible_transfer(cfg);
    REQUIRE(transfer != AVCOL_TRC_UNSPECIFIED && params->codec_id == AV_CODEC_ID_HEVC);
    REQUIRE(params->width == 3840 && params->height == 2160 && track->nb_frames > 0 && track->nb_frames % 24 == 0);
    const AVCodec *hevc = avcodec_find_decoder(AV_CODEC_ID_HEVC);
    decoder = avcodec_alloc_context3(hevc);
    REQUIRE(hevc && decoder && avcodec_parameters_to_context(decoder, params) == 0);
    decoder->pkt_timebase = (AVRational){1, 1000000};
    decoder->thread_count = 1;
    decoder->err_recognition = AV_EF_CRCCHECK | AV_EF_EXPLODE;
    decoder->max_pixels = 4096 * 2304;
    REQUIRE(avcodec_open2(decoder, hevc, NULL) == 0);
    const AVRational period = cfg->dv_profile == 7 ? (AVRational){1001, 24000} : (AVRational){1, 24};
    const int64_t expected = first_cycle ? 24 : track->nb_frames;
    for (;;) {
        int read = av_read_frame(input, packet);
        REQUIRE(read >= 0 || read == AVERROR_EOF);
        if (read >= 0) av_packet_rescale_ts(packet, track->time_base, decoder->pkt_timebase);
        REQUIRE(avcodec_send_packet(decoder, read < 0 ? NULL : packet) == 0);
        av_packet_unref(packet);
        int rc;
        while ((rc = avcodec_receive_frame(decoder, picture)) == 0) {
            const int sample = index % 24;
            if (!sample) begin_test();
            const int64_t pts = picture->best_effort_timestamp;
            REQUIRE(pts == av_rescale_q(index, period, decoder->pkt_timebase));
            REQUIRE(picture->format == AV_PIX_FMT_YUV420P10LE && picture->color_trc == transfer);
            const AVFrameSideData *side = av_frame_get_side_data(picture, AV_FRAME_DATA_DOVI_METADATA);
            REQUIRE(side && side->size >= sizeof(AVDOVIMetadata));
            const AVDOVIMetadata *md = (const AVDOVIMetadata *)side->data;
            if (transfer == AVCOL_TRC_BT709) REQUIRE(check_bars(picture, md));
            uint64_t token = plz_single_carrier(&state, picture, md, cfg->dv_profile, pts);
            REQUIRE(retire_profile(token, pts, sample, cfg->dv_profile));
            av_frame_unref(picture);
            ++index;
            if (first_cycle && index == expected) goto finished;
        }
        REQUIRE(rc == (read < 0 ? AVERROR_EOF : AVERROR(EAGAIN)));
        if (read < 0) break;
    }
finished:
    REQUIRE(index == expected);
    printf("Profile %u CCID %u, %d virtual flips, hardware unverified\n",
           cfg->dv_profile, cfg->dv_bl_signal_compatibility_id, index);
    status = 0;
cleanup:
    plz_fel_reset(&state, 1);
    av_packet_free(&packet);
    av_frame_free(&picture);
    avcodec_free_context(&decoder);
    avformat_close_input(&input);
    return status;
}
