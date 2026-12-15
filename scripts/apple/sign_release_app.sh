#!/usr/bin/env bash
set -euo pipefail
IDENTITY="${MACOS_SIGNING_IDENTITY:?Developer ID signing identity is required}"
echo "Signing with identity: $IDENTITY"
entitlements="$(mktemp "${RUNNER_TEMP:-/tmp}/macos-entitlements.XXXXXX")"
trap 'rm -f "$entitlements"' EXIT

APP_PATH="${1:?Application path is required}"

python3 scripts/apple/prepare_macos_app_for_signing.py "$APP_PATH" \
  --entitlements-source macos/Runner/Release.entitlements \
  --entitlements-output "$entitlements"

APP_EXECUTABLE=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_PATH/Contents/Info.plist")
test -x "$APP_PATH/Contents/MacOS/plezy_visualizer_helper"

# Sign executable payloads before sealing their containing frameworks.
# The visualizer helper is in MacOS, outside the Frameworks directory.
find "$APP_PATH/Contents/Frameworks" "$APP_PATH/Contents/MacOS" -type f -perm +111 ! -name "*.dylib" ! -path "*/Headers/*" ! -path "*/Modules/*" -print0 \
  | while IFS= read -r -d '' exe; do
    if [[ "$exe" == "$APP_PATH/Contents/MacOS/$APP_EXECUTABLE" ]]; then continue; fi
    kind="$(/usr/bin/file -b "$exe")"
    if [[ "$kind" != *"Mach-O"* || "$kind" == *"ar archive"* || "$kind" == *" object"* ]]; then continue; fi
    preserve=()
    if codesign -d "$exe" >/dev/null 2>&1; then preserve=(--preserve-metadata=entitlements); fi
    codesign --force --sign "$IDENTITY" --timestamp --options runtime ${preserve[@]+"${preserve[@]}"} "$exe"
  done

# Seal nested bundles and libraries inside-out after their children.
find "$APP_PATH/Contents/Frameworks" \( -name "*.xpc" -o -name "*.app" -o -name "*.framework" -o -name "*.dylib" \) -print0 \
  | sort -zr \
  | while IFS= read -r -d '' item; do
    echo "Signing: $item"
    preserve=()
    if codesign -d "$item" >/dev/null 2>&1; then preserve=(--preserve-metadata=entitlements); fi
    codesign --force --sign "$IDENTITY" --timestamp --options runtime ${preserve[@]+"${preserve[@]}"} "$item"
  done

python3 scripts/apple/finalize_macos_runtime_receipts.py "$APP_PATH"

# Sign the app bundle itself
echo "Signing app bundle: $APP_PATH"
codesign --force --sign "$IDENTITY" --timestamp --options runtime --entitlements "$entitlements" "$APP_PATH"
