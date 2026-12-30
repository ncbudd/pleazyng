// SPDX-License-Identifier: GPL-3.0-or-later
#include <switch.h>
#include <mbedtls/entropy.h>
int mbedtls_hardware_poll(void *ctx,unsigned char *out,size_t length,size_t *written) {
    (void)ctx;
    *written=0;
    if(R_FAILED(csrngInitialize()))return MBEDTLS_ERR_ENTROPY_SOURCE_FAILED;
    Result rc=csrngGetRandomBytes(out,length);
    csrngExit();
    if(R_FAILED(rc))return MBEDTLS_ERR_ENTROPY_SOURCE_FAILED;
    *written=length;
    return 0;
}

#include <mbedtls/platform_time.h>
mbedtls_ms_time_t mbedtls_ms_time(void) {
    return (mbedtls_ms_time_t)(armTicksToNs(armGetSystemTick())/1000000);
}
