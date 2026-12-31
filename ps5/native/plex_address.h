// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <string.h>

// A directly entered PMS has a single TLS origin. Never interpret a path,
// userinfo, fragment or query as part of the address, even after restore.
static inline int plz_pms_address(const char *base) {
    if (!base || strncmp(base,"https://",8) || strlen(base)>=256) return 0;
    const char *host=base+8;
    const char *end=host+strspn(host,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-");
    if (*host=='[') {
        const char *close=host+1+strspn(host+1,"0123456789abcdefABCDEF:.");
        if (close<=host+2 || *close!=']' || !memchr(host,':',(size_t)(close-host))) return 0;
        end=close+1;
    } else if (end==host || *host=='.' || end[-1]=='.' || strstr(host,"..")) return 0;
    if (!*end) return 1;
    if (*end++!=':' || !*end || strlen(end)>5) return 0;
    unsigned port=0;
    for (;*end;++end) {
        if (*end<'0' || *end>'9') return 0;
        port=port*10+(unsigned)(*end-'0');
    }
    return port>0 && port<=65535;
}

static inline int plz_pms_secret(const char *value) {
    return value && strlen(value)<512 &&
        !value[strspn(value,"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ._~-")];
}
