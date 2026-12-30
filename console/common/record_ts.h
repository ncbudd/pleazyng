// SPDX-License-Identifier: GPL-3.0-or-later
// Stream into a temporary file. Only publish complete, framed 188-byte
// MPEG transport packets. A network read can end inside any packet.
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define PLZ_TS_CHUNK 65536u
#define PLZ_TS_LIMIT ((UINT64_C(4095)*1024*1024)/188*188)
typedef struct {
    uint8_t tail[188];
    size_t pending;
    uint64_t bytes;
} PlzTs;

// Destination must have PLZ_TS_CHUNK + 187 bytes. -1 rejects the recording.
static inline int plz_ts_feed(PlzTs *t, const uint8_t *src, size_t n, uint8_t *dest) {
    if(n>PLZ_TS_CHUNK || t->pending>=188 || t->bytes>PLZ_TS_LIMIT)return -1;
    memcpy(dest,t->tail,t->pending);
    memcpy(dest+t->pending,src,n);
    size_t all=t->pending+n;
    size_t full=all-all%188;
    if(full>PLZ_TS_LIMIT-t->bytes)full=(size_t)(PLZ_TS_LIMIT-t->bytes);
    for(size_t i=0;i<full;i+=188) {
        unsigned af=(dest[i+3]>>4)&3;
        if(dest[i]!=0x47 || !af || (dest[i+3]&0xc0) ||
           (af==2 && dest[i+4]!=183) || (af==3 && dest[i+4]>182))return -1;
    }
    t->bytes+=full;
    t->pending=t->bytes==PLZ_TS_LIMIT?0:all-full;
    memcpy(t->tail,dest+full,t->pending);
    return (int)full;
}
static inline int plz_ts_ready(const PlzTs *t) {
    return t->bytes>=188*5 && t->bytes<=PLZ_TS_LIMIT && t->bytes%188==0;
}
