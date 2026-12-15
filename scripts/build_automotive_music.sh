#!/usr/bin/env bash
# Build the independent host-rendered AAOS Music distribution.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
for argument in "$@"; do
  case "$argument" in
    --target|--target=*|-t|-t?*|PLEAZYNG_AUTOMOTIVE_MEDIA=*|--dart-define=PLEAZYNG_AUTOMOTIVE_MEDIA=*)
      echo "The Automotive wrapper owns its entry point and media profile define." >&2
      exit 2
      ;;
  esac
done
export ORG_GRADLE_PROJECT_pleazyngAutomotiveMedia=true
exec flutter build apk --target lib/main_automotive.dart --dart-define=PLEAZYNG_AUTOMOTIVE_MEDIA=true "$@"
