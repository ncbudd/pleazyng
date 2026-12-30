#!/usr/bin/env bash
# Reuse the verified x86-64 payload, with a FreeBSD-native sh entry point.
set -euo pipefail
source_archive=${1:?expected the portable bundle}
output=${2:?expected the output directory}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/runtime" "$output"
tar -xzf "$source_archive" -C "$work/runtime"
binary="$work/runtime/pleazyng"
test -x "$binary"
readelf -h "$binary" | grep -F 'Advanced Micro Devices X86-64' >/dev/null
readelf -l "$binary" | grep -F 'ld-linux-x86-64.so.2' >/dev/null
test -x "$work/runtime/pleazyng.sh"
test -s "$work/runtime/lib/libflutter_linux_gtk.so"
cat > "$work/pleazyng-freebsd" <<'LAUNCH'
#!/bin/sh
# FreeBSD host entry point for the Linuxulator edition.
set -eu
fail() { echo "$*" >&2; exit 1; }
[ "$(uname -sm)" = "FreeBSD amd64" ] || fail 'FreeBSD amd64 is required.'
base=$(dirname "$(realpath "$0")")
root=$(sysctl -n compat.linux.emul_path 2>/dev/null) || fail 'Enable FreeBSD Linux binary compatibility first.'
[ -n "$root" ] || fail 'Missing Linux emulation root.'
loader="$root/lib64/ld-linux-x86-64.so.2"
[ -x "$loader" ] || loader="$root/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2"
[ -x "$loader" ] || fail "Missing x86-64 Linux dynamic loader under $root."
app="$base/runtime/pleazyng"
[ -x "$app" ] || fail "Missing executable $app."
libs="$base/runtime/lib"
if [ "${1:-}" = --check ]; then
  "$loader" --library-path "$libs" --list "$app"
  exit
fi
[ -x "$root/bin/bash" ] || fail "Missing Linux Bash under $root."
exec "$root/bin/bash" "$base/runtime/pleazyng.sh" "$@"
LAUNCH
chmod 755 "$work/pleazyng-freebsd"
sh -n "$work/pleazyng-freebsd"
cat > "$work/FREEBSD.txt" <<'INFO'
pleazyng for FreeBSD amd64 (experimental Linuxulator edition)

The application and bundled libraries use the Linux ABI. The launcher uses
FreeBSD /bin/sh. Configure Linux binary compatibility with a recent amd64
Linux userland (Ubuntu 24.04 or newer), a mounted linprocfs and linsysfs,
and Linux graphics/audio libraries appropriate for your GPU and desktop.
Keep the runtime directory next to the launcher. Run ./pleazyng-freebsd --check
to list shared libraries, then ./pleazyng-freebsd to start the application.
Library resolution does not verify display, GPU or audio device access.
https://docs.freebsd.org/en/books/handbook/linuxemu/
INFO
tar -czf "$output/pleazyng-freebsd-amd64-linuxulator.tar.gz" -C "$work" pleazyng-freebsd FREEBSD.txt runtime
(cd "$output" && sha256sum pleazyng-freebsd-amd64-linuxulator.tar.gz > pleazyng-freebsd-amd64-linuxulator.tar.gz.sha256)
