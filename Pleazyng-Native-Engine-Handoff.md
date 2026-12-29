# Pleazyng native engine handoff

**December 28, 2026 · Local agent · snapetech-org**

Finish the engine update. Build and publish the fork's native binaries, verify them, update every Pleazyng pin together, test the result and push the reviewed pin commit to `snapetech-org/pleazyng` on `main`. Return the evidence listed at the end. Leave app version numbers, app releases, store submissions, signing and announcements alone.

**Live status, 2026-12-29 05:53 UTC:** the engine publication is run [52443561173](https://github.com/snapetech-org/mpv-build/actions/runs/52443561173) on source `cee85c398ef39ac18836f41067587d907a21e16b`. Android (all four ABIs and the AAR), Linux x86_64/aarch64 and Windows x86_64/aarch64 have passed. The patch regression job and all six Apple jobs remain queued without runner assignment on `xcode-27`; no manifest commit or release-group publication exists yet. Follow this run and do not dispatch a duplicate. The latest app head is `31f54e0e21bfc54f39317bce744894a00718e398`, with compact native localization data bundled in the PS5 source. Its PS5 build [52459205315](https://github.com/snapetech-org/pleazyng/actions/runs/52459205315) is running. The preceding build [52457644674](https://github.com/snapetech-org/pleazyng/actions/runs/52457644674) failed because its source bundle omitted localization data; `73db4bd0` added catalogs to the source bundle and build path filter, then build [52458080871](https://github.com/snapetech-org/pleazyng/actions/runs/52458080871) passed build and staged-release verification. It uploaded [PS5 artifact 18119601264](https://github.com/snapetech-org/pleazyng/actions/runs/52458080871/artifacts/18119601264) (593,319,012 bytes; artifact SHA-256 `095c0bc85878d5573021d14f3682f4b22407ca7c275c3842969906b856ba94ca`). Commit `31f54e0e` replaces the full catalog payload with compact data and adds a header-rebuild regression test; its current local `bash ps5/test.sh` passes all 25 tests. The earlier PS5 run [52456863034](https://github.com/snapetech-org/pleazyng/actions/runs/52456863034) on `fcb3b43e` was cancelled after a newer build started. The earlier PS5 build on `a9ddda6e3434fd7d2aa743ab354dd263446901c5` also passed and uploaded the [PS5 artifact](https://github.com/snapetech-org/pleazyng/actions/runs/52453018843/artifacts/18117142569) (SHA-256 `0ca3caebf5f7b32e3d6625178b85d0646d6467795caf73aa24bbcfcc8680bf24`). The app lock still verifies for its old packages, but the strict current-engine-revision check fails until publication completes.

## Starting points

| What to verify | Confirmed revision |
| --- | --- |
| Engine merge on [mpv-build/main](https://github.com/snapetech-org/mpv-build/commit/ad44c72cf3178459ef722e915f4c26c4301db895) | `ad44c72cf3178459ef722e915f4c26c4301db895` |
| Engine's upstream parent | [edde746/mpv-build at 8f92123](https://github.com/edde746/mpv-build/commit/8f921233bb2eecf0a414173ed3982f7c32a03ba6) |
| App changes on [Pleazyng/main](https://github.com/snapetech-org/pleazyng/commit/e94cfca612a05fd2cbf4ca6bac7e8bbc343d2d2b) | `e94cfca612a05fd2cbf4ca6bac7e8bbc343d2d2b` includes [47d151fe7](https://github.com/snapetech-org/pleazyng/commit/47d151fe7d483ca2cc6147773b41e46428d35884) |
| Latest app code commit | [Pleazyng `31f54e0`](https://github.com/snapetech-org/pleazyng/commit/31f54e0e21bfc54f39317bce744894a00718e398), including the newer Dolby Vision and compact PS5 localization source bundle. |
| Newer [Android Profile 7 routing change](https://github.com/snapetech-org/pleazyng/commit/d8aa65aa58941f1159c69efd0ae3d02fc8e4cd57) to preserve | `d8aa65aa58941f1159c69efd0ae3d02fc8e4cd57`, retained by current app main. |
| Decoded PQ measurement and parallel 4K filter | [mpv-build 9d65acc](https://github.com/snapetech-org/mpv-build/commit/9d65acc8f0a8554b844b2b9b5049669aff664dc3) includes the filter, suppression guard and test harness. |
| Embedded Linux and Android routes | [Linux e28a48e](https://github.com/snapetech-org/pleazyng/commit/e28a48e303c4f48c650fe575aefc21ac9b9d1e3f) and [Android 3aa41fc](https://github.com/snapetech-org/pleazyng/commit/3aa41fc7ee2610669b2c79ca5ebcc9975c629087) |
| Windows TV-led renderer | [mpv-build cee85c3](https://github.com/snapetech-org/mpv-build/commit/cee85c398ef39ac18836f41067587d907a21e16b) adds the matching v2 metadata and Windows frame callback. Include the new Windows key in the publication. |
| PS5 Dolby Vision bridge and output changes | [PS5 FLAVA3 Dolby VSIF](https://github.com/snapetech-org/pleazyng/commit/d636d3362282b444fb6a4580ad04fdddb2130e14) and [PS5 Pro Linux DV bridge/KMS checks](https://github.com/snapetech-org/pleazyng/commit/f7d5ef1ea381512cad589e580ab76537de536456) are retained by current app main. |
| Last verified app pin, December 11 | `02b898e1fb7ca57eb2bd6c627d8abcdb070d03aa` |

Both forks contained their respective upstream main tips at review. The engine merge covered 220 upstream commits with 51 conflicts. Pleazyng already contained [Plezy main](https://github.com/edde746/plezy/commit/b3d4e66da12e340c8653c777f85aef5bb777ad97). Selected fixes from the Kotlin line through [a353419e8](https://github.com/edde746/plezy/commit/a353419e81444389f590929c188f84eaf0b90671), newer than [beta.14](https://github.com/edde746/plezy/commit/9d615adf9320b84ba9b9b4eff27c5142d65e6f16), were adapted to Flutter. Preserve those decisions. Do not repeat the merges or replace the embedded FEL stack with upstream release packages.

Read both repositories' `AGENTS.md` files and the [engine merge record](https://github.com/snapetech-org/mpv-build/blob/ad44c72cf3178459ef722e915f4c26c4301db895/docs/runbooks/upstream-2026-12-28.md). It lists the retained and deferred patches. HLS outage handling, cue and seek work, PGS colour, platform timing and dependency upgrades remain separate reviews.

## 1. Confirm live state and avoid duplicate builds

Run the Bash blocks in order in one shell. Use fresh full checkouts in a task-owned scratch directory. On `kspld0`, first verify the NFS/LVM mount and point `TMPDIR` at a task directory under `/mnt/datapool_lvm_media/.codex-tasks/`. Preserve existing worktrees, credentials, caches and active runs.

```bash
set -euo pipefail
gh auth status --hostname github.com
ENGINE=snapetech-org/mpv-build
APP=snapetech-org/pleazyng
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pleazyng-native.XXXXXXXX")
E="$WORK/mpv-build"
A="$WORK/pleazyng"
gh repo clone "$ENGINE" "$E" -- --branch main --single-branch
gh repo clone "$APP" "$A" -- --branch main --single-branch
git -C "$E" merge-base --is-ancestor cee85c398ef39ac18836f41067587d907a21e16b HEAD
git -C "$A" merge-base --is-ancestor 3aa41fc7ee2610669b2c79ca5ebcc9975c629087 HEAD
git -C "$E" log --oneline ad44c72..HEAD
git -C "$A" log --oneline e94cfca61..HEAD
SOURCE=$(git -C "$E" rev-parse HEAD)
printf 'Engine source %s\n' "$SOURCE"
gh run list -R "$ENGINE" -w publish.yml -b main -L 12 \
  --json databaseId,displayTitle,headSha,event,status,conclusion,url
```

Review any newer commits. If ancestry fails, investigate the divergence before proceeding. If a main build is already running, follow it, then refresh both checkouts. A scheduled Windows cache maintenance run does not publish all groups. To check for an existing publication, run the following read-only check. If it passes, skip step 2 and still verify the release assets in step 3.

```bash
if (cd "$E" && python3 - <<'PY'
import subprocess
import sys
groups = ("apple", "android", "linux", "windows")
results = [subprocess.call([sys.executable, "scripts/keys.py", "verify", "--platform-group", g]) for g in groups]
sys.exit(int(any(results)))
PY
); then
  echo "All keys match. Continue at step 3."
else
  echo "Inspect mismatches and run step 2 for stale groups."
fi
```

If the app also passes the strict check on the same revision, skip the pin commit.

## 2. Run the engine checks and publish

For each dispatch, capture the new run URL or use the matching list below. Confirm workflow, main branch, source SHA and start time. Use `gh run watch RUN_ID -R "$ENGINE" --exit-status` with the actual numeric ID. If that command lacks permission, poll `gh run view RUN_ID -R "$ENGINE" --json status,conclusion,headSha,url`. Require a successful result before advancing.

```bash
cd "$E"
python3 scripts/patches.py check
python3 scripts/test_ci_toolchain_workflows.py
bash scripts/test_patches.sh
bash scripts/test_keys.sh
gh workflow run ci.yml -R "$ENGINE" --ref main \
  -f action_tag=ci -f runner_pool_tag=public -f target=checks
gh run list -R "$ENGINE" -w ci.yml -b main --commit "$SOURCE" -L 5
```

After [CI](https://github.com/snapetech-org/mpv-build/actions/workflows/ci.yml) passes, confirm source main is unchanged. Dispatch [Publish binaries](https://github.com/snapetech-org/mpv-build/actions/workflows/publish.yml) once. Use these exact inputs for the web UI if the CLI is unavailable.

```bash
git -C "$E" fetch origin main
test "$(git -C "$E" rev-parse origin/main)" = "$SOURCE"
gh workflow run publish.yml -R "$ENGINE" --ref main \
  -f action_tag=build -f runner_pool_tag=public \
  -f platform_group=all -f apple_runner_pool=hosted
gh run list -R "$ENGINE" -w publish.yml -b main --commit "$SOURCE" -L 5
```

Wait for the **manifest push**. The workflow uploads content-addressed assets to the fork's `binaries-<group>` releases, combines `artifacts.json` and updates `Package.swift` when required. The resulting main commit can differ from the source SHA. A successful upload alone is insufficient.

## 3. Verify the published revision and exact bytes

```bash
cd "$E"
git fetch origin main
git merge --ff-only origin/main
PUBLISHED=$(git rev-parse HEAD)
git log --oneline "$SOURCE"..HEAD
for group in apple android linux windows; do
  python3 scripts/keys.py verify --platform-group "$group"
done
cd "$A"
git fetch origin main
git merge --ff-only origin/main
test -z "$(git status --porcelain)"
APP_BASE=$(git rev-parse HEAD)
PYTHONPATH=scripts python3 - "$E" <<'PY'
import sys
from pathlib import Path
from release_all_platforms import verify_native_release_assets
verify_native_release_assets(Path(sys.argv[1]))
PY
```

That helper checks the fork's release URLs, asset names and GitHub SHA-256 digests against the manifest. It does not launch an app release. If engine source changed while building, reassess the newer source, follow any replacement build and repeat verification. Never rebase an older binary manifest onto newer source.

## 4. Update the app atomically

```bash
cd "$A"
python3 scripts/sync_native_revision.py
python3 scripts/sync_native_revision.py --check
python3 scripts/checks/check_apple_spm_locks.py
python3 - "$PUBLISHED" <<'PY'
import json, sys
from pathlib import Path
lock = json.loads(Path("mpv-build.lock.json").read_text())
assert lock["repo"] == "snapetech-org/mpv-build"
assert lock["commit"] == sys.argv[1], "Engine main moved, repeat step 3"
assert set(lock["nativePackages"]) == {"apple", "android", "linux", "windows"}
print(lock["commit"], sorted(lock["nativePackages"]))
PY
git diff --check
git diff --stat
git status --short
```

Inspect the complete diff. The writer covers the root lock, Android Gradle verification metadata, three Apple Runner projects, both SwiftPM locks per Apple platform, and the static framework probe project. Some files may already match. Verify receipt coverage for Apple slices, Android ABIs, Linux and Windows architectures, ordered PCM, FEL and applicable motion capabilities. Keep all checksums and licensing checks enabled. Never hand-edit the lock or accept `--allow-pinned` as completion.

## 5. Test before pushing

Use the checkout's Flutter SDK pin from `python3 scripts/flutter/load_sdk_pin.py` and its normal native build prerequisites. The handoff revision specifies Flutter 3.47.8. The previous session used a cached Linux private-network library for its Flutter tests. Revalidate against the local build. Run the HDR files separately to isolate player initialization.

```bash
cd "$A"
python3 scripts/test_sync_native_revision.py
python3 scripts/test_set_native_revision.py
python3 scripts/test_fetch_linux_libmpv.py
python3 scripts/test_prepare_native_downloads.py
bash ps5/test.sh
flutter pub get --enforce-lockfile
flutter test --no-pub --concurrency=1 \
  test/screens/libraries/sort_bottom_sheet_test.dart \
  test/screens/libraries/filters_bottom_sheet_test.dart \
  test/services/plex_library_details_test.dart \
  test/services/multi_server_manager_test.dart \
  test/services/video_volume_controller_test.dart \
  test/widgets/volume_control_test.dart \
  test/mpv/dolby_vision_routing_test.dart \
  test/mpv/audio_resume_test.dart \
  test/mpv/player_android_content_frame_rate_test.dart \
  test/media/dolby_vision_playback_test.dart
for file in test/screens/video_player/linux_hdr_startup*_test.dart; do
  flutter test --no-pub "$file"
done
```

Where Ruby and the project's Xcode dependencies are installed, run `ruby tvos/scripts/test_wire_mpv.rb`. Check the current [Android native checks](https://github.com/snapetech-org/pleazyng/actions/workflows/android-native-checks.yml) and [native static analysis](https://github.com/snapetech-org/pleazyng/actions/workflows/native-lint.yml). Resolve regressions from this work and document unrelated failures separately.

Exercise actual builds with the new binaries on available targets. Record the device, OS, sample, selected engine, audio route and observed result.

| Exercise | Expected result |
| --- | --- |
| Pause and resume repeatedly with PCM and passthrough, including after receiver idle | Audio resumes in sync, with no silent video lead, duplicate replay or lost audio track. Test DTS core fallback where supported. |
| Play Profile 7 FEL and Profile 8 on capable and fallback displays | Verify the selected decoder, reconstruction path, output transfer and display mode. Check HDR and SDR fallback for colour errors. Never infer native Dolby Vision from a badge. |
| Resize Android video with controls hidden, then exit and reopen | Correct aspect and crop, launcher refresh rate restored, next playback re-arms the vote. |
| Seek across redirects, interrupt a stream and reconnect, then change subtitles | No duplicated body or indefinite stall. Overlapping and RTL subtitles retain the right size and order. |
| Replace a server login during a health probe, then adjust volume and filters | Old responses cannot mark the replacement offline. Volume respects the accepted ceiling. Date Played and selected filters remain usable. |

On Android, exercise the saved experimental Dolby Vision switch both ways. Check that automatic fallback can reopen eligible clear, on-demand Profile 7 titles on the embedded FEL path. Manual selections, live streams and protected content must keep the selected route. Run `DvOutputPolicyTest` and review the [Android checks on the newer commit](https://github.com/snapetech-org/pleazyng/actions/runs/52424544579).

Evidence before the newer Android routing change included 150 focused Flutter tests, 11 Android C++ cases, eight applied patch stacks and 32 HTTP reconnect cases on each FFmpeg base. Leak detection was disabled for local sanitizer runs. These results predate native publication. Mark untested devices explicitly.

## 6. Commit, verify and report

Start from the clean app checkout used above. Review every path before committing. The staging command selects only the known pin files.

```bash
cd "$A"
git add -- mpv-build.lock.json android/gradle/verification-metadata.xml \
  scripts/apple/static-mpv-framework-probe/Probe.xcodeproj/project.pbxproj
for platform in ios macos tvos; do
  git add -- "$platform/Runner.xcodeproj/project.pbxproj" \
    "$platform/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved" \
    "$platform/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved"
done
git diff --cached --check
git diff --cached --stat
git diff --cached
```

If no pin changes remain, report the existing verified revision. Otherwise confirm the diff is limited to the intended pins, then proceed.

```bash
git fetch origin main
test "$(git rev-parse origin/main)" = "$APP_BASE"
python3 scripts/sync_native_revision.py --check
git commit -m "Pin verified Pleazyng native packages to $PUBLISHED"
PIN_COMMIT=$(git rev-parse HEAD)
git push origin HEAD:main
git fetch origin main
git merge-base --is-ancestor "$PIN_COMMIT" origin/main
git status --short
gh run list -R "$APP" --commit "$PIN_COMMIT" -L 15
```

If app main moves, preserve local work and regenerate the pin on the updated base. Repeat the relevant checks. Never force-push. For a failed workflow, inspect `gh run view RUN_ID -R "$ENGINE" --log-failed`, correct the cause and revalidate. Leave the prior pin in place on any missing group or digest mismatch. If a regression appears after the push, revert only the pin commit through normal Git history, recheck the restored assets and report that strict current-revision validation will remain blocked until the replacement build.

For the Dolby Vision changes, retain evidence from the [decoded-picture tests](https://github.com/snapetech-org/mpv-build/blob/9d65acc8f0a8554b844b2b9b5049669aff664dc3/docs/dv-hdr10plus.md). Verify the Windows Adreno opt-out, the Android Off setting, clear P7, native P8, HDR10+ with existing metadata and untagged HLG. Test Linux TV-led and low-latency output separately per [the HDMI runbook](docs/maintainers/linux-native-dolby-vision.md). Label unobserved receiver behavior as unknown.

**Return to Keith** with links to the engine checks, publication run, published manifest and app pin commit. Include the old and new SHAs, four group results, asset verification, strict preflight, test counts, device coverage, pending checks and any remaining blocker. Distinguish verified source, published binaries and tested playback.
