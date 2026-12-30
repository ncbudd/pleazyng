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
gcc -std=gnu11 "${flags[@]}" -pthread ps5/tests/videoout_snapshot.c \
    "$player/pp/src/pp_playback.c" "$player/pp/src/pp_clock.c" -Wl,--gc-sections -lm -o "$tmp/snapshot"
"$tmp/snapshot"
gcc -std=gnu11 "${flags[@]}" -c ps5/tests/videoout_wire.c -o "$tmp/port.o"
gcc -std=gnu11 "${flags[@]}" -c "$player/addons/src/cJSON.c" -o "$tmp/json.o"
g++ -std=c++17 "${flags[@]}" -pthread ps5/tests/videoout_wire.cpp "$tmp/port.o" "$tmp/json.o" \
    "$ff/libavutil/libavutil.a" -Wl,--gc-sections -lm -o "$tmp/wire"
(cd "$tmp" && PS5_TEST_CONTROLLER_BARS=1 ./wire && ./wire)
# Cross-check actual RGB from both PS5 framebuffers against the independently
# captured Linux KMS diagnostic. Include the whole raster, not just metadata.
(cd "$tmp" && sha256sum -c - <<'BARS'
4f37cb2eab235a1cd1cf2dd498d4775aab5ad658b891d3f48a61c80552ce78ef  bars-first.rgb
5094c38c97ae24ffafe70eb76ba409e73a4ab2509677257ccb0361874f7bc616  bars-steady.rgb
BARS
)
python3 -B scripts/check_hdmi_capture.py "$tmp/virtual.jsonl" --mode standard-dv \
    --refresh 60000/1001 --fps 24000/1001 --seconds 1 --require-islands \
    --carrier-prefixes "$tmp/virtual.rgb" --probe "$tmp/virtual-probe.json"
python3 -B ps5/hdmi/vendor_path.py reference "$tmp/virtual-probe.json"
python3 -B ps5/hdmi/vendor_path.py sequence "$tmp/sequence.json"
python3 -B ps5/hdmi/vendor_path.py scanout "$tmp/analyzer.json" --rgb "$tmp/analyzer.rgb"
python3 -B ps5/hdmi/vendor_path.py burst "$tmp/burst.json" --rgb - < "$tmp/burst.rgb"
python3 -B ps5/hdmi/vendor_path.py record "$tmp/stream.jsonl" --rgb "$tmp/burst.rgb"
python3 -B ps5/hdmi/vendor_path.py burst "$tmp/burst.json" --index "$tmp/stream.jsonl"
python3 -B - "$tmp" <<'PY'
import json
import time
from pathlib import Path
import sys
from ps5.hdmi.vendor_path import burst, scanout
root = Path(sys.argv[1])
sequence = json.loads((root / "burst.json").read_text())["dvSequence"]
capture = root / "burst.rgb"
from scripts.ps5_hdmi_capture import VideoGuard, live_frame
guard = VideoGuard()
with capture.open("rb", buffering=0) as stream:
    for sample in sequence["samples"]:
        picture = live_frame(stream.fileno(), time.monotonic() + 5, video=True)
        guard.observe(picture)
        assert picture[0] == sample["rasterRgbCrc32"]
assert guard.wait() == 24 and guard.changes == 24
# Independently recover metadata from full scanouts and match the C++
# playback report through wraparound. No display hardware is involved.
from check_hdmi_capture import CarrierSequence
with capture.open("rb") as stream:
    carrier = CarrierSequence(stream)
    for index in range(24):
        stream.seek(index * 3840 * 2160 * 3)
        carrier.read(index, False)
    assert carrier.changes == 23
    assert carrier.crc == int((root / "retired.crc").read_text())
with capture.open("rb") as stream, (root / "rows.rgb").open("w+b") as rows:
    rows.write(stream.read(3840 * 4 * 3))
    stream.seek(3840 * 1080 * 3)
    rows.write(stream.read(3840 * 3))
    rows.seek(0)
    assert live_frame(rows.fileno(), time.monotonic() + 2, True, True)[1] == 0

index = root / "stream.jsonl"
data = index.read_bytes()
assert len(data) < 4096
for invalid in (data[:-1], data[:-90], data + b"x", data.replace(b"raster", b"Raster", 1)):
    index.write_bytes(invalid)
    try:
        burst(dict(schema=1, dvSequence=sequence), index=index)
    except ValueError:
        continue
    raise AssertionError("accepted a damaged capture index")
def refuse_burst(**changes):
    try:
        burst(dict(schema=1, dvSequence=dict(sequence, **changes)), capture)
    except ValueError:
        return
    raise AssertionError("false-positive analyzer sequence")
refuse_burst(simulation=True)
refuse_burst(status="Cancelled")
refuse_burst(stableTiming=23)
refuse_burst(dolbyVsifSubmitted=True)
frames = sequence["samples"]
for field in ("pts", "carrierMarker", "rasterRgbCrc32", "prefixRgbCrc32"):
    changed = dict(frames[0], **{field: frames[1][field]})
    refuse_burst(samples=[changed, *frames[1:]])
with capture.open("r+b") as stream:
    stream.seek(3840 * 2160 * 3 - 1)
    last = stream.read(1)
    stream.seek(-1, 1)
    stream.write(bytes([last[0] ^ 1]))
refuse_burst()
raw = root / "analyzer.rgb"
probe = json.loads((root / "analyzer.json").read_text())
def reject(data):
    try:
        scanout(data, raw)
    except ValueError:
        return
    raise AssertionError("false-positive analyzer match")
reject(json.loads((root / "virtual-probe.json").read_text()))
reject(dict(probe, simulated=True))
for change in (dict(carrierMarker="0"), dict(compatibilityMarker="1"), dict(analyzerStatus="Link changed"),
               dict(afterFlip=dict(probe["videoOutLink"]["afterFlip"], depth=0))):
    reject(dict(probe, videoOutLink=dict(probe["videoOutLink"], **change)))
picture = raw.read_bytes()
with raw.open("r+b") as stream:
    stream.seek(-1, 2)
    stream.write(bytes([picture[-1] ^ 1]))
reject(probe)
with raw.open("ab") as stream:
    stream.write(picture)
    stream.write(picture)
out = scanout(probe, raw)
assert (out["firstFrame"], out["lastFrame"]) == (1, 2) and not out["hardwareVerified"]
with raw.open("ab") as stream:
    stream.write(b"x")
reject(probe)
PY
# The readbacks include 24 uncompressed 4K frames. Release this temporary
# storage before starting the decoder, especially on tmpfs build hosts.
rm -f -- "$tmp"/*.rgb
if [[ -n ${PS5_DV_KIT:-} ]]; then
    : "${PS5_FEL_CLIP:=$PS5_DV_KIT/synthetic-p7-fel.mp4}"
fi
if [[ -n ${PS5_FEL_CLIP:-} ]]; then
    # Compare with the production transmitter against a separate Linux
    # process acting as the controller, with no physical devices involved.
    icc_movie(){
        if [[ $(uname -s) == Linux ]]; then
            PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 PS5_TEST_ICC=1 "$@"
        fi
    }
    query_flags=()
    if [[ -n ${PS5_LINUX_PATCH:-} ]]; then
        python3 -B ps5/hdmi/emulate.py "$PS5_LINUX_PATCH" --query-object "$tmp/query.o"
        query_flags=(-DPLZ_QUERY_REFERENCE "$tmp/query.o")
    fi
    query_movie(){
        if (( ${#query_flags[@]} )); then
            PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 PS5_TEST_QUERY=1 "$@"
            PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 PS5_TEST_QUERY=1 PS5_TEST_HDMI14=1 PS5_NATIVE_MAIN10=1 "$@"
        fi
    }
    # Use the host demuxer and matching decoder together. The minimal
    # pinned archive above only includes the elementary-stream decoder.
    pkg-config --atleast-version=59 libavutil
    read -ra media <<< "$(pkg-config --cflags --libs libavformat libavcodec libavutil)"
    native_flags=(-DPLZ_TEST_MAIN10 -I"$player/pp/include")
    gcc -std=gnu11 -O2 -pthread "${native_flags[@]}" -c tools/dv-engine/ps5_fel_smoke.c "${media[@]}" -o "$tmp/fel.o"
    g++ -std=c++17 -O2 -pthread -I"$player/include" ps5/tests/videoout_fel.cpp \
        "${query_flags[@]}" "$tmp/port.o" "$tmp/fel.o" "${media[@]}" -Wl,--gc-sections -o "$tmp/fel-wire"
    "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_COMPARE_RASTERS="$tmp/analyzer.crc" PS5_ANALYZER_SEQUENCE=1 "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_COMPARE_RASTERS="$tmp/analyzer.crc" PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_ROWS="$tmp/movie.rows" \
        "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_COMPARE_RASTERS="$tmp/analyzer.crc" PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 \
        "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_BRIDGE_VIDEO=1 PS5_REHEARSE_VIDEO=1 PS5_DIRECT_VIDEO=1 "$tmp/fel-wire" "$PS5_FEL_CLIP"
    # Compare the native surface consumer with the same planar reference.
    PS5_NATIVE_MAIN10=1 PS5_COMPARE_RASTERS="$tmp/analyzer.crc" PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 \
        "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_COMPARE_RASTERS="$tmp/analyzer.crc" query_movie "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_COMPARE_RASTERS="$tmp/analyzer.crc" icc_movie "$tmp/fel-wire" "$PS5_FEL_CLIP"
    PS5_BRIDGE_TIMED=1 PS5_BRIDGE_PACED=1 icc_movie "$tmp/fel-wire" "$PS5_FEL_CLIP" --cycles 1
    PS5_LATE_OFFER=1 PS5_BRIDGE_TIMED=1 PS5_BRIDGE_PACED=1 icc_movie "$tmp/fel-wire" "$PS5_FEL_CLIP" --cycles 1
    python3 -B scripts/emulate_ps5_hdmi_video.py "$tmp/movie.rows"
    if [[ -n ${PS5_DV_KIT:-} ]]; then
        gcc -std=gnu11 -O2 -pthread "${native_flags[@]}" -c tools/dv-engine/ps5_p8_smoke.c "${media[@]}" -o "$tmp/single.o"
        g++ -std=c++17 -O2 -pthread -I"$player/include" ps5/tests/videoout_fel.cpp \
            "${query_flags[@]}" "$tmp/port.o" "$tmp/single.o" "${media[@]}" -Wl,--gc-sections -o "$tmp/single-wire"
        if [[ -n ${PS5_DV_PACED:-} ]]; then
            PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_TIMED=1 PS5_DIRECT_VIDEO=1 PS5_BRIDGE_PACED=1 \
                "$tmp/fel-wire" "$PS5_DV_KIT/Profile-7-FEL-10s.mp4" --cycles 10
        fi
        for spec in synthetic-p7-mel:7:6 Profile-8.1:8:1 Profile-8.2:8:2 Profile-8.4:8:4 Profile-8.4-DVB:8:4; do
            IFS=: read -r name profile ccid <<< "$spec"
            clip="$PS5_DV_KIT/$name.mp4"
            echo "Checking $name on simulated VideoOut"
            PS5_COMPARE_RASTERS="$tmp/$name.crc" PS5_ANALYZER_SEQUENCE=1 \
                "$tmp/single-wire" "$clip" --first-cycle | tee "$tmp/profile.log"
            grep -Fxq "Profile $profile CCID $ccid, 24 virtual flips, hardware unverified" "$tmp/profile.log"
            PS5_COMPARE_RASTERS="$tmp/$name.crc" PS5_BRIDGE_VIDEO=1 \
                "$tmp/single-wire" "$clip" --first-cycle
            PS5_COMPARE_RASTERS="$tmp/$name.crc" PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 \
                "$tmp/single-wire" "$clip" --first-cycle
            PS5_BRIDGE_VIDEO=1 PS5_REHEARSE_VIDEO=1 PS5_DIRECT_VIDEO=1 \
                "$tmp/single-wire" "$clip" --first-cycle
            PS5_NATIVE_MAIN10=1 PS5_COMPARE_RASTERS="$tmp/$name.crc" PS5_BRIDGE_VIDEO=1 PS5_DIRECT_VIDEO=1 \
                "$tmp/single-wire" "$clip" --first-cycle
            PS5_COMPARE_RASTERS="$tmp/$name.crc" query_movie "$tmp/single-wire" "$clip" --first-cycle
            PS5_COMPARE_RASTERS="$tmp/$name.crc" icc_movie "$tmp/single-wire" "$clip" --first-cycle
            if [[ $profile == 7 ]]; then clip="$PS5_DV_KIT/Profile-7-MEL-10s.mp4"; fi
            if [[ -n ${PS5_DV_TIMED:-} ]]; then
                PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_TIMED=1 PS5_DIRECT_VIDEO=1 \
                    "$tmp/single-wire" "$clip" --timed
            fi
            if [[ -n ${PS5_DV_PACED:-} ]]; then
                PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_TIMED=1 PS5_DIRECT_VIDEO=1 PS5_BRIDGE_PACED=1 \
                    "$tmp/single-wire" "$clip" --timed
            fi
        done
        # These two fixtures have identical coded pictures and RPU. The
        # alternative transfer SEI must produce the same packed raster.
        cmp "$tmp/Profile-8.4.crc" "$tmp/Profile-8.4-DVB.crc"
    fi
    if [[ -n ${PS5_FEL_LONG_CLIP:-} ]]; then
        PS5_BRIDGE_TIMED=1 icc_movie "$tmp/fel-wire" "$PS5_FEL_LONG_CLIP" --cycles 120
        PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_TIMED=1 PS5_DIRECT_VIDEO=1 PS5_REHEARSE_VIDEO=1 \
            "$tmp/fel-wire" "$PS5_FEL_LONG_CLIP" --cycles 120
        PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_TIMED=1 PS5_DIRECT_VIDEO=1 "$tmp/fel-wire" "$PS5_FEL_LONG_CLIP" --cycles 120
        if [[ -n ${PS5_DV_PACED:-} ]]; then
            PS5_BRIDGE_VIDEO=1 PS5_BRIDGE_TIMED=1 PS5_DIRECT_VIDEO=1 PS5_BRIDGE_PACED=1 \
                "$tmp/fel-wire" "$PS5_FEL_LONG_CLIP" --cycles 120
            PS5_BRIDGE_TIMED=1 PS5_BRIDGE_PACED=1 icc_movie "$tmp/fel-wire" "$PS5_FEL_LONG_CLIP" --cycles 120
        fi
    fi
fi
