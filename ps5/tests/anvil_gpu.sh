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
c++ -std=c++17 -O2 -Wall -Wextra -Werror -I"$tmp/include/pleazyng" \
  ps5/tests/anvil_gpu.cpp "$tmp/playback.o" "${gl[@]}" -o "$tmp/anvil-gpu"
launcher=()
if (( ${#nodes[@]} > 1 )); then
  command -v bwrap >/dev/null || { echo "Multiple render devices require bubblewrap for isolation." >&2; exit 1; }
  launcher=(bwrap --ro-bind / / --dev /dev --dev-bind "$node" "$node" --proc /proc
    --unshare-net --die-with-parent --unsetenv DISPLAY --unsetenv WAYLAND_DISPLAY
    --unsetenv XDG_RUNTIME_DIR --unsetenv DBUS_SESSION_BUS_ADDRESS
    --bind "$tmp" "$tmp" --setenv MESA_SHADER_CACHE_DIR "$tmp/cache")
fi
"${launcher[@]}" "$tmp/anvil-gpu" ps5/shaders/anvil.comp "$tmp/assets/pleazyng/anvil-s.bin" "$tmp/assets/pleazyng/anvil-m.bin"
