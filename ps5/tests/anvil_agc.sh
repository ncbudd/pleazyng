#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Use the same pinned runtime checkout as the offline shader compiler.
set -euo pipefail
if [[ $# != 2 && $# != 3 ]]; then
    echo "Usage: $0 OPENAGC_SOURCE SHADER_DIRECTORY [VALIDATED_REFLECTION]" >&2
    exit 2
fi
extra=()
if [[ $# == 3 ]]; then
    [[ ! -e "$3" && ! -L "$3" ]]
    extra+=("$(realpath -m "$3")")
fi
runtime=$(realpath "$1")
artifacts=$(realpath "$2")
cd "$(dirname "$0")/../.."
revision=$(python3 -c 'import json; print(json.load(open("ps5/lock.json"))["anvil"]["runtime"]["revision"])')
if [[ -z "$revision" || $(git -C "$runtime" rev-parse HEAD) != "$revision" ]]; then
    echo 'OpenAGC checkout does not match the Anvil runtime revision in ps5/lock.json' >&2
    exit 1
fi
git -C "$runtime" diff --quiet HEAD --
(cd "$artifacts" && sha256sum -c SHA256SUMS)
[[ $(sha256sum ps5/shaders/anvil.comp | cut -d' ' -f1) == $(awk '$2=="anvil.comp"{print $1}' "$artifacts/build-inputs.sha256") ]]
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
cmake -S "$runtime" -B "$tmp/build" -DOPENAGC_PLATFORM=generic -DOPENAGC_BUILD_TESTS=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$tmp/build" -j "${PLZ_PSBC_JOBS:-4}"
mkdir -p "$tmp/include/pleazyng"
python3 -B ps5/anvil.py "$tmp"
cp ps5/native/{anvil_agc.hpp,anvil_compute.h,anvil_gpu_layout.hpp,anvil_spec.h,playback_stats.h} "$tmp/include/pleazyng/"
cp "$artifacts/anvil.sb" "$tmp/assets/pleazyng/"
clang++ -DPLZ_ANVIL_ASSET_ROOT=\""$tmp/assets/pleazyng"\" -O2 -std=c++17 -I"$runtime/include" -I"$artifacts" -I"$tmp/include" -I"$tmp/include/pleazyng" \
    ps5/tests/anvil_agc.cpp ps5/native/anvil_agc_runtime.cpp "$tmp/build/libopenagc.a" -lm -pthread \
    -Wl,--wrap=agcWriteBuffer,--wrap=agcCmdTransitionResources -o "$tmp/dispatch"
"$tmp/dispatch" "$artifacts/anvil.sb" "$tmp"/assets/pleazyng/anvil-{s,m,l}.bin "${extra[@]}"
