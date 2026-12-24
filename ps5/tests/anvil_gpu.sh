#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/include/pleazyng"
python3 -B ps5/anvil.py "$tmp"
read -ra gl <<< "$(pkg-config --cflags --libs egl gl)"
c++ -std=c++17 -O2 -Wall -Wextra -Werror -I"$tmp/include/pleazyng" \
  ps5/tests/anvil_gpu.cpp "${gl[@]}" -o "$tmp/anvil-gpu"
"$tmp/anvil-gpu" ps5/shaders/anvil.comp "$tmp/assets/pleazyng/anvil-s.bin" "$tmp/assets/pleazyng/anvil-m.bin"
