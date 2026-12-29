#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Test real connector structures and Wayland messages using simulated sinks.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$root/linux/runner/mpv"
read -r -a drm <<< "${DRM_CFLAGS:-$(pkg-config --cflags libdrm)}"
read -r -a wayland <<< "${WAYLAND_CFLAGS:-$(pkg-config --cflags wayland-client wayland-server)}"
read -r -a libs <<< "${WAYLAND_LIBS:-$(pkg-config --libs wayland-client wayland-server)}"
compile=("${CXX:-c++}" -std=c++17 -O2 -Wall -Wextra -Werror -pthread "${drm[@]}")
"${compile[@]}" drm_dv_connector.cc drm_dv_connector_test.cc -o "$work/connector"
"$work/connector"
"${compile[@]}" standard_dv_carrier.cc standard_dv_frame.cc standard_dv_carrier_test.cc -o "$work/carrier"
"$work/carrier"
"${compile[@]}" drm_atomic_presenter.cc drm_standard_dv_output.cc standard_dv_frame.cc standard_dv_carrier.cc \
  drm_atomic_presenter_test.cc -o "$work/atomic"
"$work/atomic"
"${CC:-cc}" "${wayland[@]}" -I../wayland -c ../wayland/drm-lease-v1-protocol.c -o "$work/lease.o"
"${compile[@]}" "${wayland[@]}" -I../wayland wayland_drm_lease.cc wayland_drm_lease_test.cc \
  drm_standard_dv_output.cc standard_dv_carrier.cc standard_dv_frame.cc \
  drm_dv_connector.cc drm_atomic_presenter.cc "$work/lease.o" "${libs[@]}" -o "$work/lease"
"$work/lease"
python3 -B "$root/scripts/test_hdmi_capture.py"
python3 -B "$root/scripts/test_ps5_hdmi_capture.py"
