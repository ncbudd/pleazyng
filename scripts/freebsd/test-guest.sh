#!/bin/sh
# Runs only on a fresh FreeBSD guest in the packaging check.
set -eu
[ "$(uname -sm)" = "FreeBSD amd64" ]
[ "$(id -u)" = 0 ]
[ ! -e /compat/ubuntu ] && [ -f /tmp/noble.tgz ] || exit 1
uname -a
mkdir -p /compat/ubuntu
# Linux capability attributes have no FreeBSD equivalent.
tar --no-xattrs --no-acls --no-same-owner -xzf /tmp/noble.tgz -C /compat/ubuntu
# Resolve the ELF interpreter from the FreeBSD side as well as inside Linux.
cd /compat/ubuntu
ln -sf ../lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 usr/lib64/ld-linux-x86-64.so.2
kldload -n linux64
sysctl compat.linux.emul_path=/compat/ubuntu
service linux onestart
mount
export ASSUME_ALWAYS_YES=yes
pkg bootstrap -fy
pkg install -y sway grim dbus
dbus-uuidgen --ensure
pw useradd -n desktop -m -s /bin/sh
cd /home/desktop
mkdir -p /compat/ubuntu/home/desktop
mount -t nullfs /home/desktop /compat/ubuntu/home/desktop
mkdir 'Pleazyng test'
tar xzf /tmp/app.tgz -C 'Pleazyng test'
chown -R desktop:desktop 'Pleazyng test'
install -m 755 /tmp/test-mpv ./test-mpv
tar xzf /tmp/video-tests.tgz
cat > smoke.sh <<'USER'
set -eu
export PATH=/bin:/usr/bin:/usr/local/bin
/sbin/sysctl compat.linux.emul_path
ls -ld /compat/ubuntu/bin /compat/ubuntu/lib /compat/ubuntu/proc/self/status /compat/ubuntu/sys/class /compat/ubuntu/dev/shm 2>/dev/null || :
cd "$HOME/Pleazyng test"
ulimit -c 0
if ! ./pleazyng-freebsd --check-runtime; then
    /compat/ubuntu/bin/bash -c 'id; uname -a; ls -la "$HOME"; cat /etc/os-release' || :
    /compat/ubuntu/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 --library-path "$PWD/runtime/lib" --list "$PWD/runtime/pleazyng" || :
    exit 1
fi
# Test only the in-bundle decoder. No FreeBSD mpv package is installed.
probe=0
timeout 40 /compat/ubuntu/usr/bin/env PLEAZYNG_FREEBSD_SOFTWARE=1 LD_PRELOAD=libpleazyng-freebsd-clock.so LD_LIBRARY_PATH="$PWD/runtime/lib" "$HOME/test-mpv" || probe=$?
# Test color negotiation, Dolby metadata packing, and connector state machines
# under Linuxulator. KMS fixtures emulate the driver, never the physical TV.
for suite in hdr_metadata direct_hdr standard_dv_carrier drm_dv_connector drm_atomic_presenter wayland_drm_lease; do
    echo "FreeBSD $suite"
    timeout 90 "$HOME/video-tests/$suite" || probe=$?
done
echo "Comparing GPU shaders to the reference packer under Mesa"
timeout 120 /compat/ubuntu/usr/bin/env EGL_PLATFORM=surfaceless LIBGL_ALWAYS_SOFTWARE=1 "$HOME/video-tests/hdr_compute" || probe=$?
echo "Decoding Dolby Vision 8.1 via the packaged engine on FreeBSD"
timeout 60 /compat/ubuntu/usr/bin/env LD_PRELOAD=libpleazyng-freebsd-clock.so LD_LIBRARY_PATH="$PWD/runtime/lib" \
    EGL_PLATFORM=surfaceless LIBGL_ALWAYS_SOFTWARE=1 "$HOME/video-tests/standard-dv-smoke" \
    "$HOME/video-tests/p81.mp4" v1 || probe=$?
echo "Testing 4K Profile 7 full enhancement layer composition"
timeout 100 /compat/ubuntu/usr/bin/env LD_PRELOAD=libpleazyng-freebsd-clock.so LD_LIBRARY_PATH="$PWD/runtime/lib" \
    EGL_PLATFORM=surfaceless LIBGL_ALWAYS_SOFTWARE=1 "$HOME/video-tests/standard-dv-smoke" \
    "$HOME/video-tests/fel.mp4" fel || probe=$?
for transfer in smpte2084 arib-std-b67; do
    case "$transfer" in smpte2084) curve=pq ;; arib-std-b67) curve=hlg ;; esac
    status=0
    decoded=$(./pleazyng-freebsd --check-hardware "$HOME/video-tests/$transfer.mp4") || status=$?
    echo "$decoded"
    if [ "$status" != 2 ] || ! echo "$decoded" | grep -q "transfer=$curve, primaries=bt.2020"; then
        echo "Expected 10-bit $curve metadata on the software decoder"; probe=1
    fi
done
result=0
./pleazyng-freebsd --check-hardware "$HOME/video-tests/p81.mp4" || result=$?
if [ "$result" != 2 ]; then echo "Expected software decoding on this VM, got $result"; probe=1; fi
if PLEAZYNG_FREEBSD_RENDER_NODE=/dev/null ./pleazyng-freebsd --check-hardware "$HOME/video-tests/p81.mp4"; then
    echo "Accepted invalid DRM node"; exit 1
fi
unset WAYLAND_DISPLAY XDG_RUNTIME_DIR DISPLAY
if ./pleazyng-freebsd --check; then echo "Incorrectly accepted a missing display"; exit 1; fi
export XDG_RUNTIME_DIR="$HOME/run"
mkdir -m 700 "$XDG_RUNTIME_DIR"
export WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
export XDG_CURRENT_DESKTOP=sway NO_AT_BRIDGE=1 LIBGL_ALWAYS_SOFTWARE=1
echo 'output * resolution 1280x720' > "$HOME/sway.conf"
echo 'default_border none' >> "$HOME/sway.conf"
sway -c "$HOME/sway.conf" > "$HOME/sway.log" 2>&1 &
wm=$!
cleanup() {
    if [ -n "${app:-}" ]; then kill "$app" 2>/dev/null || :; fi
    kill "$wm" 2>/dev/null || :
    tail -n 25 "$HOME/sway.log"
    ls -l "$XDG_RUNTIME_DIR"
    if [ -f "$HOME/app.log" ]; then tail -n 90 "$HOME/app.log"; fi
}
trap cleanup EXIT
for i in $(jot 40); do
    kill -0 "$wm" || exit 1
    set -- "$XDG_RUNTIME_DIR"/wayland-*
    if [ -S "$1" ]; then break; fi
    sleep 1
done
[ -S "$1" ]
export WAYLAND_DISPLAY="${1##*/}"
set -- "$XDG_RUNTIME_DIR"/sway-ipc.*.sock
export SWAYSOCK="$1"
./pleazyng-freebsd --check
./pleazyng-freebsd --check-video
./pleazyng-freebsd --software > "$HOME/app.log" 2>&1 &
app=$!
for i in $(jot 75); do
    kill -0 "$app" || exit 1
    swaymsg -r -t get_tree > "$HOME/tree.json"
    if grep -iq 'pleazyng' "$HOME/tree.json"; then
        sleep 12
        kill -0 "$app"
        swaymsg -r -t get_tree > "$HOME/tree.json"
        grep -iq 'pleazyng' "$HOME/tree.json"
        grim "$HOME/frame.png"
        test -s "$HOME/frame.png"
        echo "Pleazyng mapped a Wayland window on FreeBSD."
        exit "$probe"
    fi
    sleep 1
done
echo 'No Pleazyng window appeared' >&2
exit 1
USER
su -l desktop -c 'dbus-run-session -- sh "$HOME/smoke.sh"' || {
    dmesg | tail -n 30
    exit 1
}
