#!/usr/bin/env bash
# Build the Amazon Fire Tablet APK profile with a required touchscreen feature.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
for argument in "$@"; do
  case "$argument" in
    --target|--target=*|-t|-t?*|PLEAZYNG_AUTOMOTIVE_MEDIA=*|--dart-define=PLEAZYNG_AUTOMOTIVE_MEDIA=*)
      echo "The Amazon Tablet profile owns its target and cannot be Automotive." >&2
      exit 2
      ;;
  esac
done
export ORG_GRADLE_PROJECT_pleazyngAmazonTablet=true
exec flutter build apk "$@"
