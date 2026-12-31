#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$(dirname "$0")/../.."
bin="$PWD/tools/roku-tests/node_modules/.bin"
(cd roku && "$bin/bsc" --createPackage false --copyToStaging false --diagnosticLevel error)

# The emulator may exit successfully after an interpreter error. Require
# each suite to reach its explicit success message.
run_suite() {
    local suite="$1" output
    shift
    output=$("$bin/brs" -r roku/tests "$@" "roku/tests/$suite.brs")
    printf '%s\n' "$output"
    grep -q ' passed$' <<< "$output"
}
run_suite room roku/components/{RoomProtocol,RoomMenu,PleazyngScene}.brs
run_suite hls_capture roku/components/OfflineHls.brs
run_suite offline roku/components/{OfflinePolicy,OfflineMenu}.brs
run_suite saved_media roku/components/{SavedMedia,ApiTask,OfflinePolicy}.brs
run_suite dvr roku/components/{PleazyngScene,Dvr}.brs
run_suite video_fallback roku/components/PleazyngScene.brs
run_suite games roku/components/{GameLibrary,PleazyngScene}.brs
run_suite reading roku/components/{Reading,BookPages}.brs roku/source/digest.brs
run_suite music roku/components/{PleazyngScene,Music}.brs
