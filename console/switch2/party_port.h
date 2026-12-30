// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    int64_t duration,position,seek;
    int speed,paused,loading;
    char note[192];
} PlzPartyFrame;
int plz_party_begin(const char *name,const char *choice,const char *title,int64_t duration);
void plz_party_end(void);
int plz_party_tick(PlzPartyFrame *f);
#ifdef __cplusplus
}
#endif
