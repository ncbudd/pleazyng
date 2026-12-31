#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - "$1/video.c" "$tmp/hevc_trial.inc" <<'PY'
from pathlib import Path
import sys
src=Path(sys.argv[1]).read_text()
Path(sys.argv[2]).write_text(src[src.index('static bool takeFrames(Video *v,'):src.index('static void doSeek(')] +
                             src[src.index('static bool openSoftware(Video *v'):src.index('static bool openHardware(')] +
                             'static bool finish(Video *v, bool ok) {\n' +
                             src[src.index('    if (!ok || !takeFrames(v, TAIL_TIMEOUT_NS))'):src.index('static void *decodeThread(')])
PY
cc -std=c11 -O2 -Wall -Wextra -Werror -I"$1" -I"$tmp" console/tests/hevc_service.c \
    $(pkg-config --cflags --libs libavcodec libavutil libavformat) -pthread -o "$tmp/test"
size=160x96
if [[ ${PLZ_HEVC_UHD:-0} == 1 ]]; then size=3840x2160; fi
echo "Testing HEVC recovery at $size"
ffmpeg -nostdin -v error -f lavfi -i "testsrc2=size=$size:rate=24" -frames:v 64 -pix_fmt yuv420p \
    -c:v libx265 -preset ultrafast -x265-params pools=2:frame-threads=2:log-level=error:keyint=16:min-keyint=16:scenecut=0:open-gop=0:bframes=3 -tag:v hvc1 "$tmp/test.mp4"
"$tmp/test" "$tmp/test.mp4"
