// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct PlzDirect PlzDirect;
typedef struct { uint64_t id; char name[256]; } PlzApp;
// One pairing followed by one streaming operation. Call both off the UI thread.
// Keep the handle alive until all consumers and the streaming worker exit.
int plz_direct_address(const char *ip);
PlzDirect *plz_direct_new(const char *ip,int moon);
void plz_direct_free(PlzDirect *);
const char *plz_direct_pin(PlzDirect *);
int plz_direct_pair(PlzDirect *,PlzApp *apps,int capacity);
// Configure after pairing, before handing the session to streaming workers.
// 0 = AVC, 1 = HEVC with AVC fallback, 2 = AV1 with AVC fallback. SDR only.
int plz_direct_configure(PlzDirect *,int codec,unsigned seats,unsigned channels,int feedback);
int plz_direct_run(PlzDirect *,uint64_t app,int width,int height,int fps);
void plz_direct_cancel(PlzDirect *);
void plz_direct_seat(PlzDirect *,unsigned seat,unsigned buttons,const int16_t axes[6]);
void plz_direct_detach(PlzDirect *,unsigned seat);
int plz_direct_feedback(PlzDirect *,unsigned seat,int64_t values[8]);
// Exactly one consumer per media queue. Video data lives until next video poll.
size_t plz_direct_video(PlzDirect *,const uint8_t **data,uint32_t *id);
int plz_direct_codec(PlzDirect *); // For the packet most recently returned to this consumer.
void plz_direct_complete(PlzDirect *,uint32_t id,int shown);
int plz_direct_audio(PlzDirect *,void *pcm,size_t bytes);
#ifdef __cplusplus
}
#endif
