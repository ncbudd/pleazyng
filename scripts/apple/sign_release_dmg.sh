#!/usr/bin/env bash
set -euo pipefail
umask 077
key="$(mktemp "${RUNNER_TEMP:-/tmp}/pleazyng-sparkle-key.XXXXXX")"
trap 'rm -f "$key"' EXIT
printf -- "-----BEGIN ED25519 PRIVATE KEY-----\n%s\n-----END ED25519 PRIVATE KEY-----\n" "$SPARKLE_PRIVATE_KEY" > "$key"
for architecture in universal arm64 x86_64; do
  if [[ "$architecture" == universal ]]; then
    dmg=pleazyng-macos.dmg
    prefix=macos
  else
    dmg="pleazyng-macos-$architecture.dmg"
    prefix="macos-$architecture"
  fi
  if [[ ! -f "$dmg" ]]; then
    if [[ "$architecture" == universal ]]; then echo 'Universal DMG is required' >&2; exit 1; fi
    continue # A verified legacy notarization checkpoint has only the universal app.
  fi
  output="$(dart run auto_updater:sign_update "$dmg" "$key")"
  signature="$(printf '%s' "$output" | sed -n 's/.*edSignature="\([^"]*\)".*/\1/p')"
  if [[ ! "$signature" =~ ^[A-Za-z0-9+/]{86}==$ ]]; then echo "Invalid Sparkle signature for $dmg" >&2; exit 1; fi
  size="$(stat -f%z "$dmg")"
  printf '%s\n' "$signature" > "$prefix-ed-signature.txt"
  printf '%s\n' "$size" > "$prefix-dmg-size.txt"
  if [[ "$architecture" == universal ]]; then
    printf 'MACOS_ED_SIGNATURE=%s\nMACOS_DMG_SIZE=%s\n' "$signature" "$size" >> "$GITHUB_ENV"
  fi
done
