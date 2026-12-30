// SPDX-License-Identifier: GPL-3.0-or-later
// In-process interface for a platform that owns the active HDMI controller.
// No path, external command, memory address or Sony function name is inferred.
#pragma once
#include "videoout_mode.h"
#ifdef __cplusplus
extern "C" {
#endif
enum {
    PLZ_OWNER_ABI=1, PLZ_OWNER_FLAVA3=1, PLZ_OWNER_RGB8=2, PLZ_OWNER_FULL=4,
    PLZ_OWNER_FIXED_TMDS=8, PLZ_OWNER_SDR=16, PLZ_OWNER_NO_DITHER=32,
    PLZ_OWNER_NO_SCALE=64, PLZ_OWNER_NO_CSC=128, PLZ_OWNER_NO_OVERLAY=256,
    PLZ_OWNER_REQUIRED=511
};
typedef struct {
    uint64_t generation;
    uint32_t properties,vic,edid_bytes;
    uint8_t edid[512]; // normalized, checksummed, no block count prefix
} plz_dv_snapshot;
typedef struct {
    uint32_t version,bytes;
    void *context;
    // Zero on success. Inspect must not change the mode or acquire a lease.
    // Return -EAGAIN or -EBUSY while settling for bounded renderer retries.
    int (*inspect)(void *,int32_t video_handle,plz_dv_snapshot *);
    // Nonblocking. Atomically check the generation and exclude other users.
    int (*claim)(void *,uint64_t generation);
    // Driver-managed ICC framing. See dv_icc.hpp for buffer contracts.
    int (*query)(void *,uint64_t,uint8_t *,uint8_t *,unsigned);
    // Queue normal display restoration. Zero requires a fresh modeset.
    void (*restore)(void *,uint64_t,int clean);
} plz_dv_owner;

// Install once. Callbacks and context live until player shutdown. Only
// invalidate may be called synchronously from a driver callback.
int pleazyng_dv_bind_videoout(const plz_dv_owner *);
void pleazyng_dv_invalidate_videoout(uint64_t generation);
void pleazyng_dv_refresh_videoout(void);
// Renderer only. The samples below come from the application's open port.
// Tick once per render boundary. True stays latched until poll.
int pleazyng_dv_owner_requested(void);
void pleazyng_dv_poll_owner(int32_t handle,const plz_output_sample *,int (*read_edid)(uint8_t *));
int pleazyng_dv_allow_modeset(void);
void pleazyng_dv_close_videoout(void);
#ifdef __cplusplus
}
#endif
