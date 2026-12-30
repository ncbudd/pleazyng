#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -eo pipefail
. /opt/devkitpro/switch2vars.sh
cd /work/pleazyng
export CFLAGS="-I/work/direct-deps/moonlight-common/enet/include -I/work/direct-deps/steam/mbedtls/include -I/work/direct-deps/steam/opus/include $CPPFLAGS $CFLAGS -D_GNU_SOURCE -DMBEDTLS_PLATFORM_MS_TIME_ALT -D__SWITCH__ -D__SWITCH2__ -I/opt/devkitpro/libounce/include -ffunction-sections -fdata-sections"
export CXXFLAGS="$CFLAGS -fexceptions"
cmake -S console/direct -B /work/direct-build -DCMAKE_SYSTEM_NAME=Generic \
    -DCMAKE_SYSTEM_PROCESSOR=aarch64 -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DCMAKE_C_COMPILER=aarch64-none-elf-gcc -DCMAKE_CXX_COMPILER=aarch64-none-elf-g++ \
    -DDEPS:PATH=/work/direct-deps -DCMAKE_BUILD_TYPE=Release -DPLZ_OUNCE=ON \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DPLEZY_STEAM_DISABLE_OPUS_INTRINSICS=ON
cmake --build /work/direct-build --target pleazyng_direct --parallel 4 -- -k
# Localize this private client stack so curl and SMB can use the devkit's
# mbedTLS ABI independently. Keep libstdc++ and platform imports unresolved.
mapfile -t libs < <(find /work/direct-build -type f -name '*.a' ! -path '*/CMakeFiles/*')
aarch64-none-elf-ld -r -o /work/direct.o --whole-archive "${libs[@]}" --no-whole-archive
# Keep C++ COMDAT definitions externally visible. The final linker coalesces
# template instantiations shared with Watch Together and libstdc++.
aarch64-none-elf-objcopy --wildcard --keep-global-symbol='plz_direct_*' \
    --keep-global-symbol='_Z*' /work/direct.o /work/direct-local.o
aarch64-none-elf-ar rcs /work/player/libdirect.a /work/direct-local.o
