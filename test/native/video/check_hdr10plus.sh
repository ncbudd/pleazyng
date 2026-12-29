#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host only. Requires a JDK, Kotlin compiler, FFmpeg with x265 and FFmpeg headers.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
java_home=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")}
platform=$(uname -s | tr '[:upper:]' '[:lower:]')
lib=libdovi_bridge.so
if [[ "$platform" == darwin ]]; then lib=libdovi_bridge.dylib; fi
read -r -a cflags <<< "${FFMPEG_CFLAGS:-$(pkg-config --cflags libavcodec libavutil)}"
read -r -a libs <<< "${FFMPEG_LIBS:-$(pkg-config --libs libavcodec libavutil)}"
native="$root/test/native/video"
android="$root/android/app/src/main"
"${CXX:-c++}" -std=c++17 -pthread -O3 -Wall -Wextra -Werror "$native/hdr10plus_test.cpp" -o test
./test
"${CXX:-c++}" -std=c++17 -pthread -O3 -fPIC -shared -Wall -Wextra -Werror \
  -I"$java_home/include" -I"$java_home/include/$platform" "${cflags[@]}" \
  "$android/cpp/hdr10plus.cpp" "${libs[@]}" -o "$lib"
kotlinc "$android/kotlin/com/edde746/plezy/exoplayer/Hdr10PlusAnalyzer.kt" \
  "$android/kotlin/com/edde746/plezy/exoplayer/DvBitstreamSanitizer.kt" \
  "$native/Hdr10PlusRoundtrip.kt" "$native/Hdr10PlusInputs.kt" -d roundtrip.jar
failures=0
for size in "${@:-320x180}"; do
  [[ $size =~ ^[0-9]+x[0-9]+$ ]] || exit 2
  # Keep the large-picture fixture within small CI hosts' encoder RAM.
  # The smaller fixture separately checks presentation reordering.
  count=24
  export HDR10PLUS_OPEN_GOP=1
  gop=keyint=8:min-keyint=8:scenecut=0:open-gop=1:bframes=3:b-adapt=0:rc-lookahead=4
  if (( ${size%x*} * ${size#*x} > 1920 * 1080 )); then
    export HDR10PLUS_OPEN_GOP=0
    count=4
    gop=keyint=1:bframes=0:rc-lookahead=0
    if [[ ${HDR10PLUS_B_FRAMES:-0} == 1 ]]; then
      count=8
      gop=keyint=8:bframes=1:b-adapt=0:rc-lookahead=2
    fi
  fi
  echo "Checking $size ($gop)"
  ffmpeg -loglevel error -y -filter_threads 1 -f lavfi -i "testsrc2=size=$size:rate=24" \
    -frames:v "$count" -pix_fmt yuv420p10le -c:v libx265 -preset ultrafast \
    -x265-params "pools=none:frame-threads=1:ref=1:$gop:log-level=error:colorprim=9:transfer=16:colormatrix=9" -color_range tv \
    -color_primaries bt2020 -color_trc smpte2084 -colorspace bt2020nc -f hevc chunk.hevc
  # Repeat complete self-contained groups starting at an IDR.
  for ((i = 0; i < 24; i += count)); do cat chunk.hevc; done > clip.hevc
  ffprobe -v error -threads 1 -select_streams v -show_entries packet=pos,size -of csv=p=0 clip.hevc > clip.csv
  ffmpeg -threads 1 -filter_threads 1 -loglevel error -i clip.hevc -threads:v 1 -f framemd5 -y clip.md5
  trials=${HDR10PLUS_TRIALS:-1}
  [[ $trials =~ ^[1-9][0-9]{0,3}$ ]] || exit 2
  passed=0
  for ((trial = 0; trial <= trials; trial++)); do
    args=()
    if (( trial > 0 )); then args=(24 "${HDR10PLUS_CYCLES:-1}"); fi
    # A strict timing miss still produces an HEVC stream. Verify the
    # fallback pixels, retain the failure and measure the rest of the batch.
    # Never accept stale output from the previous invocation.
    rm -f result.hevc
    status=0
    kotlin -J-Djava.library.path=. -classpath roundtrip.jar Hdr10PlusRoundtripKt "${args[@]}" || status=$?
    [[ -s result.hevc ]] || { echo "$size trial $trial produced no output" >&2; exit 1; }
    ffmpeg -threads 1 -filter_threads 1 -loglevel error -i result.hevc -threads:v 1 -f framemd5 -y result.md5
    cmp clip.md5 result.md5
    coverage=allow-fallback
    if (( status == 0 )) && { (( trial == 0 )) || [[ ${HDR10PLUS_STRICT:-0} == 1 || ${HDR10PLUS_CYCLES:-1} != 1 ]]; }; then
      coverage=full
    fi
    python3 "$native/check_hdr10plus_packets.py" result.hevc "$coverage" clip.hevc
    if (( status != 0 )); then
      (( trial > 0 && status == 75 )) || exit "$status"
      echo "$size trial $trial failed with status $status, decoded hashes match" >&2
      failures=$((failures+1))
      continue
    fi
    if [[ $coverage == full ]]; then
      ffprobe -v error -threads 1 -show_frames -of json result.hevc > frames.json
      python3 - "$gop" <<'PY'
import json
import sys
with open('frames.json', encoding='utf-8') as stream:
    frames = json.load(stream)['frames']
assert len(frames) == 24
if 'bframes=0' not in sys.argv[1]:
    assert any(f['pict_type'] == 'B' for f in frames)
for frame in frames:
    messages = [s for s in frame.get('side_data_list', []) if '2094-40' in s['side_data_type']]
    assert len(messages) == 1 and messages[0]['num_windows'] == 1
    assert messages[0]['num_distribution_maxrgb_percentiles'] == 9
PY
    fi
    if (( trial > 0 )); then passed=$((passed+1)); fi
  done
  echo "$size passed $passed/$trials timed trials (strict=${HDR10PLUS_STRICT:-0}, cycles=${HDR10PLUS_CYCLES:-1})"
done
if [[ -n ${HDR10PLUS_P010_FRAMES:-} ]]; then
  kotlin -J-Djava.library.path=. -classpath roundtrip.jar Hdr10PlusRoundtripKt p010 "$HDR10PLUS_P010_FRAMES"
fi
# Report a timing-only failure separately after *all* correctness checks.
if (( failures )); then exit 75; fi
