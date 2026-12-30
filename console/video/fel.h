// SPDX-License-Identifier: GPL-3.0-or-later
// Portable nested HEVC decoder. No PS5 services, HDMI metadata or x86 intrinsics.
#pragma once
#include "portable_fel.h"
#include "dv_base.h"

typedef struct {
    AVCodecContext *decoder;
    AVFrame *picture[16];
    int count, enabled, lengths;
    int64_t last;
    unsigned late;
    unsigned long long composed;
} PlzLayers;

static void plz_layers_clear(PlzLayers *s) {
    avcodec_free_context(&s->decoder);
    while (s->count) av_frame_free(&s->picture[--s->count]);
    s->last = AV_NOPTS_VALUE;
    s->late = 0;
    s->composed = 0;
}

static void plz_layers_suspend(PlzLayers *s) {
    plz_layers_clear(s);
    s->enabled = 0;
}

// One video stream, one nested access unit per packet. Retain the timestamps
// in the demuxer's time base. A second video track is never guessed to be EL.
static void plz_layers_send(PlzLayers *s, const AVPacket *base, AVRational timebase) {
    if (!s->enabled) return;
    AVPacket *unit = NULL;
    if (base) {
        if (base->pts == AV_NOPTS_VALUE) return;
        unit = plz_el_packet(base->data, base->size, s->lengths);
        if (!unit) return;
        unit->pts = base->pts;
        unit->dts = base->dts;
        if (!s->decoder) {
            const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_HEVC);
            if (!codec || !(s->decoder = avcodec_alloc_context3(codec))) goto fail;
            s->decoder->max_pixels = 4096 * 2160;
            s->decoder->pkt_timebase = timebase;
            s->decoder->thread_type = FF_THREAD_SLICE;
            s->decoder->thread_count = 2;
            if (avcodec_open2(s->decoder, codec, NULL) < 0) goto fail;
        }
    }
    if (!s->decoder) return;
    if (avcodec_send_packet(s->decoder, unit) < 0) goto fail;
    av_packet_free(&unit);
    for (;;) {
        AVFrame *frame = av_frame_alloc();
        if (!frame) goto fail;
        int result = avcodec_receive_frame(s->decoder, frame);
        if (result < 0) {
            av_frame_free(&frame);
            if (result == AVERROR(EAGAIN) || result == AVERROR_EOF) return;
            goto fail;
        }
        if (s->count == 16 || frame->pts == AV_NOPTS_VALUE ||
            (s->last != AV_NOPTS_VALUE && frame->pts <= s->last)) {
            av_frame_free(&frame);
            goto fail;
        }
        s->last = frame->pts;
        s->picture[s->count++] = frame;
    }
fail:
    av_packet_free(&unit);
    plz_layers_suspend(s);
}

// The same chroma siting and 1/8-pixel weights as plz_expand in ps5/native/fel.hpp.
static void plz_expand_row(uint16_t *out, AVFrame *e, int plane, int y, enum AVChromaLocation bl) {
    int w = e->width >> !!plane, h = e->height >> !!plane;
    int dx = plane ? plz_site_x(bl) - 2 * plz_site_x(e->chroma_location) : 0;
    int dy = (plane ? plz_site_y(bl) - 2 * plz_site_y(e->chroma_location) - 1 : -2) + 4 * (y & 1);
    int n = y / 2, other = n + (dy < 0 ? -1 : 1), wy = abs(dy);
    uint16_t *p = plz_row(e, plane, n), *q = plz_row(e, plane, other < 0 || other >= h ? n : other);
    for (int i = 0; i < w; i++) {
        int r = i + 1 < w ? i + 1 : i, l = dx < 0 ? (i ? i - 1 : i) : r;
        int center = (8 - wy) * p[i] + wy * q[i];
        int a = (8 - wy) * p[l] + wy * q[l], b = (8 - wy) * p[r] + wy * q[r];
        out[2*i] = (8*center + abs(dx)*(a-center) + 32) >> 6;
        out[2*i+1] = (8*center + (dx+4)*(b-center) + 32) >> 6;
    }
}

static int plz_layers_apply(PlzLayers *s, AVFrame *b) {
    if (!s->enabled || b->pts == AV_NOPTS_VALUE ||
        (b->best_effort_timestamp != AV_NOPTS_VALUE && b->best_effort_timestamp != b->pts)) return 0;
    AVFrame *e = NULL;
    int n = 0;
    for (int i = 0; i < s->count; ++i) {
        AVFrame *frame = s->picture[i];
        if (frame->pts < b->pts) av_frame_free(&frame);
        else if (frame->pts == b->pts) e = frame;
        else s->picture[n++] = frame;
    }
    s->count = n;
    if (!e) return 0;
    AVFrameSideData *side = av_frame_get_side_data(b, AV_FRAME_DATA_DOVI_METADATA);
    plz_curve *t = NULL;
    uint16_t *rows = NULL;
    int applied = 0;
    if (!side || !plz_fel_pair_valid(b, e)) goto done;
    t = (plz_curve *)av_malloc(3 * sizeof(*t));
    if (!t || !plz_fel_tables((const AVDOVIMetadata *)side->data, t)) goto done;
    if (b->width != e->width && !(rows = (uint16_t *)av_malloc(3 * b->width * sizeof(*rows)))) goto done;
    // Never modify reference pictures in the HEVC decoder.
    if (av_frame_make_writable(b) < 0) goto done;
    for (int y = 0; y < b->height; y += 2) {
        uint16_t *a = plz_row(b,0,y), *d = plz_row(b,0,y+1);
        uint16_t *u = plz_row(b,1,y/2), *v = plz_row(b,2,y/2);
        uint16_t *ea, *ed, *eu, *ev;
        if (rows) {
            ea = rows; ed = ea + b->width; eu = ed + b->width; ev = eu + b->width/2;
            plz_expand_row(ea,e,0,y,b->chroma_location);
            plz_expand_row(ed,e,0,y+1,b->chroma_location);
            plz_expand_row(eu,e,1,y/2,b->chroma_location);
            plz_expand_row(ev,e,2,y/2,b->chroma_location);
        } else {
            ea = plz_row(e,0,y); ed = plz_row(e,0,y+1);
            eu = plz_row(e,1,y/2); ev = plz_row(e,2,y/2);
        }
        for (int x = 0; x < b->width; x += 2) {
            int i = x/2, p = u[i], q = v[i], l = (a[x]+a[x+1]+d[x]+d[x+1]+2)/4;
            for (int k=x; k<x+2; k++) {
                a[k] = plz_sample(t,a[k],ea[k],a[k],p,q);
                d[k] = plz_sample(t,d[k],ed[k],d[k],p,q);
            }
            u[i] = plz_sample(t+1,p,eu[i],l,p,q);
            v[i] = plz_sample(t+2,q,ev[i],l,p,q);
        }
    }
    s->composed++;
    applied = 1;
done:
    av_free(rows);
    av_free(t);
    av_frame_free(&e);
    return applied;
}
