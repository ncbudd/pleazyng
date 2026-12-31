#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$(dirname "$0")/../.."
# EGL can enumerate other adapters before filtering on the requested node.
# On multi-GPU systems expose just the selected render node to the process.
shopt -s nullglob
nodes=(/dev/dri/renderD*)
node=${PLZ_ANVIL_RENDER_NODE:-}
if [[ -z $node && ${#nodes[@]} == 1 ]]; then node=${nodes[0]}; fi
if [[ -z $node || ! -c $node ]]; then
  echo "Set PLZ_ANVIL_RENDER_NODE to one available DRM render device." >&2
  exit 1
fi
node=$(realpath -e -- "$node")
if [[ ! $node =~ ^/dev/dri/renderD[0-9]+$ ]]; then
  echo "Expected a DRM render device." >&2
  exit 1
fi
export PLZ_ANVIL_RENDER_NODE=$node
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/include/pleazyng"
python3 -B ps5/anvil.py "$tmp"
read -ra gl <<< "$(pkg-config --cflags --libs egl gl libavutil)"
gcc -O2 -std=c11 -I"$tmp/include/pleazyng" $(pkg-config --cflags libavutil) \
  -c ps5/tests/anvil_playback.c -o "$tmp/playback.o"
compare=()
shader=()
if [[ -n ${PLZ_ANVIL_COMPARE_REF:-} && -n ${PLZ_ANVIL_COMPARE_SHADER_REF:-} ]]; then
  echo "Compare only one of motion.hpp or anvil.comp at a time." >&2
  exit 2
fi
revision=${PLZ_ANVIL_COMPARE_SHADER_REF:-${PLZ_ANVIL_COMPARE_REF:-}}
if [[ -n $revision ]]; then
  # Only compare compatible, trusted local revisions. Hold all other
  # dependencies (especially weight packing and dispatch geometry) fixed.
  ref=$(git rev-parse --verify --end-of-options "$revision^{commit}")
  header=ps5/native/motion.hpp
  if [[ -n ${PLZ_ANVIL_COMPARE_SHADER_REF:-} ]]; then
    git show "$ref:ps5/shaders/anvil.comp" >"$tmp/reference.comp"
    shader=("$tmp/reference.comp")
    echo "Comparing anvil.comp from $ref against the checkout"
  else
    git show "$ref:ps5/native/motion.hpp" >"$tmp/reference.hpp"
    header="$tmp/reference.hpp"
    echo "Comparing motion.hpp from $ref against the checkout"
  fi
  for version in reference current; do
    if [[ $version == current ]]; then header=ps5/native/motion.hpp; fi
    gcc -O2 -std=c11 -I"$tmp/include/pleazyng" -Ips5/native $(pkg-config --cflags libavutil) \
      -include "$header" -DPLZ_PAIR_RUN=pair_$version -c ps5/tests/anvil_pair.c -o "$tmp/$version.o"
  done
  compare=(-DPLZ_COMPARE "$tmp/reference.o" "$tmp/current.o")
fi
c++ -std=c++17 -O2 -Wall -Wextra -Werror -I"$tmp/include/pleazyng" \
  ps5/tests/anvil_gpu.cpp "${compare[@]}" "$tmp/playback.o" "${gl[@]}" -o "$tmp/anvil-gpu"
launcher=()
if (( ${#nodes[@]} > 1 )); then
  command -v bwrap >/dev/null || { echo "Multiple render devices require bubblewrap for isolation." >&2; exit 1; }
  launcher=(bwrap --ro-bind / / --dev /dev --dev-bind "$node" "$node" --proc /proc
    --unshare-net --die-with-parent --unsetenv DISPLAY --unsetenv WAYLAND_DISPLAY
    --unsetenv XDG_RUNTIME_DIR --unsetenv DBUS_SESSION_BUS_ADDRESS
    --bind "$tmp" "$tmp" --setenv MESA_SHADER_CACHE_DIR "$tmp/cache")
fi
"${launcher[@]}" "$tmp/anvil-gpu" ps5/shaders/anvil.comp "$tmp/assets/pleazyng/anvil-s.bin" "$tmp/assets/pleazyng/anvil-m.bin" "$tmp/assets/pleazyng/anvil-l.bin" "${shader[@]}"
