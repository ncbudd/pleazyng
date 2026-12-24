// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
enum {
    PLZ_DV_IDLE, PLZ_DV_ARMED, PLZ_DV_PROCESSING, PLZ_DV_NO_MEMORY,
    PLZ_DV_NO_PAIR, PLZ_DV_UNSUPPORTED_METADATA, PLZ_DV_INVALID_FRAME,
    PLZ_DV_PACKED
};
typedef struct { int state,width,height,packets; } plz_dv_report;
void pleazyng_dv_request(void);
plz_dv_report pleazyng_dv_status(void);
int pleazyng_dv_claim(void);
void pleazyng_dv_finish(const void *metadata,const uint16_t *yuv,int width,int height,int64_t pts);
#ifdef __cplusplus
}
#endif
