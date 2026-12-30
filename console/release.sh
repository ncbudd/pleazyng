#!/usr/bin/env bash
# Explicit build target. The capability probes are not release binaries.
set -euo pipefail
cd "$(dirname "$0")/.."
target=${1:-}
out=$(realpath -m "${2:-$PWD/dist/$target}")
version=$(python3 scripts/pubspec_version.py pubspec.yaml)
version=${version%%+*}
case "$target" in
  switch2)
    bash console/switch2/build.sh "$version" "$out" ;;
  xbox)
    pwsh -NoProfile -File console/xbox/build.ps1 -Version "$version" -OutDir "$out" ;;
  *)
    echo "Usage: bash console/release.sh {switch2|xbox} [output-directory]" >&2
    exit 2 ;;
esac
python3 console/verify.py "$target" "$out" "$version" "$(git rev-parse HEAD)" --write
