#!/usr/bin/env bash
# Compile Intel macOS binaries on Apple Silicon and exercise the real sandbox.
set -euo pipefail
[[ "$(uname -m)" == arm64 ]]
[[ "$(/usr/bin/arch -x86_64 /usr/bin/uname -m)" == x86_64 ]]
work="$(mktemp -d "${RUNNER_TEMP:?}/romm-intel.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
printf '#!/bin/sh\nexec /usr/bin/clang++ -arch x86_64 "$@"\n' > "$work/cxx"
chmod 700 "$work/cxx"
echo 'Testing Intel worker faults under Rosetta'
CXX="$work/cxx" /usr/bin/arch -x86_64 /usr/bin/python3 scripts/games/test_romm_process.py
echo 'Configuring Intel host and worker dependencies'
cmake -S native/games/romm -B "$work/out" -DCMAKE_OSX_ARCHITECTURES=x86_64 \
  -DPLEZY_ROMM_BUILD_CORES=OFF -DPLEZY_ROMM_ISOLATED=ON -DPLEZY_ROMM_NATIVE_TESTS=ON
echo 'Compiling Intel host and worker'
cmake --build "$work/out" --config Release --parallel 2
for target in plezy_retro_worker romm_packaged_test; do
  file "$work/out/$target"
  [[ "$(lipo -archs "$work/out/$target")" == x86_64 ]]
done
ctest --test-dir "$work/out" -C Release --output-on-failure --timeout 120
