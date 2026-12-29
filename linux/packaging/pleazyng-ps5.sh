#!/usr/bin/env bash
# Linux on PS5 only. Use the normal Linux library setup and hardware probing.
set -euo pipefail
dir=$(dirname "$(readlink -f -- "$0")")
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo "Pleazyng for PS5 Linux needs the x86-64 Linux bundle." >&2
    exit 1
fi
if [[ ${1:-} == --console-dolby-vision || ${1:-} == --console-hdr-fallback || ${1:-} == --console-player ]]; then
    # Use a disposable compositor for a single-TV Linux console. labwc
    # offers desktop outputs through drm-lease-v1 and owns the seat itself.
    # Do not inherit a display socket or take DRM master in the player.
    if (( $# != 1 || EUID == 0 )) || [[ ! -t 0 || -n ${DISPLAY:-}${WAYLAND_DISPLAY:-}${WAYLAND_SOCKET:-} ||
        ${XDG_SESSION_TYPE:-tty} != tty || ! -d ${XDG_RUNTIME_DIR:-} || ! -O ${XDG_RUNTIME_DIR:-} ]]; then
        echo "Run $1 alone from a local Linux text login as your regular user." >&2
        exit 2
    fi
    if ! command -v labwc >/dev/null || ! command -v timeout >/dev/null; then
        echo "The console test needs labwc with DRM lease support and GNU timeout." >&2
        exit 2
    fi
    if [[ -x "$dir/pleazyng.sh" && -x "$dir/pleazyng" ]]; then
        export PLEAZYNG_CHECK="$dir/pleazyng.sh"
    elif [[ $1 != --console-player && -x "$dir/pleazyng-ps5-check" ]]; then
        export PLEAZYNG_CHECK="$dir/pleazyng-ps5-check"
    else
        echo "The console player needs the Linux app. The signal test can also use the PS5 check utility." >&2
        exit 2
    fi
    export PLEAZYNG_PS5_LINUX=1 LABWC_UPDATE_ACTIVATION_ENV=0 PLEAZYNG_SESSION_MODE="$1"
    umask 077
    session=$(mktemp -d -- "$XDG_RUNTIME_DIR/pleazyng-hdmi.XXXXXXXX")
    trap 'rm -rf -- "$session"' EXIT
    # Static session command. Paths with spaces never enter a shell command.
    cat > "$session/session" <<'END_SESSION'
set -u
cd -- "$PLEAZYNG_CHECK_DIR" || exit 3
if [[ -z ${WAYLAND_DISPLAY:-} ]]; then exit 3; fi
export XDG_SESSION_TYPE=wayland GDK_BACKEND=wayland
if [[ $PLEAZYNG_SESSION_MODE == --console-player ]]; then
    "$PLEAZYNG_CHECK"
elif [[ $PLEAZYNG_SESSION_MODE == --console-hdr-fallback ]]; then
    { "$PLEAZYNG_CHECK" --check-hdr-fallback && "$PLEAZYNG_CHECK" --test-hdr-fallback; } > "$PLEAZYNG_SESSION/log" 2>&1
else
    { "$PLEAZYNG_CHECK" --check-dolby-vision && "$PLEAZYNG_CHECK" --test-dolby-vision; } > "$PLEAZYNG_SESSION/log" 2>&1
fi
printf '%d\n' "$?" > "$PLEAZYNG_SESSION/result"
END_SESSION
    export PLEAZYNG_SESSION="$session" PLEAZYNG_CHECK_DIR="$dir"
    launch=(labwc -C "$session" -S 'bash ./session')
    if [[ $1 != --console-player ]]; then
        echo "Starting a temporary labwc session. A successful check displays 4K bars for about 12 seconds." >&2
        launch=(timeout -k 8s 60s "${launch[@]}")
    fi
    status=0
    (cd -- "$session" && exec "${launch[@]}") || status=$?
    if [[ -f "$session/log" ]]; then cat -- "$session/log"; fi
    if (( status != 0 )) || [[ ! -s "$session/result" ]]; then
        echo "The test session ended without a result. Check the active seat and labwc log." >&2
        exit 3
    fi
    case $(<"$session/result") in
        0) exit 0 ;;
        2) exit 2 ;;
        *) exit 3 ;;
    esac
fi
if [[ ! -x "$dir/pleazyng.sh" || ! -x "$dir/pleazyng" ]]; then
    echo "Keep pleazyng-ps5.sh inside the extracted Pleazyng Linux x64 folder." >&2
    exit 1
fi
export PLEAZYNG_PS5_LINUX=1
case ${1:-} in
    --check-dolby-vision|--test-dolby-vision|--check-hdr-fallback|--test-hdr-fallback)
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
