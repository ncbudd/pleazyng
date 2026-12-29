#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Real compositor and checker, virtual display only. Never request a seat.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
./build-ps5-check.sh "$work/pleazyng-ps5-check"
install -m755 pleazyng-ps5.sh "$work/"
cd "$work"
unset DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET
export XDG_RUNTIME_DIR="$work" XDG_SESSION_TYPE=tty
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=1
for mode in dolby-vision hdr-fallback; do
    rc=0
    script -qec "./pleazyng-ps5.sh --console-$mode" /dev/null > log 2>&1 || rc=$?
    cat log
    # No DRM backend. Prove that discovery reached the registry and failed
    # cleanly without a connection error, modeset, live socket or session files.
    test "$rc" = 2
    grep -Eq 'lease-state=(protocol-unavailable|discovery-active);offers=0;' log
    grep -q 'Need one compatible PS5 lease offer' log
    if grep -Eq 'Kernel confirmed flip|us to flip' log; then exit 1; fi
    test -z "$(find . -maxdepth 1 \( -type s -o -name 'pleazyng-hdmi.*' \) -print -quit)"
done
