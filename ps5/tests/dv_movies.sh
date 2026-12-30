#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Use the same patched FFmpeg headers and libraries for the entire pipeline.
# The system ffmpeg only remuxes the optional repeated stress input.
set -euo pipefail
player=$(realpath "$1")
ff=$(realpath "$2")
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
flags=(-I"$player" -I"$player/include" -I"$player/media/include" -I"$player/pp/include"
       -I"$player/shaders/agc" -I"$player/addons/include" -I"$ff"
       -O2 -pthread -ffunction-sections -fdata-sections)
query=()
source_patch=${PS5_LINUX_PATCH:-}
if [[ -z "$source_patch" && ${GITHUB_ACTIONS:-} == true && ${GITHUB_EVENT_NAME:-} == push &&
      -n ${RUNNER_TEMP:-} && -f "$RUNNER_TEMP/ps5-display-reference.patch" ]]; then
    source_patch="$RUNNER_TEMP/ps5-display-reference.patch"
fi
if [[ -n "$source_patch" ]]; then
    python3 -B ps5/hdmi/emulate.py "$source_patch" --query-object "$tmp/query.o"
    flags+=(-DPLZ_QUERY_REFERENCE)
    query=("$tmp/query.o")
fi
gcc -std=gnu11 "${flags[@]}" -c ps5/tests/videoout_wire.c -o "$tmp/port.o"
g++ -std=c++17 "${flags[@]}" -c ps5/tests/videoout_fel.cpp -o "$tmp/wire.o"
for src in fel p8; do
    gcc -std=gnu11 "${flags[@]}" -DPLZ_TEST_MAIN10 -c "tools/dv-engine/ps5_${src}_smoke.c" -o "$tmp/$src.o"
    g++ -pthread "$tmp"/{wire,port}.o "$tmp/$src.o" "${query[@]}" \
        "$ff"/{libavformat/libavformat,libavcodec/libavcodec,libavutil/libavutil}.a \
        -Wl,--gc-sections -lz -lm -o "$tmp/$src"
done
clips=ps5/tests/fixtures
export PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 PS5_TEST_ICC=1
# A caller's environment must not silently select the same layout twice.
unset PS5_NATIVE_MAIN10 PS5_VARIABLE_LOAD PS5_TEST_QUERY PS5_TEST_HDMI14
fel=$clips/synthetic-p7-fel.mp4
if (( ${#query[@]} )); then
    # Compare the managed transaction path with both real surface formats.
    env -u PS5_TEST_ICC PS5_TEST_QUERY=1 PS5_BRIDGE_ROWS="$tmp/standard.rows" "$tmp/fel" "$fel"
    env -u PS5_TEST_ICC PS5_TEST_QUERY=1 PS5_TEST_HDMI14=1 PS5_NATIVE_MAIN10=1 \
        PS5_BRIDGE_ROWS="$tmp/legacy.rows" "$tmp/fel" "$fel"
    cmp "$tmp/standard.rows" "$tmp/legacy.rows"
fi
PS5_BRIDGE_TIMED=1 PS5_BRIDGE_PACED=1 "$tmp/fel" "$fel" --cycles 1
PS5_LATE_OFFER=1 PS5_NATIVE_MAIN10=1 PS5_BRIDGE_TIMED=1 PS5_BRIDGE_PACED=1 "$tmp/fel" "$fel" --cycles 1
for spec in synthetic-p7-mel:7:6 Profile-8.1:8:1 Profile-8.2:8:2 Profile-8.4:8:4 Profile-8.4-DVB:8:4; do
    IFS=: read -r name profile id <<< "$spec"
    echo "Checking $name through the pinned decoder and simulated ICC"
    PS5_BRIDGE_ROWS="$tmp/$name.rows" "$tmp/p8" "$clips/$name.mp4" --first-cycle | tee "$tmp/summary"
    grep -Fxq "Profile $profile CCID $id, 24 virtual flips, hardware unverified" "$tmp/summary"
    PS5_NATIVE_MAIN10=1 PS5_BRIDGE_ROWS="$tmp/native.rows" "$tmp/p8" "$clips/$name.mp4" --first-cycle
    cmp "$tmp/$name.rows" "$tmp/native.rows"
    if (( ${#query[@]} )); then
        env -u PS5_TEST_ICC PS5_TEST_QUERY=1 PS5_TEST_HDMI14=1 PS5_NATIVE_MAIN10=1 \
            PS5_BRIDGE_ROWS="$tmp/legacy.rows" "$tmp/p8" "$clips/$name.mp4" --first-cycle
        cmp "$tmp/$name.rows" "$tmp/legacy.rows"
    fi
done
cmp "$tmp/Profile-8.4.rows" "$tmp/Profile-8.4-DVB.rows"

if [[ ${PS5_FEL_SOAK:-0} == 1 ]]; then
    ffmpeg -nostdin -v error -stream_loop 119 -i "$fel" -map 0:v:0 -c copy \
        -strict unofficial -tag:v hvc1 -video_track_timescale 24000 "$tmp/long.mp4"
    layouts=(planar padded-main10)
    if (( ${#query[@]} )); then layouts+=(managed-variable-main10); fi
    for layout in "${layouts[@]}"; do
        echo "Paced 4K FEL with $layout surfaces"
        extra=()
        if [[ $layout == padded-main10 ]]; then extra=(PS5_NATIVE_MAIN10=1); fi
        if [[ $layout == managed-variable-main10 ]]; then
            extra=(-u PS5_TEST_ICC PS5_NATIVE_MAIN10=1 PS5_TEST_QUERY=1 PS5_VARIABLE_LOAD=1)
        fi
        env "${extra[@]}" PS5_BRIDGE_TIMED=1 PS5_BRIDGE_PACED=1 \
            "$tmp/fel" "$tmp/long.mp4" --cycles 120 2>&1 | tee "$tmp/$layout.report"
        python3 - "$tmp/$layout.report" "$layout" <<'PY'
import json, os, pathlib, sys
lines = pathlib.Path(sys.argv[1]).read_text().splitlines()
layout = sys.argv[2]
native = [line for line in lines if "padded native Main10 surfaces checked" in line]
if native != (["2880 padded native Main10 surfaces checked"] if layout != "planar" else []):
    raise SystemExit(f"FEL decoder surface mismatch for {layout}")
data, = [json.loads(line) for line in lines if line.startswith("{")]
variable = layout == "managed-variable-main10"
if data["managedQuery"] is not variable or data["producerStalls"] != (119 if variable else 0):
    raise SystemExit(f"Wrong controller or interruption count for {layout}")
if data["pacedPictures"] != 2880 or data["hardwareVerified"] is not False:
    raise SystemExit("Incomplete FEL presentation trace")
if (sum(data[name] for name in ("producerMisses", "wakeMisses", "flipMisses")) != data["missedNextPts"]
        or data["producerMisses"] > data["notReadyAtPts"]):
    raise SystemExit("Inconsistent FEL deadline attribution")
if data["missedNextPts"] or data["notReadyAtPts"]:
    print(f"::warning::4K FEL ({layout}) missed host deadlines. Inspect the presentation counters.")
if "GITHUB_STEP_SUMMARY" in os.environ:
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as output:
        print(f"### 4K FEL ({layout}) at 24000/1001 fps with simulated VideoOut", file=output)
        print("    " + json.dumps(data, sort_keys=True), file=output)
PY
    done
fi
