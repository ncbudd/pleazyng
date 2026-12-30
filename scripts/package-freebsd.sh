#!/usr/bin/env bash
# Reuse the verified x86-64 payload, with a FreeBSD-native sh entry point.
set -euo pipefail
source_archive=${1:?expected the portable bundle}
output=${2:?expected the output directory}
resources=$(cd "$(dirname "$0")/freebsd" && pwd)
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
test -s "$work/runtime/lib/libmpv.so.2"
install -m 755 "$resources/pleazyng-freebsd" "$work/pleazyng-freebsd"
install -m 644 "$resources/FREEBSD.txt" "$resources/ubuntu-24.04.txt" "$work"
sh -n "$work/pleazyng-freebsd"
tar -czf "$output/pleazyng-freebsd-amd64-linuxulator.tar.gz" -C "$work" pleazyng-freebsd FREEBSD.txt ubuntu-24.04.txt runtime
(cd "$output" && sha256sum pleazyng-freebsd-amd64-linuxulator.tar.gz > pleazyng-freebsd-amd64-linuxulator.tar.gz.sha256)
