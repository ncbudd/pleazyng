#!/usr/bin/env bash
# Run on Ubuntu in CI. Execute these Linux ABI probes in the FreeBSD guest.
set -euo pipefail
dest="$RUNNER_TEMP/video-tests"
mkdir -p "$dest"
tool=dovi_tool-2.3.5-x86_64-unknown-linux-musl.tar.gz
curl -fsSL --retry 4 "https://github.com/quietvoid/dovi_tool/releases/download/2.3.5/$tool" -o "$RUNNER_TEMP/$tool"
echo "4b4aec111b84c2784a39468d5c23261a54c3acd33dd6a46bcc1572bc46318f87  $RUNNER_TEMP/$tool" | sha256sum -c -
mkdir -p "$RUNNER_TEMP/dovi"
tar xzf "$RUNNER_TEMP/$tool" -C "$RUNNER_TEMP/dovi"
encoder=$(find "$RUNNER_TEMP/dovi" -type f -name dovi_tool -print -quit)
test -x "$encoder"
python3 tools/dv-engine/generate_synthetic_p8.py "$dest/p81.mp4" \
    --dovi-tool "$encoder" --profile 8.1 --resolution test --seconds 2
cc -std=c11 -D_POSIX_C_SOURCE=200809L -Wall -Wextra -Werror -I"$RUNNER_TEMP/include/usr/include" \
    -include mpv/client.h -fsyntax-only scripts/freebsd/check-hardware.c
python3 tools/dv-engine/generate_synthetic_p7.py --portable --dovi-tool "$encoder" \
    --out-dir "$RUNNER_TEMP/p7" --frames 24 > "$RUNNER_TEMP/p7-result.json"
cp "$RUNNER_TEMP/p7/synthetic-p7-fel.mp4" "$dest/fel.mp4"
for transfer in smpte2084 arib-std-b67; do
    ffmpeg -nostdin -loglevel error -f lavfi -i testsrc2=size=320x180:rate=24 -frames:v 48 \
        -pix_fmt yuv420p10le -c:v libx265 -x265-params 'log-level=error:pools=none' \
        -color_primaries bt2020 -color_trc "$transfer" -colorspace bt2020nc "$dest/$transfer.mp4"
done
mpv=linux/runner/mpv
build=(g++ -std=c++17 -O2 -pthread -I/usr/include/libdrm)
"${build[@]}" -c "$mpv/standard_dv_carrier.cc" -o "$RUNNER_TEMP/carrier.o"
"${build[@]}" -c "$mpv/standard_dv_frame.cc" -o "$RUNNER_TEMP/frame.o"
dv=("$RUNNER_TEMP/carrier.o" "$RUNNER_TEMP/frame.o")
"${build[@]}" "$mpv/hdr_metadata_test.cc" -o "$dest/hdr_metadata"
"${build[@]}" "$mpv/standard_dv_carrier_test.cc" "${dv[@]}" -o "$dest/standard_dv_carrier"
for name in drm_dv_connector drm_atomic_presenter; do
    "${build[@]}" "$mpv/$name.cc" "$mpv/${name}_test.cc" -o "$dest/$name"
done
"${build[@]}" -I"$RUNNER_TEMP/include/usr/include" tools/dv-engine/standard_dv_smoke.cc \
    "${dv[@]}" -L"$RUNNER_TEMP/mpv/lib" -Wl,--allow-shlib-undefined -l:libmpv.so.2 -lepoxy -o "$dest/standard-dv-smoke"
tar czf "$RUNNER_TEMP/video-tests.tgz" -C "$RUNNER_TEMP" video-tests
