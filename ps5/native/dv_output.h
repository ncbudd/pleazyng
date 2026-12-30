// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#include <stddef.h>
#include "videoout_tiles.h"
#include "videoout_mode.h"
#ifdef __cplusplus
extern "C" {
#endif
enum {
    PLZ_DV_IDLE, PLZ_DV_ARMED, PLZ_DV_PROCESSING, PLZ_DV_NO_MEMORY,
    PLZ_DV_NO_PAIR, PLZ_DV_UNSUPPORTED_METADATA, PLZ_DV_INVALID_FRAME,
    PLZ_DV_PACKED
};
typedef struct { int state,width,height,packets,probeVic; } plz_dv_report;
// VideoOut replies with a block count followed by up to four EDID blocks.
enum { PLZ_VIDEOOUT_EDID_BYTES=513 };
enum { PLZ_EDID_UNAVAILABLE, PLZ_EDID_READ_FAILED, PLZ_EDID_READ, PLZ_EDID_LINK_CHANGED };
int pleazyng_read_videoout_edid(uint8_t reply[PLZ_VIDEOOUT_EDID_BYTES]);
// The embedded presenter owns the channel through decoder shutdown.
// Queue consumes the av_malloc allocation even when it declines a frame.
typedef struct plz_dv_stream plz_dv_stream;
uint64_t pleazyng_dv_epoch(plz_dv_stream *);
void pleazyng_dv_flush(plz_dv_stream *);
int pleazyng_dv_queue(plz_dv_stream *,uint64_t epoch,const void *metadata,
                      uint16_t *yuv,size_t words,int width,int height,int64_t pts);
typedef struct {
    unsigned submitted,retired,rejected,timeouts,late,fenceTimeouts;
} plz_flip_stats;
plz_flip_stats pleazyng_flip_stats(void);
// Install the renderer's process-lifetime tile table, never a scanout address.
void pleazyng_dv_set_tilemap(const plz_tile_row *map);
int pleazyng_dv_tiled(void);
void pleazyng_dv_request(void);
plz_dv_report pleazyng_dv_status(void);
int pleazyng_dv_claim(void);
// Timed fixed-pattern source. A rehearsal tracks flips without replacing visible pixels.
int pleazyng_dv_bars_active(void);
// Shared carrier for the inline device and the display-owner path.
// The Sony build needs a platform grant for the ICC and display resources.
int pleazyng_dv_bridge_active(void);
int pleazyng_dv_bridge_room(void);
int pleazyng_dv_auto_ready(void);
int pleazyng_dv_auto_start(int width,int height);
// CPU-packed 3840 x 2176 tiled BGRA, rounded to the 2 MiB display alignment.
// Keep one surface for the retired front. A smaller registration also
// limits decode-ahead, so memory pressure never forces two heap carriers.
enum { PLZ_DV_BASE_READY=3, PLZ_DV_READY=5, PLZ_DV_SURFACES=PLZ_DV_READY+1,
       PLZ_DV_BASE_SURFACES=PLZ_DV_BASE_READY+1, PLZ_DV_STRIDE=32*1024*1024 };
enum { PLZ_DV_DIRECT_OFF, PLZ_DV_DIRECT_NEW, PLZ_DV_DIRECT_ATTEMPTED };
void pleazyng_dv_prepare_surfaces(void);
typedef void (*plz_prime_copy)(uint32_t*,const uint32_t*,size_t);
void pleazyng_dv_prime_surface(plz_prime_copy transfer);
int pleazyng_dv_direct_requested(void);
void pleazyng_dv_direct_offer(void *base,int result,unsigned count);
int pleazyng_dv_direct_idle(void);
void pleazyng_dv_direct_flip(int retired);
int pleazyng_dv_bridge_copy(uint64_t marker,uint64_t token,int64_t pts,const plz_output_sample *mode,
    int player,int width,int height,size_t bytes,int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t));
void pleazyng_dv_bridge_retire(uint64_t marker,const plz_output_sample *mode,int (*readEdid)(uint8_t*));
int pleazyng_dv_bars_copy(uint64_t marker,const plz_output_sample *mode,int width,int height,
    size_t bytes,int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t));
void pleazyng_dv_bars_retire(uint64_t marker,const plz_output_sample *after,int (*readEdid)(uint8_t*));
// Only an explicitly armed analyzer test can supply a matching pre-tiled
// surface. The renderer owns the destination, fences and actual flip.
int pleazyng_dv_wire_copy(uint64_t token,int64_t pts,const plz_output_sample *before,
                          int width,int height,size_t bytes,int (*readEdid)(uint8_t*),
                          void (*copy)(const uint32_t*,size_t));
// A probe token alone cannot authorize a carrier. Only ordinary pictures
// count towards compatibility confirmation.
void pleazyng_dv_observe_flip(uint64_t token,int64_t pts);
void pleazyng_dv_revoke(uint64_t token);
// Simulated samples retire on compatibility flips. Analyzer samples also
// require proof that the matching packed surface was copied for this flip.
void pleazyng_dv_sequence_flip(uint64_t token,int64_t pts,uint64_t marker,
                               const plz_output_sample *before,const plz_output_sample *after,int (*readEdid)(uint8_t*));
int pleazyng_dv_observed(void);
uint64_t pleazyng_dv_observed_token(void);
// Only single-layer mapping code may use the profile-bearing entry points.
// A zero profile retains the stricter FEL-only transport contract.
int pleazyng_dv_queue_profile(plz_dv_stream *,uint64_t,const void *,uint16_t *,size_t,int,int,int64_t,int);
// Borrow the decoder's existing slice team for the synchronous packing pass.
// All callbacks finish before this returns. The picture never owns that team.
typedef void (*plz_dv_slice)(void *job,int index,int count);
typedef void (*plz_dv_dispatch)(void *owner,plz_dv_slice slice,void *job,int count);
// Borrow both the source and the worker team. Only the finished raster
// enters the presentation queue. The older owning calls above still consume.
int pleazyng_dv_queue_borrowed(plz_dv_stream *,uint64_t,const void *,const uint16_t *,size_t,
                                int,int,int64_t,int,plz_dv_dispatch,void *);
uint64_t pleazyng_dv_finish_sliced(const void *,const uint16_t *,int,int,int64_t,int,plz_dv_dispatch,void *);
uint64_t pleazyng_dv_finish_profile(const void *,const uint16_t *,int,int,int64_t,int);
uint64_t pleazyng_dv_finish(const void *metadata,const uint16_t *yuv,int width,int height,int64_t pts);
#ifdef __cplusplus
}
#endif
