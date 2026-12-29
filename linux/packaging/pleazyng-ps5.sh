#!/usr/bin/env bash
# Linux on PS5 only. Use the normal Linux library setup and hardware probing.
set -euo pipefail
dir=$(dirname "$(readlink -f -- "$0")")
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo "Pleazyng for PS5 Linux needs the x86-64 Linux bundle." >&2
    exit 1
fi
if [[ ! -x "$dir/pleazyng.sh" || ! -x "$dir/pleazyng" ]]; then
    echo "Keep pleazyng-ps5.sh inside the extracted Pleazyng Linux x64 folder." >&2
    exit 1
fi
export PLEAZYNG_PS5_LINUX=1
case ${1:-} in
    --check-dolby-vision|--test-dolby-vision)
        if (( $# != 1 )); then
            echo "Run $1 on its own, without a movie or other options." >&2
            exit 2
        fi
        if [[ $1 == --test-dolby-vision ]]; then
            echo "Testing TV-led Dolby Vision for 12 seconds on the offered PS5 display. Press Ctrl+C to stop." >&2
        fi
        ;;
esac
exec "$dir/pleazyng.sh" "$@"
