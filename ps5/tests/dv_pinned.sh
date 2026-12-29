#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Test the actual generated decoder against the console's FFmpeg ABI.
# The distribution libavcodec can omit the private parser and L8 lengths.
set -euo pipefail
cd "$(dirname "$0")/../.."
player=$(realpath "$1")
archive=$(realpath "$2")
expected=$(python3 -c 'import json; print(json.load(open("ps5/lock.json"))["ffmpeg_sha256"])')
[[ $(sha256sum "$archive" | cut -d' ' -f1) == "$expected" ]] || { echo 'FFmpeg source mismatch' >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
ff="$tmp/ffmpeg"
mkdir "$ff"
tar -xJf "$archive" --strip-components=1 -C "$ff"
python3 -B ps5/dv_lengths.py "$ff"
jobs=$(nproc)
if ((jobs>6)); then jobs=6; fi
(
  cd "$ff"
  asm=()
  if ! command -v nasm >/dev/null; then asm=(--disable-x86asm); fi
  ./configure "${asm[@]}" --disable-everything --disable-debug --disable-doc \
    --disable-network --disable-avdevice --disable-avfilter --disable-autodetect \
    --disable-programs --enable-demuxer=mov --enable-protocol=file --disable-swresample --enable-decoder=hevc --enable-parser=hevc
  make -j"$jobs" libavformat/libavformat.a libavcodec/libavcodec.a libavutil/libavutil.a libswscale/libswscale.a
)
flags=(-I"$player" -I"$ff" -I"$player/media/include" -I"$player/pp/include" -I"$player/include"
       -pthread -O2 -ffunction-sections -fdata-sections)
libs=("$ff"/{libswscale/libswscale,libavcodec/libavcodec,libavutil/libavutil}.a -lm -lz -Wl,--gc-sections)
gcc -std=gnu11 "${flags[@]}" -c "$player/media/src/evo_vdec_ffmpeg.c" -o "$tmp/decoder.o"
# Check the installed pane adapters against the generated player and the
# actual app-module decoder declarations before starting the cross-build.
gcc -std=gnu11 "${flags[@]}" -DEVO_APP_MODULE -fsyntax-only "$player/media/src/evo_vdec_native.c"
gcc -std=gnu11 "${flags[@]}" -fsyntax-only "$player/media/src/evo_demux.c"
gcc -std=gnu11 "${flags[@]}" -fsyntax-only "$player/media/src/evo_playback.c"
gcc -std=gnu11 "${flags[@]}" ps5/tests/dv_lookahead.c -o "$tmp/ahead"
"$tmp/ahead"
gcc -std=gnu11 "${flags[@]}" -DEVO_APP_MODULE ps5/tests/dv_native_tail.c "${libs[@]}" -o "$tmp/tail"
"$tmp/tail"
gcc -std=gnu11 "${flags[@]}" "$player/media/src/evo_dovi.c" ps5/tests/dv_single_layer.c \
  "${libs[@]}" -o "$tmp/single"
"$tmp/single"
g++ -std=c++17 "${flags[@]}" ps5/tests/dv_output.cpp "${libs[@]}" -o "$tmp/output"
"$tmp/output"
bash ps5/tests/videoout_wire.sh "$player" "$ff"
bash ps5/tests/dv_movies.sh "$player" "$ff"
if [[ -n ${PS5_LINUX_PATCH:-} ]]; then
  python3 -B ps5/hdmi/emulate.py "$PS5_LINUX_PATCH" --ffmpeg "$ff"
fi
g++ -std=c++17 "${flags[@]}" -c ps5/tests/dv_transport.cpp -o "$tmp/transport.o"
gcc -std=gnu11 "${flags[@]}" ps5/tests/fel.c "$tmp/transport.o" "${libs[@]}" -lstdc++ -o "$tmp/fel"
ffmpeg -nostdin -v error -f lavfi -i "color=gray:s=64x64:r=24" -frames:v 1 -c:v libx265 \
  -x265-params 'pools=1:frame-threads=1:log-level=error' -f hevc "$tmp/el.hevc"
"$tmp/fel" "$tmp/el.hevc"
