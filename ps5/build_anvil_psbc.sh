#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the pinned offline gfx1013 compiler on Linux x86-64.
set -euo pipefail
if [[ $# != 1 || $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo 'Usage on Linux x86-64: build_anvil_psbc.sh BUILD_DIRECTORY' >&2
    exit 2
fi
out=$(realpath -m "$1")
cd "$(dirname "$0")/.."
patch_path="$PWD/ps5/openagc-psbc-linux.patch"
export PYTHONDONTWRITEBYTECODE=1
python3 -c 'import mako, yaml'
component() {
    python3 -c 'import json,sys; print(json.load(open("ps5/lock.json"))["anvil"][sys.argv[1]][sys.argv[2]])' "$1" "$2"
}
runtime_repo=$(component runtime repository)
runtime_revision=$(component runtime revision)
compiler_repo=$(component compiler repository)
compiler_revision=$(component compiler revision)
headers_repo=$(component vulkan_headers repository)
headers_revision=$(component vulkan_headers revision)
mkdir -p "$out"
checkout() {
    local repo=$1 revision=$2 dest=$3
    git init -q "$dest"
    git -C "$dest" fetch --depth=1 --no-tags "https://github.com/$repo.git" "$revision"
    git -C "$dest" checkout --detach FETCH_HEAD
    test "$(git -C "$dest" rev-parse HEAD)" = "$revision"
}
checkout "$runtime_repo" "$runtime_revision" "$out/OpenAGC"
checkout "$headers_repo" "$headers_revision" "$out/Vulkan-Headers"
checkout "$compiler_repo" "$compiler_revision" "$out/openagc-psbc"
if ! git -C "$out/openagc-psbc" apply --unidiff-zero --reverse --check "$patch_path" 2>/dev/null; then
    git -C "$out/openagc-psbc" apply --unidiff-zero "$patch_path"
fi
if [[ ! -e "$out/openagc-psbc/config.mak" ]]; then
    cp "$out/openagc-psbc/config.mak.example" "$out/openagc-psbc/config.mak"
fi
make -C "$out/openagc-psbc" -j "${PLZ_PSBC_JOBS:-8}" psbc
