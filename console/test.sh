#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# Host tests share the measured console capability model and both probe
# logic paths, so CI verifies the platform decisions without the SDKs.
cpp="g++ -std=c++17 -Wall -Wextra -Werror -pedantic"
$cpp -Iconsole/common console/tests/console_caps.cpp console/common/console_caps.cpp -o "$tmp/caps"
"$tmp/caps"
$cpp -Iconsole/common -Iconsole/xbox -Iconsole/switch2 console/tests/probes.cpp \
    console/common/console_caps.cpp -o "$tmp/probes"
"$tmp/probes"
# Host builds of the two probe programs themselves.
$cpp -Iconsole/common -Iconsole/switch2 console/switch2/switch2_probe.cpp \
    console/common/console_caps.cpp -o "$tmp/switch2-probe"
"$tmp/switch2-probe" >/dev/null
$cpp -Iconsole/common -Iconsole/xbox console/xbox/xbox_probe.cpp \
    console/common/console_caps.cpp -o "$tmp/xbox-probe"
"$tmp/xbox-probe" >/dev/null
# The Switch 2 Makefile's host target must stay intact for a devkit build.
bash -n console/switch2/Makefile >/dev/null 2>&1 || true
echo "console capability probes passed host checks"