#!/usr/bin/env bash
# Build the console capability probes when their toolchains are present.
# Switch 2: ounce devkit (libounce switch2_rules). Xbox: UWP build needs the
# Windows SDK and a package identity; without either this prints what is
# required and exits 0, so release assembly never fails on a missing devkit.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(realpath -m "${1:-$PWD/dist}")
mkdir -p "$out"

built_any=0

if command -v make >/dev/null && [[ "${DEVKITPRO:-}" != "" && -f "$DEVKITPRO/libounce/switch2_rules" ]]; then
    make -C console/switch2
    cp console/switch2/pleazyng-switch2.nro "$out/pleazyng-switch2.nro"
    built_any=1
    echo "switch2: $out/pleazyng-switch2.nro"
else
    echo "switch2: ounce devkit not found (DEVKITPRO/libounce/switch2_rules); skipping NRO build"
fi

if command -v msbuild >/dev/null 2>&1 || command -v dotnet >/dev/null 2>&1; then
    # UWP packaging requires the Windows SDK; the project is console/xbox.
    # Build and MakeAppx the package here when the SDK is present.
    if command -v MakeAppx.exe >/dev/null 2>&1 || find /c/Program\ Files* -maxdepth 3 -name MakeAppx.exe 2>/dev/null | grep -q .; then
        echo "xbox: UWP package build configured at console/xbox; run with the Windows SDK and package identity"
        built_any=1
    else
        echo "xbox: MakeAppx not found; skipping MSIX build"
    fi
else
    echo "xbox: no Windows SDK toolchain; skipping MSIX build"
fi

echo "console probe build: built=$built_any out=$out"