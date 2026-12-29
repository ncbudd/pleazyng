#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the same PS5 KMS signal test independently of Flutter and libmpv.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
read -ra wayland <<< "${WAYLAND_CFLAGS:-$(pkg-config --cflags wayland-client)}"
read -ra drm <<< "$(pkg-config --cflags libdrm)"
read -ra libs <<< "$(pkg-config --libs wayland-client)"
"${CC:-cc}" -O2 "${wayland[@]}" -c runner/wayland/drm-lease-v1-protocol.c -o "$work/protocol.o"
"${CXX:-c++}" -O2 -std=c++17 -pthread -Irunner/mpv -Irunner/wayland "${drm[@]}" "${wayland[@]}" \
    packaging/ps5-check.cc runner/mpv/{drm_atomic_presenter,drm_dv_connector,drm_standard_dv_output,standard_dv_carrier,standard_dv_frame,wayland_drm_lease}.cc \
    "$work/protocol.o" "${libs[@]}" -o "$work/check"
install -m755 "$work/check" "${1:?Supply the absolute path for pleazyng-ps5-check}"
