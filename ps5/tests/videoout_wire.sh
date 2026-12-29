#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Arguments are the prepared player and the configured, pinned FFmpeg tree.
set -euo pipefail
player=$(realpath "$1")
ff=$(realpath "$2")
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
flags=(-I"$player" -I"$player/include" -I"$player/media/include" -I"$player/pp/include"
       -I"$player/shaders/agc" -I"$player/addons/include" -I"$ff"
       -O2 -ffunction-sections -fdata-sections)
gcc -std=gnu11 "${flags[@]}" -c ps5/tests/videoout_wire.c -o "$tmp/port.o"
gcc -std=gnu11 "${flags[@]}" -c "$player/addons/src/cJSON.c" -o "$tmp/json.o"
g++ -std=c++17 "${flags[@]}" -pthread ps5/tests/videoout_wire.cpp "$tmp/port.o" "$tmp/json.o" \
    "$ff/libavutil/libavutil.a" -Wl,--gc-sections -lm -o "$tmp/wire"
(cd "$tmp" && ./wire)
python3 -B scripts/check_hdmi_capture.py "$tmp/virtual.jsonl" --mode standard-dv \
    --refresh 60000/1001 --fps 24000/1001 --seconds 1 --require-islands \
    --carrier-prefixes "$tmp/virtual.rgb" --probe "$tmp/virtual-probe.json"
python3 -B ps5/hdmi/vendor_path.py reference "$tmp/virtual-probe.json"
python3 -B ps5/hdmi/vendor_path.py sequence "$tmp/sequence.json"
