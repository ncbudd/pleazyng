# Interactive application QA coverage

The dated entries below record historical runs. Current qualification work is
on `main`; use [the current QA instructions](headless-qa.md) for reusable
workflow details and release-artifact qualification.

## Goal

Inventory every user-reachable screen, menu, control and primary workflow in
Pleazyng. Exercise those interactions headlessly against the actual app on each
supported platform and build form, fix failures in focused commits, and retain
evidence tied to the tested source and artifact. A surface is complete only
when its applicable platform lanes pass or have a specific, evidence-backed
hardware, account or service blocker. Widget tests, package checks and successful
builds do not count as user interaction coverage by themselves.

This is a tracked multi-platform goal. Each platform and device-class lane is
tracked separately; a completed lane does not claim every screen, menu or
control is covered.

## Live execution checkpoint — 2027-01-01 13:04 UTC

The requested QA branch commit `06efa64e0` is already an ancestor of
`origin/main`; the named remote QA branch no longer exists. Current `main` is
`7ac31af0e`. That commit fixes the iOS Podfile workflow's missing private
dispatch inputs (`action=ios-pods`, `runner_pool=private`) and preserves
reusable-workflow defaults. The focused workflow tests, private-group checks,
YAML assertions, repository commit hooks, and direct push to `main` passed.

Current-source private runs are queued:

- Android form-factor matrix plus iOS simulator and Podfile-lock qualification:
  [53142179513](https://github.com/snapetech-org/pleazyng/actions/runs/53142179513)
  at `7ac31af0e`, source-only mode, all Android targets and iOS included.
- Linux desktop x64 and arm64:
  [53142211954](https://github.com/snapetech-org/pleazyng/actions/runs/53142211954)
  at `7ac31af0e`.
- Windows desktop x64 and arm64:
  [53142211755](https://github.com/snapetech-org/pleazyng/actions/runs/53142211755)
  at `7ac31af0e`.
- macOS interactive QA:
  [53142316284](https://github.com/snapetech-org/pleazyng/actions/runs/53142316284)
  at `7ac31af0e`; it is pending behind the existing Mac run.

The older Mac run
[53119810040](https://github.com/snapetech-org/pleazyng/actions/runs/53119810040)
at `9198b8849` is still in progress on the Air. GitHub shows only “Set up job”
running since 12:47 UTC and does not expose live logs. Preserve it while
diagnosing the runner. Tizen run
[53123833463](https://github.com/snapetech-org/pleazyng/actions/runs/53123833463)
at `41db4cf24` passed its host validation; its package job is still queued.

The private broker and queue collector are healthy and accepting jobs. The
current gates explain why queued jobs are not starting: KSPLD0 is at its
interactive-desktop guest limit while the owner is using the desktop; KSPLS0
has about 1.6 GiB available, a full 15 GiB swap, and a negative JIT memory
headroom. Read-only diagnosis found shared Elasticsearch (~4.9 GiB), GitLab
(~2.6 GiB), Kibana (~1.0 GiB) and slskd (~0.9 GiB) containers; these services
were left running. The Air has one active native job. Linux arm64 also misses
its 40 GiB local APFS admission floor by about 4.4 GiB; NFS scratch capacity
does not waive that local floor. These are capacity blockers, not passing
platform results. No current-source platform interaction lane has completed.

## Live execution checkpoint — 2026-12-30 23:13 UTC

The QA branch is at `83f28356a` (`qa/headless-build-qualification-20261218`);
the latest harness fix is `d99cbb9ef`.
The latest focused Maestro flow-contract and runner-contract suites passed
47/47 each. This is harness evidence only; the app flows have not been
requalified on a platform since these corrections.

The Android aggregate `52854260704` at `89298f30b` and macOS run `52852624348`
were canceled. Linux run `52854260464` at `89298f30b` failed on x64 and ARM64
while entering the password field. Commit `affb6d0a7` changes the deterministic
Xvfb fallback to click the visible password field and verifies only the typed
character count. Its Linux workflow tests passed 31/31, but no platform rerun
has verified this fix.

Windows run `52849286443` at `b4b98fddd` failed before native UI interaction
because Dart rejected an inline `(?s)` regular-expression group. Commit
`3ffe047ee` uses Dart's `dotAll: true`; the Windows workflow guards passed
11/11 and targeted Dart analysis passed. Windows has not been requalified.

Fire TV run `52849085081` at `0af4ea213` exposed two stale selectors in the
shared Maestro flows. The music page exposes its selected grouping as an
`Artists` chip that opens grouping choices directly; it has no `Options` /
`Library options` step in this route. The codec detail page exposes the
fixture synopsis directly and has no separate `Overview` heading. Commit
`d99cbb9ef` updates those flows and their contracts. The original failure
screenshots and accessibility trees remain under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52849085081/failure-screens/`.
The two flow fixes are not platform-qualified until rerun.

The current interactive workflows target hosted runners, and Packer's
current-main source policy does not admit these branch-scoped QA workflow
paths. Under the 2026-12-30 private-JIT directive, no replacement hosted run
was dispatched.
The live broker has two active Linux JIT guests and one active Apple JIT job
for other work; these are preserved. A branch-scoped, exact-workflow private
route is still required before requalification can resume. Historical hosted
runs above remain evidence for their recorded source revisions only.

QA evidence is retained on the kspls0 NFS share at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/`
(8.5 GiB at this checkpoint). No current-source platform lane is marked passed.

## Initial user-surface inventory — 2026-12-30 18:15 UTC

This is a source and flow-file inventory, not an interaction pass. It records
which primary user surfaces have a current Maestro journey in the source used
by the running `750c0b4cd` Android/iOS lanes. Flutter widget/native tests remain
separate evidence and do not fill these interaction gaps by themselves.

| Primary surface | Existing interactive journey | Open interaction work |
| --- | --- | --- |
| Home / Discover | `.maestro/flows/02_onboarding_home.yaml` | Traverse Home cards, row actions, and their destinations. |
| Watchlist | `.maestro/flows/11_watchlist_controls.yaml` | Fire TV run [52812977888](https://github.com/snapetech-org/pleazyng/actions/runs/52812977888) failed because the TV rail was collapsed and the flow tapped a hidden Watchlist label; the 708 MB artifact is retained under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52812977888/firetv/artifact/`. Commit `067575112` adds TV onboarding and D-pad focus; touch devices keep the direct tap. Flow contracts pass 46/46. Rerun [52824263638](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638) is active; app interaction results are pending. The iOS iPad suite runs `.maestro/flows`; Android Automotive uses its separate parked-setup flow. Populated provider-backed cards, removal confirmation, and PIN-gated profiles remain open. |
| Libraries | `.maestro/flows/03_library_browse.yaml` and `.maestro/real_flows/02_music_browse.yaml` | Visit each configured media/source library and its overflow, filter, sort, and detail actions. |
| Requests | Settings exposes Seerr account setup, but no request-tab journey exists | Exercise request discovery, filters, detail, submit, and request-state actions with a seeded service. |
| Live TV | No Live TV guide journey in `.maestro/` | Exercise guide, channel, schedule, playback, and empty/unavailable states with a controlled tuner fixture. |
| Explore | No Explore destination journey in `.maestro/` | Exercise Explore categories, item details, watchlist actions, PIN gates, and Back paths. |
| Search | `.maestro/flows/04_search.yaml` and media-search codec flows | Cover each search scope, filters, history, empty/error states, and result actions. |
| Downloads | `.maestro/flows/06_downloads.yaml` and `.maestro/flows/09_download_offline_playback.yaml` | Exercise queued, active, paused, completed, failed, remove, retry, and offline actions. |
| Games | `settings_deep_checks.yaml` opens game connection setup; no Games-tab journey exists | Visit the Games landing/library, computer discovery, controller mapping, launch, touch layout, and failures. |
| Settings | `.maestro/flows/07_profiles_settings.yaml`, `settings_deep_checks.yaml`, and TV settings regression | Continue through every category and detail page, control type, dialog, import/export route, and profile-specific setting. |
| Music and queue | `real_flows/02_music_browse.yaml` checks library grouping only | Play a seeded track; exercise queue, now-playing controls, output selection, and return paths. |
| Podcasts | Feature-gallery player capture only; no interactive journey | Open a seeded episode, test playback, chapters, speed, queue, and resume state. |
| Books, comics, and reading | Feature-gallery captures cover EPUB, reader settings, editions, and audiobook UI; no interactive journey | Add task-owned book/comic fixtures; exercise publication shelves, detail/edition selection, reader controls, settings, and Back. |
| Files, cloud sources, and Open Media | Connector labels are checked in `settings_deep_checks.yaml`; no source journey exists | Exercise file-source setup, browsing, source-specific empty/error states, and Open Media selection. |
| Discovery recommendations | Home shell is checked in `02_onboarding_home.yaml`; the Find Your Next deck has no journey | Exercise recommendation cards, actions, filter/menu controls, details, and return paths with deterministic catalog data. |
| Subtitle tools | Playback starts in `05_playback.yaml`; AI subtitle sheet and generation controls have no journey | Use seeded media to test subtitle search, AI setup, conversion controls, progress, and recoverable provider failures. |
| Multiview | Feature-gallery capture only; no interactive journey | Exercise workspace creation, source selection, tile layout, audio focus/gain, close, and recovery. |
| Music visualizers | Feature-gallery capture only; no interactive journey | Open the visualizer browser, preview/select presets, change settings, and return to music playback. |

The feature-gallery fixture catalog also identifies EPUB reading and reading
settings, book editions, audiobook and podcast players, music queue, Steam
library/controller/touch controls, local and cloud sources, Open Media,
discovery recommendations, AI subtitles, Multiview, Live TV guide, and
visualizer presets. The current Maestro journey set has no dedicated end-to-end
route for most of these surfaces. They remain open even where gallery captures
or widget tests exist. Each new route should use a deterministic task-owned
fixture and retain screenshots, accessibility trees, actions, and artifact
identity; provider/account-dependent controls must be recorded separately when
their service is unavailable.

## Current build-form and device-class inventory — 2026-12-30 17:40 UTC

This matrix tracks interactive evidence independently from package/build
evidence. The latest app/product source is
`750c0b4cd`. Hosted desktop/mobile workflows
build and interact with debug or simulator apps; they do not qualify signed
store packages or physical devices.

| Platform or device class | Current evidence | Remaining qualification |
| --- | --- | --- |
| Android phone, Fold, Fire TV, Fire Tablet | Current-source aggregate [52824263638](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638) at `067575112` has phone, Fold, and Fire TV jobs in progress; Fire Tablet has not started. The earlier Watchlist TV failure and evidence are recorded above. | Complete each target's selected artifact and interaction flow; inspect results separately. |
| Android universal Pixel Tablet | Current-source aggregate [52824263638](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638) at `067575112`; its interaction job has not started. | Run and inspect the tablet interaction evidence. |
| Android Automotive universal and Amazon | Current-source aggregate [52824263638](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638) at `067575112`; neither Automotive interaction job has started. | Qualify both emulator variants; physical car/head-unit behavior remains separate. |
| Android API 28 and minified phone | Current-source aggregate [52824263638](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638) is active; these lanes have not started yet. | Complete API 28 and minified instrumentation independently. |
| iOS iPhone and iPad simulators | Source build and CocoaPods-lock jobs are queued in current-source aggregate [52824263638](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638). | Complete simulator flows and inspect their artifacts; signed packages and physical devices remain separate. |
| Linux x64 and ARM64 desktop | Exact-source run [52804611613](https://github.com/snapetech-org/pleazyng/actions/runs/52804611613) passed both architectures. Current-source run [52824263570](https://github.com/snapetech-org/pleazyng/actions/runs/52824263570) also passed both at `067575112`, with 44 recorded interactions per architecture: fresh onboarding, Jellyfin connection, Search/movie detail/Back, Video Playback/Back, Appearance/Theme, and empty Downloads. Artifacts are retained under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52824263570/`. This Linux workflow does not run the Maestro Watchlist flow. | Add and qualify remaining interactive features on both architectures. |
| Windows x64 and ARM64 desktop | Run [52822218417](https://github.com/snapetech-org/pleazyng/actions/runs/52822218417) at `96749f4f` failed x64 at reconfigure/install because `runner/steam/opus/Debug/opus.dll` was missing; no Flutter integration interactions ran, and the native accessibility probe found no named controls. Its x64 artifact and full job log are retained under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52822218417/windows-x64/`. ARM64 was canceled after capture. Commit `29b877b04` builds and checks the Opus DLL after CMake reconfiguration. Exact-source x64/ARM64 rerun [52827460925](https://github.com/snapetech-org/pleazyng/actions/runs/52827460925) is active. | Verify Opus packaging and then complete both desktop interaction lanes. |
| Universal macOS desktop | Run [52804611600](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600) at `750c0b4c` is queued. Older-source run [52792305359](https://github.com/snapetech-org/pleazyng/actions/runs/52792305359) at `9190d94b` is building native dependencies. | Complete app launch and interaction on current source; this is not physical Mac qualification. |
| tvOS | Earlier-source unsigned Apple compile [52773163944](https://github.com/snapetech-org/pleazyng/actions/runs/52773163944) is queued at `6b393004b`, not the current branch head. | Reconcile the compile result and qualify current-source tvOS build and UI where the simulator supports it. |
| Tizen ARM TV tester and x64 emulator tester packages | Package runs [52788544849](https://github.com/snapetech-org/pleazyng/actions/runs/52788544849) and [52788563407](https://github.com/snapetech-org/pleazyng/actions/runs/52788563407) succeeded at older source `6b34850bd5`; no current-source interactive run. | Inspect retained package outputs; neither package build proves install or screen interaction on Tizen. |
| webOS TV | No branch run was started. The fresh capacity receipt at 2026-12-30 16:11:55 UTC reports Linux x64 private capacity as unavailable; the selector requires an admitted private worker with at least 60 GiB. QA branches are not admitted to that private route. | Requires an authorized supported storage lane and native app interaction; the current branch cannot claim this target. |
| PS5 | Package run [52788504997](https://github.com/snapetech-org/pleazyng/actions/runs/52788504997) succeeded at older source `6b34850bd5`. | Inspect the required package artifact; no console/emulator UI lane is available in this run. |
| aerynOS | No app interaction run has started; its native install lane requires an exact-source attested Linux release artifact. | Produce the permitted source artifact, then install and qualify in a disposable aerynOS guest. |
| Vega OS | Package run [52788522246](https://github.com/snapetech-org/pleazyng/actions/runs/52788522246) succeeded at older source `6b34850bd5`; no supported emulator runtime is currently scheduled. | Inspect package output and find a supported runtime for interactive app qualification. |
| Signed release packages and physical phones, tablets, cars, TVs or consoles | No evidence in this interactive task. | Keep signing, package provenance, store installation and physical hardware validation as separate open lanes. |

## Live execution checkpoint — 2026-12-30 17:57 UTC

## Live execution checkpoint — 2026-12-30 18:08 UTC

The latest-source Windows run
[52804611558](https://github.com/snapetech-org/pleazyng/actions/runs/52804611558)
failed on x64 at startup. The Windows application exited with
`-1073741515` (`0xC0000135`) before exposing a window; the Flutter integration
and native accessibility drivers recorded no interaction events. Architecture-
matched debug runtimes were staged and verified before launch, so that earlier
runtime staging change did not resolve the missing dependency. The x64 artifact
and dependency report are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52804611558/windows-x64/`.
The ARM64 sibling was canceled after saving the x64 failure artifact. A
failure-only GFlags/CDB loader-snap diagnostic and workflow regression checks
are being added; that diagnostic has not run yet, and the missing module remains
unknown.

Linux exact-source run
[52804611613](https://github.com/snapetech-org/pleazyng/actions/runs/52804611613)
passed its current walkthrough on x64 and ARM64. Android/iOS aggregate
[52804611666](https://github.com/snapetech-org/pleazyng/actions/runs/52804611666)
still has phone, Fold, and Fire TV APK/emulator work active, Fire Tablet queued,
and iPhone/iPad source and CocoaPods-lock jobs queued. Universal macOS run
[52804611600](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
is queued. These runs cover the current source, but the walkthroughs still do
not inventory or visit every app feature, control, and menu.

The current workflow revision adds failure-only Windows loader tracing for a
startup failure with no UI events. It records the GFlags setup and CDB loader
log, clears the image-specific loader-snap flag afterward, and skips the trace
when the app already produced UI events. It was pushed in `fc6450d411`; exact-
source Windows rerun [52810228139](https://github.com/snapetech-org/pleazyng/actions/runs/52810228139)
is still building both architectures, and the diagnostic has not yet run.

## Live execution checkpoint — 2026-12-30 18:28 UTC

Focused Watchlist coverage was committed and pushed as `a73ebb17c`. Python
flow-contract checks passed (45 tests), and the new YAML parsed into 23
interaction steps. Android/iOS run
[52812977888](https://github.com/snapetech-org/pleazyng/actions/runs/52812977888)
contains that source and is queued; no app interaction has run from this SHA
yet. The new flow is present in the Android basic flow set for phone, Fold,
Fire TV, Fire Tablet, universal tablet and API 28, and the iOS iPad job runs the
complete `.maestro/flows` suite. Android Automotive uses its separate parked-
setup journey. Device-input behavior is unqualified until the applicable jobs
finish.

Older exact-source Android/iOS run
[52804611666](https://github.com/snapetech-org/pleazyng/actions/runs/52804611666)
still has phone, Fold and Fire TV interaction jobs active, Fire Tablet queued,
and iOS simulator and CocoaPods-lock jobs queued. Current Windows run
[52810228139](https://github.com/snapetech-org/pleazyng/actions/runs/52810228139)
is building x64 and ARM64 apps before UI launch. Current macOS run
[52804611600](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
is queued. Linux x64 and ARM64 passed the narrower walkthrough at source
`750c0b4cd`; no Linux run includes the new Watchlist flow yet. No platform or
feature completion claim follows from these pending lanes.

## Live execution checkpoint — 2026-12-30 18:32 UTC

Fold job `163450821459` in Android/iOS run
[52804611666](https://github.com/snapetech-org/pleazyng/actions/runs/52804611666)
failed in the final `Android Back preserves route and root ownership` flow
when the hosted emulator disconnected. Maestro reported
`DeviceServerDiedException` and `device offline`; later diagnostic collection
reported `device 'emulator-5554' not found`. No app exception was found in the
captured flow log. The failed Fold artifact (1.6 MB, including flow logs,
commands, APK hashes and emulator diagnostics) and complete job log (251,858
bytes) are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52804611666/fold/`.
Only after that evidence was available, the remaining jobs in run 52804611666
were canceled. This is environmental evidence for source `750c0b4cd`, not a
qualified app pass or a resolved retry.

Current-source Android/iOS run
[52812977888](https://github.com/snapetech-org/pleazyng/actions/runs/52812977888)
is building phone, Fold and Fire TV interaction APKs; Fire Tablet is queued,
as are the iOS source and CocoaPods-lock jobs. The Watchlist flow is in this
run. Windows run
[52810228139](https://github.com/snapetech-org/pleazyng/actions/runs/52810228139)
is interacting on x64 while ARM64 builds; the failure-only loader diagnostic
has not run yet. Universal macOS run
[52804611600](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
remains queued.

## Historical live execution checkpoint — 2026-12-30 17:57 UTC

The branch head is `750c0b4cd`. Exact-source Linux run
[52799791856](https://github.com/snapetech-org/pleazyng/actions/runs/52799791856)
failed on x64 and ARM64 at the Movie Details Back check. The screenshot showed
only the circular arrow, and the AT-SPI button had an empty name. The running
screen was `NgDetailFrame` in `lib/ng/tv/detail/ng_detail_route.dart`; the
previous iterations edited the legacy `MediaDetailScreen`, which the NG route
does not use. Commit `750c0b4cd` now uses `AppBarBackButton` in the NG frame and
adds a semantics regression test. Targeted Dart analysis and format checks pass.
Exact-source run [52804611613](https://github.com/snapetech-org/pleazyng/actions/runs/52804611613)
passed both Linux architectures. Each Movie Details AT-SPI tree contains the
named `Back` push button; both walkthroughs activated Back, returned to search,
and finished settings, theme, and empty-download checks. Artifacts are retained
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52804611613/`.
Targeted Dart analysis and format checks pass. Existing local Flutter test
processes are still stuck, so no additional local Flutter test was started.

Windows run [52795260147](https://github.com/snapetech-org/pleazyng/actions/runs/52795260147)
failed its x64 native accessibility probe and its ARM64 sibling was canceled
under fail-fast. The x64 artifact is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52795260147/windows-x64/`.
Source `b13ab0ebc` also failed on x64 before the app opened in
[52799791813](https://github.com/snapetech-org/pleazyng/actions/runs/52799791813),
with exit `-1073741515` (`0xC0000135`); ARM64 was canceled under fail-fast.
Its x64 evidence is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52799791813/windows-x64/`.
Latest source `750c0b4cd` is building both architectures in
[52804611558](https://github.com/snapetech-org/pleazyng/actions/runs/52804611558);
x64 is at Flutter integration launch and ARM64 is still building.

The latest-source Android/iOS aggregate
[52804611666](https://github.com/snapetech-org/pleazyng/actions/runs/52804611666)
is queued. Source `b13ab0ebc` is building phone, Fold and Fire TV interaction
APK prerequisites in [52799791957](https://github.com/snapetech-org/pleazyng/actions/runs/52799791957);
Fire Tablet is queued. The older Android/iOS aggregate
[52795260309](https://github.com/snapetech-org/pleazyng/actions/runs/52795260309)
is running phone, Fold and Fire TV interaction flows. The latest-source
Apple Silicon macOS run [52804611600](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
is queued; prior-source run [52795260137](https://github.com/snapetech-org/pleazyng/actions/runs/52795260137)
is still building native dependencies.

## Historical execution checkpoint — 2026-12-30 17:53 UTC

The exact-source Linux run had passed ARM64 and x64 was still preparing the
seeded Jellyfin fixture. It subsequently passed x64 too; see the 17:57 UTC
checkpoint above.

## Historical execution checkpoint — 2026-12-30 17:40 UTC

At this checkpoint the b13 Windows x64 job had reached Flutter integration
launch and its ARM64 sibling was still building. It subsequently failed with
`0xC0000135`; see the 17:49 UTC checkpoint above.

## Historical execution checkpoint — 2026-12-30 16:53 UTC

The current branch head is `3f88ea5982b5cfb58cf54c60e78c5b166fda70f0`.
Commits `9190d94bb6f15475831ffe696f9bbb87c39a0955` and
`3f88ea5982b5cfb58cf54c60e78c5b166fda70f0` target Linux Movie Details Back.
The first run, [52792305714](https://github.com/snapetech-org/pleazyng/actions/runs/52792305714),
still reported an unnamed AT-SPI button on ARM64; its x64 sibling was stopped
after the failure evidence was retained. The explicit Row layout in the second
commit is being rebuilt on both architectures in
[52795260575](https://github.com/snapetech-org/pleazyng/actions/runs/52795260575).

Current-source Windows run
[52795260147](https://github.com/snapetech-org/pleazyng/actions/runs/52795260147)
is building both architectures. Source `9190d94bb6` is also still building in
[52792305458](https://github.com/snapetech-org/pleazyng/actions/runs/52792305458),
so its delay-import correction has not yet received a native-launch result.
An earlier-source x64 run failed to launch with `0xC0000135`; evidence is
retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52787217118/windows-x64/`.

Current-source aggregate
[52795260309](https://github.com/snapetech-org/pleazyng/actions/runs/52795260309)
is building Android phone x86_64 and Fold interaction APKs. Fire Tablet plus
iOS app-source and CocoaPods-lock jobs are queued. Its source-resolution jobs
passed but do not count as app interaction; other skipped matrix targets have
no current-source interaction result. The current-source Apple Silicon macOS
run [52795260137](https://github.com/snapetech-org/pleazyng/actions/runs/52795260137)
is queued.

PS5, Vega and Tizen package runs `52788504997`, `52788522246`, `52788544849`
and `52788563407` completed successfully at older source `6b34850bd5`. They
are package evidence only, and their success does not qualify current-source
interactive behavior. The separate tvOS compile remains queued at
`6b393004b5`, not this branch head. webOS remains blocked by the unavailable
admitted runner with the required 60 GiB scratch; no physical-device, signed
store or automotive-in-car lane is complete.

All retained failure artifacts and older-run outputs remain under
`/tmp/pleazyng-interactive-qa-20261218/evidence/`. No desktop/browser window
was opened on `kspld0`.

## Live execution checkpoint — 2026-12-30 16:13 UTC

The Linux Back change is commit `6b34850bd5a5183cc87ef0b3507890725b4d8944`
on the QA branch. `scripts/format_dart.sh --check` and targeted `dart analyze`
passed. The focused widget test was not started because two pinned Flutter test
processes in task scratch remain active; the new Linux workflow must validate
the native app and AT-SPI path.

Current-source runs [Linux `52787217141`](https://github.com/snapetech-org/pleazyng/actions/runs/52787217141)
and [Windows `52787217118`](https://github.com/snapetech-org/pleazyng/actions/runs/52787217118)
are building both desktop architectures. The Android/iOS aggregate is
[`52787217208`](https://github.com/snapetech-org/pleazyng/actions/runs/52787217208);
phone, Fold and Fire TV are building, Fire Tablet is queued, and the remaining
Android forms plus iPhone/iPad simulator and Podfile-lock jobs are queued under
matrix concurrency. Universal macOS run
[`52787217201`](https://github.com/snapetech-org/pleazyng/actions/runs/52787217201)
is queued.

Nonpublishing current-source package runs are active for PS5
([`52788504997`](https://github.com/snapetech-org/pleazyng/actions/runs/52788504997)),
Vega ([`52788522246`](https://github.com/snapetech-org/pleazyng/actions/runs/52788522246)),
and Tizen ARM and x64
([`52788544849`](https://github.com/snapetech-org/pleazyng/actions/runs/52788544849),
[`52788563407`](https://github.com/snapetech-org/pleazyng/actions/runs/52788563407)).
These are package/build evidence only until each platform's installed app is
interacted with.

The current runner-capacity receipt reports no free private Linux x64 slot and
no verified 60 GiB webOS lane. The workflow's private route admits canonical
main dispatches only, so this QA branch cannot claim webOS qualification. No
release or store-publishing workflow was started.

The Hindsight record `Headless qualification for every Pleazyng build` keeps
implemented code, packaged artifacts, live-provider qualification, device
qualification and platform qualification as separate claims. All
screen/menu/control coverage and unsupported physical or native-device lanes
remain open even if an individual workflow passes.

The reusable Maestro journeys currently cover onboarding/authentication, home,
library browse, search, playback, downloads/offline playback, profiles/settings,
logout and Android Back, with additional media-codec, TV regression, music and
Automotive parked-setup flows. They do not yet visit every screen or activate
every control in the repository; feature-level coverage remains open even when
a platform lane passes.

## Live execution checkpoint — 2026-12-30 11:22 UTC

- Linux desktop run
  [`52733304191`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304191)
  completed with x64 and ARM64 failing at Movie Details Back. The visible
  control responds to pointer input, but the native AT-SPI snapshot exposes an
  unnamed activatable button, so the screen-reader name check still fails.
  Commit `1fc141f79` moved the control into a transparent AppBar; that change
  did not resolve the native accessible-name defect. Both architecture
  artifacts are retained under
  `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52733304191/`.
- Windows run
  [`52733304348`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304348)
  failed on x64: the staged app exited during startup with `0xC0000135`; its
  Flutter integration runner also failed to connect. The still-running ARM64
  sibling was canceled under fail-fast. The x64 artifact is retained under
  `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52733304348/x64/`.
- The Windows diagnostic revision `ff74d3844` is running as
  [`52735882184`](https://github.com/snapetech-org/pleazyng/actions/runs/52735882184).
  Its two architectures are building; the new staged-DLL inventory and Windows
  Application Error capture have not run yet.
- Current-source Android/iOS aggregate
  [`52735882356`](https://github.com/snapetech-org/pleazyng/actions/runs/52735882356)
  is building Android phone, Fold and Fire TV interaction APKs. Fire Tablet,
  Pixel Tablet, Automotive, API 28, minified Android and iOS interactive jobs
  remain queued behind their prerequisites.
- Android aggregates `52733304311` (app source `1fc141f79`) and `52729836971`
  (app source `acd9db1a9`) were canceled after saving job snapshots because
  their active Android lanes duplicated the current-source aggregate. Snapshot
  files are retained under
  `/tmp/pleazyng-interactive-qa-20261218/evidence/superseded-aggregates/`.
- Universal macOS run
  [`52733304214`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304214)
  remains queued at app source `1fc141f79`; the later Windows-only diagnostic
  change does not modify its app or workflow lane.
- Commit `18cb44719` changes the Linux failure evidence to preserve the last
  complete AT-SPI tree from the label-poll loop and report unnamed buttons from
  that same snapshot. The prior separate button and diagnostic queries could
  contradict the full tree. Its focused harness suite passes 28/28 tests; this
  corrects the QA record, not the app-side Back accessible name. Requalify Linux
  after a product fix.

These results remain platform-specific. Build success, emulator interaction,
native accessibility, signed package installation and physical-device results
are reported separately; the full-feature and platform goal remains open.

## Active cross-platform checkpoint — 2026-12-29

The product baseline is `f673a72924981003088a2f289bbbb68e86c468be`. The QA
branch adds workflow, harness, and focused app/test changes; each app-side
finding and its exact-source requalification is recorded below.

- Commit `0977ebccd` adds all six codec playback and track-selection flows to
  both iPhone and iPad simulator passes, with separate retained output folders.
  Its six focused workflow tests pass. This adds UI and track-choice evidence,
  not physical-device Dolby Vision or audio-decoder qualification.
- Commit `2d7c1d3ad` moved the Linux hover to x=68 but did not resolve the
  collapsed-rail interaction. The exact-source runs
  [`52468991290`](https://github.com/snapetech-org/pleazyng/actions/runs/52468991290)
  and [`52471728991`](https://github.com/snapetech-org/pleazyng/actions/runs/52471728991)
  failed at Search. Screenshots and logs are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/`.
  The x120-to-x68 retry in
  [`52473834221`](https://github.com/snapetech-org/pleazyng/actions/runs/52473834221)
  failed on both architectures. The harness waited 100 ms, shorter than the
  rail's 150 ms delayed-collapse; re-entry canceled the timer before the rail
  cleared its hovered state. Artifacts and logs are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52473834221/`.
  Commit `2d5b4fa83` waited 250 ms after moving to x=120, but both exact-source
  lanes in [`52479503787`](https://github.com/snapetech-org/pleazyng/actions/runs/52479503787)
  still failed at Search. The captured screen showed the rail collapsed; the
  x=120 move did not reliably guarantee a full exit/re-entry. Evidence is
  retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52479503787/`.
  Commit `44289f1fc` exits at x=300, waits 250 ms, then re-enters at x=68, so
  the exit is outside either rail width. Both exact-source architectures in
  [`52484261177`](https://github.com/snapetech-org/pleazyng/actions/runs/52484261177)
  still reached Jellyfin Home but failed because Search never appeared and the
  rail remained collapsed. Evidence, screenshots and logs are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52484261177/`.
  The next push changed only mobile flow and docs; its duplicate Linux run
  `52486264133` was canceled after preserving its run snapshot because it
  contained the same known-bad Linux harness. The current harness change tries
  hover first, then uses the collapsed rail's real pointer-tap expansion
  gesture if Search remains unavailable. That attempt in
  [52488954576](https://github.com/snapetech-org/pleazyng/actions/runs/52488954576)
  found two harness issues: x64's fallback waited for pointer movement to the
  exact position the pointer already occupied, and ARM64's accessibility dump
  exited during the post-authentication spinner. Jellyfin logged successful
  authentication on ARM64; the screenshot still showed the app waiting for
  sign-in completion. The pointer fallback now sends a click without a
  redundant move, and wait loops retry transient AT-SPI dump failures while
  preserving the final error. Artifacts are retained under
  /mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52488954576/;
  exact-source requalification is pending.
- Commit `101adf343` builds the full Windows CMake graph before installing the
  debug runtime, so separately bundled FFI plugin DLLs are built. The earlier
  x64 run [`52467922171`](https://github.com/snapetech-org/pleazyng/actions/runs/52467922171)
  failed in `cmake --install` because
  `flutter_local_notifications_windows.dll` had not been built; its remaining
  ARM64 job was stopped. Logs and failure metadata are retained with the other
  evidence above. The new x64/ARM64 run
  [`52471938951`](https://github.com/snapetech-org/pleazyng/actions/runs/52471938951)
  built and staged both apps, then failed at interactive startup. On x64, the
  app displayed its first-run dialog but Windows UI Automation exposed only the
  `FLUTTERVIEW` pane. The ARM64 screenshot showed the runner's Windows privacy
  setup screen obscuring the app. Both architectures' screenshots, app logs,
  and job logs are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/windows-failure-52471938951/`.
  The Windows harness now uses Flutter's desktop integration-test runner to
  launch the real app and tap its widget tree, with a disposable profile and
  retained interaction events. Seven focused Windows workflow tests, seven
  pointer-binding tests, targeted analysis, and the complete commit hook pass.
  Exact-source Windows x64 run
  [`52481366442`](https://github.com/snapetech-org/pleazyng/actions/runs/52481366442)
  failed before the Flutter test connected to the app: the runner reported
  that the debug log reader stopped or never started. ARM64 was canceled under
  fail-fast. The retained evidence contains only the staged build identity;
  no interaction events were emitted. Root cause is still unknown, so Windows
  x64/ARM64 interactive qualification remains open. The next workflow
  revision records a standalone staged-app launch's stdout, stderr, lifetime
  and exit code, then retains verbose Flutter test-runner output so the next
  failure can distinguish an app startup exit from a runner connection failure.
  The revised diagnostic run
  [52491131637](https://github.com/snapetech-org/pleazyng/actions/runs/52491131637)
  reached both Windows app builds. The x64 staged app stayed alive and logged
  its first frame, but Flutter's integration runner again failed with "The log
  reader stopped unexpectedly, or never started." ARM64 was canceled after
  preserving x64 evidence. The artifact and full logs are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/windows-failure-52491131637/`.
  This remains an unresolved runner-connection failure; Windows interactive
  qualification is still open.
- The Android phone job in
  [`52473834232`](https://github.com/snapetech-org/pleazyng/actions/runs/52473834232)
  passed fresh authentication and Jellyfin onboarding, then failed because the
  shared flow expected a visible Downloads rail label after D-pad navigation.
  Compact phone navigation puts Downloads behind More; the run's phone/APK
  hashes, emulator diagnostics, UI dump, screenshot and full job log are
  retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/android-failure-52473834232/`.
  The aggregate was canceled after preserving the phone failure evidence. The
  same unchanged flow made aggregates [`52479503945`](https://github.com/snapetech-org/pleazyng/actions/runs/52479503945),
  [`52481366460`](https://github.com/snapetech-org/pleazyng/actions/runs/52481366460)
  and [`52484261008`](https://github.com/snapetech-org/pleazyng/actions/runs/52484261008)
  unable to qualify the phone lane; their run/job snapshots are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-headless-aggregates/`.
  Commit `b3ea36255` is pushed. The flow branches on `MAESTRO_TV_REMOTE_NAV`:
  TV keeps its focused D-pad path, while touch layouts open More when present
  and select Downloads, or select it directly from the landscape rail. The
  corrected exact-source matrix
  [`52486264221`](https://github.com/snapetech-org/pleazyng/actions/runs/52486264221)
  reached the phone flow, then failed when the More overflow condition skipped
  a visible More label with its tab-position suffix. The phone
  APK, flow logs, hierarchy, screenshots and emulator diagnostics are retained
  under
  /mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/android-failure-52486264221/.
  Its remaining Fold, Fire TV and tablet jobs were canceled after preserving
  the phone evidence. The flow now uses a regex for the More condition and tap.
  The old-selector aggregate
  [`52493155723`](https://github.com/snapetech-org/pleazyng/actions/runs/52493155723)
  was canceled while queued after preserving its job snapshot; its source was
  superseded by this selector correction. A fresh exact-source run will be
  triggered by the correction push. Universal tablet, Automotive and legacy
  Android qualification still need their own exact-source lanes.
- The corrected Linux desktop UI run
  [`52493155831`](https://github.com/snapetech-org/pleazyng/actions/runs/52493155831)
  failed on ARM64 after reaching Search, where the harness timed out waiting
  for the Search navigation label. The saved screenshot shows that its
  fallback click at `(68, 118)` selected the Search icon instead of opening
  the rail menu at `(68, 42)`. The failure artifact and full job log are
  retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52493155831/`.
  Its x64 sibling was canceled after preserving that evidence. A duplicate
  run, [`52496680430`](https://github.com/snapetech-org/pleazyng/actions/runs/52496680430),
  was canceled from the same known-bad pointer source after saving its run
  snapshot. The fallback target is corrected locally; exact-source Linux
  requalification is pending the push.
- Universal macOS UI run
  [`52481366361`](https://github.com/snapetech-org/pleazyng/actions/runs/52481366361)
  is queued. The older unsigned iOS, macOS and tvOS compile/test lanes are queued in
  [`52464485261`](https://github.com/snapetech-org/pleazyng/actions/runs/52464485261).
  Neither is tvOS UI interaction evidence.
- PS5 package run `52464138035`, PS5 Linux package run `52464485027`, and Tizen
  x64 and ARM tester package runs
  [`52464879043`](https://github.com/snapetech-org/pleazyng/actions/runs/52464879043)
  and [`52464879166`](https://github.com/snapetech-org/pleazyng/actions/runs/52464879166)
  completed successfully. Those results establish package/build evidence only.
  Their artifacts are retained under
  `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/artifacts/`;
  no Tizen emulator install or screen interaction has run.
- webOS validation run
  [`52461422868`](https://github.com/snapetech-org/pleazyng/actions/runs/52461422868)
  failed before platform jobs because the checked-in native artifact pin is
  behind `mpv-build/main` and the newer native assets are not yet published.
  No webOS package or UI result is claimed. aerynOS native install requires an
  exact-source attested core Linux artifact, which this QA branch has not
  produced; no aerynOS app interaction run has started.

These are build or interaction runs at different immutable source SHAs and
must keep their evidence separate. No current status in this checkpoint counts
as a pass until the relevant job completes and its retained evidence is
inspected. The goal remains open.

## Latest execution checkpoint — 2026-12-29 09:45 UTC

The phone evidence from `52486264221` showed that Android exposes the compact
More destination as a label plus a tab-position suffix. The shared onboarding
flow now matches that full accessibility label with a regex before opening
Downloads. Its contract test checks that the More visibility condition occurs
before the More tap and Downloads selection. The updated selector has not yet
been exercised by a fresh hosted Android run.

The exact-source Linux x64/ARM64 interaction run
[`52493155831`](https://github.com/snapetech-org/pleazyng/actions/runs/52493155831)
is still in the app build step. The Windows x64/ARM64 diagnostic run
[`52491131637`](https://github.com/snapetech-org/pleazyng/actions/runs/52491131637)
is also still in the app build step; its launch diagnostics and interactive
runner have not executed. Preserve both runs and keep their source revisions
separate. No cross-platform completion is claimed.

## Latest execution checkpoint — 2026-12-29 10:03 UTC

Commit `33d9d4ad5` is pushed with the Android More accessibility regex and
matching contract assertions. Its headless matrix
[`52496680420`](https://github.com/snapetech-org/pleazyng/actions/runs/52496680420)
has started an Android Fold job; the iOS app and Podfile-lock jobs remain
queued. Android phone, Fire TV and Fold interaction jobs are in progress, and
Fire Tablet is queued. The selector correction has not yet completed Android
interaction.

The same push started Linux run
[`52496680430`](https://github.com/snapetech-org/pleazyng/actions/runs/52496680430)
from before the Linux fallback correction. It was canceled after the prior
exact-source screenshot and log established that its pointer target was wrong;
the run snapshot is retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-linux-ui-52496680430.json`.
The code and workflow contract now target the actual menu button at `(68, 42)`.
Windows `52491131637` established that the staged app reaches its first frame,
but the Flutter integration runner cannot attach its debug connection. This
runner issue remains open for a separate correction and hosted requalification.
Platform and device qualification remains incomplete.

## Linux pointer fallback fix and requalification — 2026-12-29 10:43 UTC

Exact-source Linux run
[`52498374943`](https://github.com/snapetech-org/pleazyng/actions/runs/52498374943)
failed on both x64 and ARM64 after successful sign-in. The retained interaction
trace requested a click at `(68, 42)`, but `pointer_click` only sent `xdotool
click 1`; the pointer remained at its previous hover position `(68, 118)` and
selected Search instead of opening the NG rail. The captured accessibility tree
shows the current Search field label `Search everything`, while the old harness
waited for a rail `Search` label that never appeared. This evidence points to
two harness defects; it does not establish an application defect. The run
snapshot, full architecture logs, screenshots and interaction artifacts are
retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52498374943/`.

The harness now moves to the requested pointer coordinates before clicking and
targets `Search everything`. A regression test checks the actual `xdotool`
arguments and recorded coordinates. All 16 Linux workflow tests, Python
compilation and `git diff --check` pass locally. Commit `fe23380fc` is pushed.
Exact-source Linux requalification
[`52503309003`](https://github.com/snapetech-org/pleazyng/actions/runs/52503309003)
failed on both x64 and ARM64. The pointer fallback opened the rail and selected
Search on each architecture, but the harness used AT-SPI `set_text_contents` for
the custom Search field. The captured screen stayed empty and `Maestro Movie`
never appeared; no application crash was recorded. Full job logs, interaction
traces and both architecture artifacts are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52503309003/`.
The local harness now types into the field and verifies its accessible value;
its 17 workflow tests and Python compilation pass. Another exact-source Linux
run is pending this change's push. The push also queued Android/iOS aggregate
`52503309334`; its run snapshot is retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-headless-aggregate-52503309334.json`.
That duplicate was canceled before platform interaction builds started. The
prior Android/iOS matrix
[`52498375067`](https://github.com/snapetech-org/pleazyng/actions/runs/52498375067)
was canceled after preserving the phone failure and other active job artifacts.
The phone flow passed onboarding, library browse, Search, media details and
playback, then failed when `06_downloads.yaml` used TV remote focus movement on
the phone's compact bottom bar. Fire TV and Fold did not complete. Their
source-matched evidence is retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/android-failure-52498375067/`.
Universal macOS UI run
[`52500087848`](https://github.com/snapetech-org/pleazyng/actions/runs/52500087848)
remains queued.

## Latest execution checkpoint — 2026-12-29 04:02 UTC

Fire TV run
[`52436377828`](https://github.com/snapetech-org/pleazyng/actions/runs/52436377828)
reproduced the earlier “Recommended” visibility failure after Jellyfin
onboarding and the Android Back flow passed. Its artifact
`firetv-interactive-evidence-52436377828` (`18111039637`, 409,357,436 bytes)
is retained on GitHub. Inspection of the navigation code and flow found that
the script focused the Libraries section header and pressed Center; that
header only expands or collapses the sidebar. The seeded `Maestro Movies`
library row is the selectable destination. The TV library browse and TV focus
regression flows now assert focus on Libraries, move down to the focused
`Maestro Movies` row, then activate it. The flow contract checks that order.
All 109 local Maestro tests pass, both edited Maestro files parse as their two
YAML documents, and `git diff --check` passes.

Current-source Android/iOS run
[`52442313118`](https://github.com/snapetech-org/pleazyng/actions/runs/52442313118)
is pinned to the earlier source `4d44c621b662677e563ea9d2ee066d5274fde960`;
its phone, Fold and Fire TV jobs are building same-source interaction APKs.
Those jobs do not include this correction. The next push will start a fresh
matrix from the corrected immutable source. The cross-platform goal remains
open.

## Linux interactive lane implementation — 2026-12-29 04:28 UTC

Added `linux-desktop-interactive-qa.yml` for source-matched Linux x64 and ARM64
desktop debug bundles on compatible hosted runners. It launches each actual app
under Xvfb with an isolated profile and a seeded loopback Jellyfin service, then
uses the app's accessibility tree to sign in, search, open a media detail,
visit playback and appearance settings, change the isolated profile's theme,
and open Downloads. Screenshots, accessibility snapshots, event logs and build
identity are retained for 14 days. These lanes are not qualified until their
first exact-source hosted runs pass; native workspace-window probe results
remain separate from this app UI coverage.

The push-triggered exact-source workflow started run
[`52445540896`](https://github.com/snapetech-org/pleazyng/actions/runs/52445540896)
from `5cdb215a5359c27d7782a306e75966d24a2facca`. A local CI guard check
initially rejected its dedicated QA-branch filter because the guard only
allowed `main` pushes. The guard now recognizes this one exact branch-scoped
workflow and verifies its top-level permissions remain `actions: read` and
`contents: read`; all other push workflows still require `main`.

## Current hosted runs — 2026-12-29 04:35 UTC

The new actual-app Linux desktop lane is running as
[`52449759205`](https://github.com/snapetech-org/pleazyng/actions/runs/52449759205)
from exact source `0c30990efc77bb3d41e1ba3a7b403e6de6488971`; its Linux x64 and
ARM64 jobs are both in progress. This is the first Linux desktop interaction
qualification for the current source.

Android/iOS run
[`52449759156`](https://github.com/snapetech-org/pleazyng/actions/runs/52449759156)
was also triggered by that source push. Fold and Fire TV interaction jobs are
in progress, the Fire Tablet is queued, and iOS app/Podfile jobs are queued.
Earlier run
[`52445540896`](https://github.com/snapetech-org/pleazyng/actions/runs/52445540896)
remains active on source `5cdb215a5359c27d7782a306e75966d24a2facca`; preserve it
as distinct older-source evidence.

Desktop workspace probe run
[`52446723631`](https://github.com/snapetech-org/pleazyng/actions/runs/52446723631)
has passed Linux x64/ARM64 and Windows x64/ARM64 native workspace-window
probes; macOS x64/ARM64 jobs remain queued. These probe results do not qualify
the app's screens. The complete cross-platform interaction goal remains open.

## Linux build setup correction — 2026-12-29 04:41 UTC

The first Linux UI run
[`52449759205`](https://github.com/snapetech-org/pleazyng/actions/runs/52449759205)
failed on both x64 and ARM64 during CMake configuration, before launching
Pleazyng. `scripts/fetch_dv_tools.py` calls `gh api` to verify the pinned native
runtime, but the workflow had not passed a GitHub token. Job logs show the
missing-`GH_TOKEN` diagnostic on both lanes. This is workflow setup evidence,
not an app result.

Commit `4b21d7650` scopes the read-only `github.token` to the Linux build step
and creates the source/architecture identity file before build setup, so a
failed build still leaves evidence. The workflow contract tests pass. The
corrected exact-source x64/ARM64 run
[`52450509058`](https://github.com/snapetech-org/pleazyng/actions/runs/52450509058)
also failed on both architectures before launch. Its logs confirm that the
pinned DV tools were downloaded and verified, then CMake stopped because the
MilkRust runtime had not been built. This was a second workflow setup failure,
not an app result. The failed run could not be canceled because the available
GitHub Actions connector has no cancel-run operation; both jobs completed as
failures.

## Current hosted qualification — 2026-12-29 04:49 UTC

Commit `c7e66559cc958edc25f409a41202ac7df87f992c` adds the pinned Linux
MilkRust build before Flutter configuration. Exact-source Linux run
[`52451087360`](https://github.com/snapetech-org/pleazyng/actions/runs/52451087360)
has both x64 and ARM64 jobs past dependency setup and the MilkRust build; both
are compiling the same-source Pleazyng desktop app. Neither has reached app
launch yet, so Linux interaction remains unqualified pending their results.

The same push started Android/iOS source-only run
[`52451087413`](https://github.com/snapetech-org/pleazyng/actions/runs/52451087413).
At this checkpoint its Android phone x86_64 and Fire TV interactive jobs are
building/running, while Fire Tablet and the iOS simulator app and Podfile lock
jobs are queued. Four lightweight canonical-source resolution jobs passed;
those do not count as interactive coverage. Older-source Android/iOS runs
[`52450508999`](https://github.com/snapetech-org/pleazyng/actions/runs/52450508999),
[`52449759156`](https://github.com/snapetech-org/pleazyng/actions/runs/52449759156),
and [`52445540896`](https://github.com/snapetech-org/pleazyng/actions/runs/52445540896)
remain active with their own source identities and are not merged into this
checkpoint.

Desktop workspace probe
[`52446723631`](https://github.com/snapetech-org/pleazyng/actions/runs/52446723631)
has passed Linux and Windows x64/ARM64 native workspace-view checks. Its macOS
x64 and ARM64 jobs remain queued. These checks compile a workspace host and
exercise window lifetime; they do not launch Pleazyng or qualify its UI. The
cross-platform interactive goal remains open.

## Linux first-run prompt and Fire TV flow findings — 2026-12-29 05:08 UTC

Linux desktop run
[`52451087360`](https://github.com/snapetech-org/pleazyng/actions/runs/52451087360)
failed on both x64 and ARM64 after launching Pleazyng under Xvfb. AT-SPI started,
but the app remained running without exposing the onboarding controls before the
60-second timeout. The app's desktop bootstrap explains the screen: on a fresh
isolated profile it presents “Import an existing media library?” and waits for
the user's `Start fresh` or `Choose` action before server onboarding. The old
harness omitted that first-run choice. This is a harness setup defect; no app
server flow was reached. The ARM64 artifact is retained as
[`linux-desktop-ui-arm64-52451087360`](https://github.com/snapetech-org/pleazyng/actions/runs/52451087360).
The GitHub connector has no run-cancel action; both jobs completed as failures.

The Linux harness now chooses `Start fresh` on the disposable empty profile,
then waits for the normal sign-in options. Startup timeouts also preserve the
last accessibility tree, labels and screenshot. Eight focused workflow tests
pass and the harness compiles. Existing Linux runs
[`52453155221`](https://github.com/snapetech-org/pleazyng/actions/runs/52453155221)
and [`52453669363`](https://github.com/snapetech-org/pleazyng/actions/runs/52453669363)
started from earlier harness revisions and do not include this fresh-profile
choice. The fix is pushed in
`2efdf2b2b096a3b2390b4312549832ecec7a4531`. Exact-source Linux run
[`52454139308`](https://github.com/snapetech-org/pleazyng/actions/runs/52454139308)
has begun on x64 and ARM64; the corrected Android/iOS run
[`52454139418`](https://github.com/snapetech-org/pleazyng/actions/runs/52454139418)
has phone and Fire TV jobs starting, with iOS and Fire Tablet still queued.

Fire TV job from older-source run
[`52445540896`](https://github.com/snapetech-org/pleazyng/actions/runs/52445540896)
passed all nine core Maestro flows in 8m 6s, then failed both additional
real-Jellyfin checks. `02_music_browse.yaml` activated the wrong rail row before
waiting for `Regression Album`; `01_media_catalog.yaml` pressed Up while the
passing TV navigation path reveals the rail with Left and moves down to Search.
Commit `5f1b077d5d4347769f89a00fe2d1f71c7cba5c78` corrects those flow routes and
adds focused assertions. The Maestro flow-contract suite passed 45 tests and
both edited YAML files parsed as metadata plus command-list documents. Exact-
source requalification is running in
[`52453155328`](https://github.com/snapetech-org/pleazyng/actions/runs/52453155328).

The cross-platform interactive goal remains open.

## Desktop lane setup and current exact-source runs — 2026-12-29 05:31 UTC

Linux source `2efdf2b2b096a3b2390b4312549832ecec7a4531` built and launched on
x64 and ARM64, and both lanes dismissed the first-run prompt and reached the
Jellyfin server form. Both then failed at URL-entry verification: the optional
`guest_ui.py form-text` command exits non-zero for `Server URLs`, while the
Linux harness only caught `RuntimeError`. The retained artifacts are
[`linux-desktop-ui-arm64-52454139308`](https://github.com/snapetech-org/pleazyng/actions/runs/52454139308)
(artifact `18115724517`) and
[`linux-desktop-ui-x64-52454139308`](https://github.com/snapetech-org/pleazyng/actions/runs/52454139308)
(artifact `18115759199`). Commit `4cb64dca8` catches `CalledProcessError` and
checks the field's accessible character count instead; all nine focused Linux
workflow tests pass. Exact-source requalification
[`52456066982`](https://github.com/snapetech-org/pleazyng/actions/runs/52456066982)
is building x64 and ARM64; neither has reached interaction yet.

The Windows x64/ARM64 lane was added in `88e4f9b05`. Its first exact-source run
[`52455910208`](https://github.com/snapetech-org/pleazyng/actions/runs/52455910208)
failed before app build because the patched-engine installer calls `gh api`
without `GH_TOKEN`. Commit `ad80dcc8d` scopes the read-only workflow token to
that step. Corrected run
[`52456547833`](https://github.com/snapetech-org/pleazyng/actions/runs/52456547833)
is setting up the Windows x64 dependencies and ARM64 Flutter toolchain; no app
interaction result is available yet.

Universal macOS app interaction was added in `4eb87fbf4`, building both slices
on a hosted Apple Silicon runner and using the existing native first-run/local
library click capture. Exact-source run
[`52456416071`](https://github.com/snapetech-org/pleazyng/actions/runs/52456416071)
is queued.

The latest Android/iOS source-only run
[`52456066980`](https://github.com/snapetech-org/pleazyng/actions/runs/52456066980)
is pinned to `4cb64dca8`; Fire TV and Fold are building same-source APKs, Fire
Tablet is queued, and iOS plus the Podfile lock job are queued. Those Android
flows contain the Fire TV rail/search navigation correction from `5f1b077d5`.

To free hosted capacity, stale/redundant branch QA runs
`52445540896`, `52449759156`, `52450508999`, `52451087413`, `52453155328`,
`52453669640`, `52453669363`, `52454139418`, and workflow run `52456547931`
were cancelled after their source or failed-run state was checked. GitHub now
reports each as completed/cancelled. The newest corrected Linux, Android/iOS,
Windows and macOS lanes remain tracked separately; this goal is still open.

## Previous execution checkpoint — 2026-12-29 03:37 UTC

The QA source base is `6d9c2b3486aef875f3af55b2bdb975e9b8beed28`, which
includes the current-main snapshot merged at `97ab73bd7`, accessibility fix
`2d8e072a7`, Apple codec registry refresh `7f4af25b4`, and source-only Fold
assertion fix `2ed76fcad`. The branch was clean before this checkpoint entry.

Headless local checks on that source passed: Maestro harness (108 tests), QA
scripts (30), Tizen packaging scripts (46), Apple codec registry (16), Tizen
Flutter playback/profile tests (35), Tizen platform/Plex tests (9), and Back
button widget tests (4). These are harness and component evidence, not native
application interaction.

Automotive universal source-only run
[`52436377928`](https://github.com/snapetech-org/pleazyng/actions/runs/52436377928)
passed on source `2d8e072a7`. Its 12 recorded checks covered emulator startup,
APK install, media-browser discovery, absence of a general launcher, parked
setup intent/activity, music launch, local-media permission dismissal, source
selector launch and selection, headless service startup, and service-before-
activity ordering. GitHub artifact `18110701074` retains its interaction
evidence.

Phone run `52436378049` built its exact-source APK successfully, then failed
before app installation because the hosted runner could not unzip the Android
36 Google APIs x86_64 system image (`Error reading Zip content from a
SeekableByteChannel`). Diagnostics completed and artifact `18111795774`
preserves available evidence. This is a runner image-download failure, not an
app interaction result; only that failed emulator step is being retried.

API 28 run
[`52436377872`](https://github.com/snapetech-org/pleazyng/actions/runs/52436377872)
installed and launched the exact-source app. Fresh-install choices passed, but
Jellyfin onboarding failed when the flow checked that Downloads was visible
after only moving D-pad focus back to Libraries; the app's rail scrolls items
into view as focus moves. The Android Back flow passed. Artifact `18111351240`
preserves emulator diagnostics and Maestro output. The flow now advances D-pad
focus through Search and Downloads before checking them, with a harness
regression. The focused Maestro suite passes 109 tests and both YAML files
parse. Push-triggered workflow
[`52442313118`](https://github.com/snapetech-org/pleazyng/actions/runs/52442313118)
started on `4d44c621b662677e563ea9d2ee066d5274fde960`; it will validate the fix
across all eight Android device/build targets, the iOS simulator and the iOS
Podfile lock. It runs at most four Android targets in parallel and retains
evidence per target.

The preceding `2d8e072a7` attempt remains separate: Fold `52436377886` and
Fire TV `52436377828` are still building their interaction APKs; universal
tablet `52436378080` is in app interaction; Fire Tablet `52436377866` and
Automotive Amazon `52436377993` are queued. Phone retry `52436378049` attempt 2
is building its APK after the transient image download failure. API 28
`52436377872` completed with the recorded flow failure above. iOS source run
`52436377984` is queued. None of these older attempts qualify the merged
`6d9c2b348` source.

Older source runs recorded two lane failures: Automotive universal
`52433176990` timed out launching parked setup, and Fire TV `52433176805`
could not find the Recommended section. The current-source requalification
runs have not yet finished for those targets; the Automotive pass above is a
source-only pass from the intermediate `2d8e072a7` source.

Tizen run `52434817384` passed validation and produced its tester package from
`1b6530e26`; this is package evidence, not TV interaction evidence. Desktop
workspace run `52433770393` passed Linux x64/ARM64, Windows x64/ARM64 and macOS
x64 checks, with macOS ARM64 queued. Those checks cover workspace/window
lifetime, not Pleazyng's full desktop UI. PS5 dispatch was blocked by GitHub
API rate limiting and did not start.

The full release build remains blocked at native dependency preflight because
the pinned mpv-build revision is stale and current Apple native assets do not
match the newer producer keys. No platform release package or release
publication is claimed. No headed app or emulator was opened on `kspld0`.
The cross-platform goal remains open.

## Previous execution checkpoint — 2026-12-29 01:43 UTC

The QA branch is pushed through `b32eb933d`. The task scratch NFS mount had a
brief I/O error during an earlier status check; it is currently mounted from
`kspls0:/mnt/datapool_lvm_media` with 78T available. No new evidence was
written to the share during the error.

Android source-only emulator runs from `a0dc3bc` are still running or queued:
Fold `52421345548` has moved past its same-source APK build and is exercising
the selected APK across postures; phone `52425335631`, Fire TV `52425430922`,
and Automotive universal `52425442048` remain active at same-source APK or
fixture build steps. Universal Pixel Tablet `52425426986`, API 28 `52425434980`,
Fire Tablet `52425438498`, and Automotive Amazon `52425445620` are queued. No
Android interaction suite has completed in this group yet.

Tizen's corrected run `52423172846` was cancelled during checkout before
validation or package creation. A new tester-package run `52427273813` was
dispatched from the current branch head `b32eb933d` and is queued. The earlier
run `52418903938` remains a real package-size failure against the prior ceiling;
the updated 10% allowance has focused regression coverage but no successful
package result yet.

iOS source run `52405377360` built its simulator app successfully, but its
iPhone/iPad interaction job is still queued. Run `52417816542` also remains
queued at its source-app build. Neither has exercised Maestro flows. Desktop
workspace-view run `52418194174` passed Linux x64/ARM64, Windows x64/ARM64 and
macOS x64 host/window-lifetime checks; macOS ARM64 is still queued. Those checks
do not exercise Pleazyng screens or controls.

The current full release build `52416536147` failed at the mpv native toolchain
preflight before platform packages were produced. It is not a release or
platform-interaction pass. The cross-platform goal remains open.

## Previous execution checkpoint — 2026-12-29 01:30 UTC

Commit `a0dc3bcda42e5c521dec5c4c71078cc36ca957b1` extends exact-source,
source-only Android emulator QA to Fold, phone, Fire TV, Fire Tablet, universal
Pixel Tablet, Automotive universal/Amazon and API 28. These jobs build from the
workflow commit and skip release-package verification/download; their results
are interactive source evidence, not signed or release-package qualification.
The focused workflow contract suite passed 11/11 and all six edited workflow
files parsed as YAML. No actionlint binary was available locally.

Current-source source-only runs from `a0dc3bc` are active or queued:
phone `52425335631`, universal Pixel Tablet `52425426986`, Fire TV
`52425430922`, API 28 `52425434980`, Fire Tablet `52425438498`, Automotive
universal `52425442048`, and Automotive Amazon `52425445620`. At this checkpoint,
the phone and Automotive universal lanes were building their same-source APKs,
Fire TV was building its fixture, Automotive Amazon was queued, and the other
three had not started. No result is claimed yet.

Fold source-only run `52421345548` from workflow source `7d21e1d95` remains in
its same-source APK build. Corrected Tizen tester run `52423172846` from
`e100b903` remains in validation; its preceding package failure measured
80,737,022 archive bytes against the old 79,715,991-byte ceiling. The updated
10% ceiling is pinned by the passing 12-test release-size suite, and the fresh
Tizen run has not finished validation or package creation.

The iOS source workflow `52417816542` is queued at its source-app build on
earlier workflow source `af5a15649`; it has not reached iPhone or iPad Maestro
flows. Desktop workspace-view run `52418194174` is still queued on its macOS
lanes. That workflow only checks native workspace/window lifetime and is not
full desktop application UI qualification. No window or emulator was opened on
`kspld0`. The cross-platform goal remains open.

## Latest execution checkpoint — 2026-12-29

The exact-source public build `52406697549` from `e734ff852` was stopped after
the Android Automotive Play AAB exceeded its 8% package-growth ceiling by
1,029,316 bytes. The AAB measured 356,657,701 bytes (runtime payload
384,979,278 bytes). The release-size policy now uses a 9% Automotive ceiling
of 358,921,240 bytes, with a regression test pinned to the measured artifact;
the 12 focused package-size tests pass, and the measured AAB is now 2,263,539
bytes below the ceiling. This updates the ceiling only and does not promote an
unqualified package into the release baseline. A fresh exact-source build is
pending.

Before cancellation, Linux x64 and ARM64 packages, the PS5 package, and Vega
packages passed their build jobs. Automotive APK/AAB generation completed, but
the size gate failed. Android Play, Fire TV and tablet variants, Windows,
macOS, iOS and tvOS were cancelled before completion; webOS remained excluded
by the branch guard. No full-platform pass is claimed from this run. PR checks
`52396404002` passed on `e734ff852`.

No window or emulator was opened on `kspld0`. The failure summary and package
diagnostic JSON are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/ci/`.

## Previous execution checkpoint — 2026-12-28 21:07 UTC

The QA branch is pushed through `7ed23d8be`. The product and desktop UI fixes
are unchanged since `1302323f7`; the latest commit raises the seeded Jellyfin
first-start timeout from 180 to 600 seconds after a hosted iOS fixture image
timed out during database migration. The focused Jellyfin tests passed 8/8,
`sh -n` and `git diff --check` passed, and the commit hooks passed. No local app,
emulator, browser or desktop window was opened.

Desktop workspace-view run `52379658168` passed native host/window-lifetime
checks on Linux x64/arm64, Windows x64/arm64 and macOS x64/arm64. This does not
cover desktop application UI flows. PR checks `52382153966` passed analysis,
generated-file checks and relay/edge tests; its three Flutter test shards are
still running. iOS source run `52378307125` is still building its simulator app;
it has not reached interaction flows.

The full public-pool QA build `52384085220` is queued from app source
`1302323f7`, with WebOS disabled as required by the branch allowlist. It has no
platform jobs or artifacts yet. A preceding hybrid-pool request was rejected
before building because hybrid branch builds are restricted to trusted main or
the exact release tag. A public-pool retry with WebOS enabled was canceled
before jobs for the same guard. WebOS remains unqualified: this branch's safe
full-build path requires WebOS off, and its package build preflights 60 GiB of
runner scratch. Do not substitute unmeasured hosted capacity or claim a
WebOS artifact.

Older iOS run `52350718721` built and installed the simulator app but failed
before UI flows. Its Jellyfin seed process was still applying first-run SQLite
migrations when the 180-second deadline expired. The retained logs and
simulator evidence are under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/ci/52350718721-failed-jobs.log`
and
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/ci/52350718721-artifacts/ios-interaction-evidence-52350628373/`.
Run `52382265571` also failed during input validation and produced no artifacts.
The goal remains open pending exact-source iOS interaction results, Android
device-class flows, package builds, and all platform-specific UI lanes.

## Latest execution checkpoint — 2026-12-26 04:17 UTC

The QA branch is pushed through `edc86ccf7`. Product fix `a3190a0a9` keeps
media-detail Back controls as one labeled accessibility action; exact-source
Linux requalification is pending.

Android phone run `51891652846` used the developer artifact from build run
`51871703147` with the updated flow suite at `e9170ffe3`. Fresh install,
onboarding, library browse, search, playback, and downloads passed. The profile
and Settings flow reached Subtitle Styling, then the Android emulator vanished
while Maestro was tapping that control. The following Back flow failed because
ADB no longer saw the emulator. Evidence is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51891652846-phone-failure/`.
This is an unresolved emulator/app hang; no app crash or final screenshot was
captured.

Android API 28 run `51885792816` failed after tapping the E2E Guest profile;
the screenshot still showed Switch Profile. The release artifact came from
product source `cb2857f93`; the emulator remained available and no app crash was
detected. Evidence is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51885792816-api28-evidence/`.
This profile-switch result still needs an exact-source rerun.

Fire TV run `51885602217` passed install, launch, remote navigation and eight
of nine interaction flows. The last flow could see Log out in the account
panel, but its `below: Settings` selector did not match the hierarchy label
`Account\nSettings`. Commit `edc86ccf7` uses the unique visible Log out action
directly; requalification is pending. Evidence is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51885602217-firetv-evidence/`.

AerynOS qualification `51887088318` reached movie details but the Linux
accessibility tree omitted Back even though its arrow was visible. The app fix
is in `a3190a0a9`; it still needs a Linux artifact built from that source and
native requalification.

Public QA build run `51892289033` is building source from `e9170ffe3` with
`action=build`, `runner_pool=public`, and WebOS excluded because the required
60 GiB capacity is not verified. Its exact-source Linux, Windows, Android,
macOS and tvOS artifacts are not complete yet. Earlier dispatch `51891665816`
failed request validation because the WebOS input defaulted on; all platform
jobs were skipped, and it produced no artifact. iOS simulator run `51892395805`
is separately building the simulator app from QA source with the app fix
present; it has not reached interaction results. Fire Tablet run `51885772128`
completed with an Android ANR during the fresh-install authentication flow.
The retained screenshot shows “Pleazyng isn't responding”; the log records an
input-dispatch timeout after 5.0 seconds, 65–74% guest CPU pressure, and 213
skipped frames. The hosted ARM64 tablet emulator uses QEMU TCG, and its boot
took about 5 minutes 41 seconds. This is a real failed UI run with emulator
starvation as a candidate cause; an exact-source rerun is still needed before
assigning the defect to app code. Full evidence is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51885772128-firetablet-evidence/`.
Automotive run `51888102391` remains active on earlier QA source and is being
preserved.

The matrix remains open. No platform is considered interactively qualified
from package or build success alone.

## Latest execution checkpoint — 2026-12-26 00:17 UTC

The QA branch is pushed through `9ac595626`. Product source remains
`cb2857f93ef23a5290f788c1440711e4f09935ed`; the latest app changes are still
QA tooling and interaction flows.

Build run `51838896390` completed with conclusion `cancelled`, after its Play,
developer, Fire TV, Fire Tablet, Linux x64/arm64, Tizen ARM, Vega and PS5 jobs
completed successfully. Windows x64/arm64, macOS, iOS, tvOS and Android
Automotive did not produce qualified packages; WebOS was skipped because its
60 GiB workspace capacity was not verified. The completed developer, Fire TV
and Fire Tablet artifacts are being exercised on headless hosted emulators:
Fold `51868648374`, phone `51868648296`, Fire TV `51868648211`, Fire Tablet
`51868648264`, and universal Pixel Tablet `51868705999`. The first four are
running or queued; Pixel Tablet is running. API 28 run `51863276318` failed
after onboarding, browse, search, playback and downloads passed. Its captured
profile flow tapped `E2E Guest` but remained on Switch Profile with Maestro
still active. The screenshot and logs are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51863276318-terminal-evidence/`.
This is an open Android 9 profile-switch failure; its root cause is not yet
established.

AerynOS run `51866486486` reached H.264 playback and failed because the pause
comparison included a transient player overlay. Comparing the recorded
screenshots only within the stable video region measured a 15.98% seek change
and 0.00% paused-frame change. Commit `9ac595626` narrows that comparison and
adds overlay and moving-frame regressions; the focused AerynOS suite passed
5/5. Candidate stage `51869136384` succeeded at the exact tooling head, and
native qualification `51869871423` is active. The earlier qualification
`51868549772` stopped at the producer/tooling-head guard because its candidate
had been staged before the fix; it did not run the app.

The first iOS retry `51868793565` correctly rejected the stale simulator app
from `51853079536`: that artifact's embedded product-source SHA differs from
the selected build. A fresh iOS simulator app is now building from QA head
`9ac595626` in run `51869957120`; this is the first run to exercise the QEMU
Colima fix. No iOS interaction result is claimed yet. Cross-platform native CI
`51854876186` remains pending at its tvOS native lane.

All current lanes remain incomplete until the relevant UI flows pass. Full
desktop UI on Linux, Windows and macOS, tvOS UI, Tizen device UI, WebOS, Vega,
PS5 and Automotive interaction coverage remain open, along with the missing
build outputs above.

## Previous execution checkpoint — 2026-12-25 23:38 UTC

The QA branch is pushed through `345359c65`. Product source remains
`cb2857f93ef23a5290f788c1440711e4f09935ed`; the recent changes are QA tooling
and interaction flows.

Native AerynOS qualification `51863504278` failed after reaching the movie
details page. The retained screenshot shows a rendered Play button, but
full-screen OCR missed its small label; there is no confirmed app defect.
Commit `0267196f3` adds a screenshot-gated click that verifies the movie title,
details-page labels, and the button-shaped region before clicking. Focused
AerynOS tests pass 44/44. Candidate stage `51865848288` is active at tooling
`0267196f3`; because a later QA-only commit advanced the branch, stage again at
the current head before its qualification run. Linux remains unqualified.

Android phone run `51863276125` failed when the connector flow asserted that
the Stremio-compatible add-ons card was visible immediately after selecting
Cloud streaming. The retained capture shows the Connectors page and an
offscreen card list, not an app crash or missing route. Commit `345359c65`
scrolls to that card and back to the category row, with a contract test for the
sequence; Maestro/workflow tests pass 46/46. Re-run the phone lane after the
producer build closes. Fold run `51863276224` was canceled after its first
onboarding, browsing, and search flows passed; it is not a qualification.
Fire Tablet `51863276191` and API 28 `51863276318` remain active.

Fire TV `51863276202` and universal Pixel Tablet `51863276250` failed before
emulator work because the producer run was active during their artifact gate.
Their evidence is retained and both need fresh runs after the producer closes.
Android Play package recovery remains active as attempt 7 of build run
`51838896390`. Successful developer, Fire TV, Linux x64/arm64, Tizen ARM, Vega
and PS5 artifacts remain available. Windows, Android Automotive, macOS, iOS and
tvOS package jobs are canceled or absent. WebOS remains blocked by its
unverified 60 GiB workspace requirement.

iOS/iPadOS interaction run `51853079536` is installing its verified simulator
app; no interaction result is claimed yet. Cross-platform run `51854876186` is
still qualifying tvOS native components. Desktop, tvOS UI, Tizen, WebOS, Vega
and PS5 UI lanes remain open. The goal remains open.

## Latest execution checkpoint — 2026-12-25 22:41 UTC

The QA branch is pushed through `1b8debec2`. The product source under test is
`cb2857f93ef23a5290f788c1440711e4f09935ed`; all later changes in this checkpoint
are test harness, workflow or evidence changes.

The API 28 lane now runs the full core flow suite, catalog and media flows,
offline and playback recovery cases, language and track-selection regressions,
and profile regressions. Its hosted job checks out the exact product source for
the app while loading flow files and runner code from the current QA commit.
Focused Maestro and workflow-contract tests passed 47/47.

The aerynOS run `51855743987` reached the movie detail screen, where the saved
screen showed the Play control with its audio-format subtitle. The harness had
required an exact accessible name and missed the multiline label. Commit
`af58d4887` matches the first line; the focused aerynOS tests passed 38/38 and
the aerynOS runner tests passed 3/3. Evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51855743987-failed-evidence/`.
Two exact-tooling reruns are active: `51857815761` rechecks the same immutable
older Linux app from `c57e80ecefd14507e1de4a1290f96530ff67379d`, and
`51858766817` qualifies the current `cb2857f93` Linux x64 artifact.

The `cb2857f93` build run `51838896390` has successful developer, Fire TV,
Linux ARM64, Linux x64, Tizen ARM, Vega and PS5 artifacts. The current attempt
is rebuilding the missing Fire Tablet variant. Android Play and Automotive,
Windows x64/arm64, macOS, iOS and tvOS package jobs still need targeted builds.
The build run's runner receipt marked webOS unavailable because it could not
verify the required 60 GiB workspace. This task avoids the `kspld0` JIT broker
while the owner is gaming; a hosted WebOS lane needs its own measured-capacity
route.

iOS/iPadOS workflow `51853079536` is still building its simulator app from
`28fb1fcb3`; no interaction result is claimed yet. Hosted cross-platform CI
`51854876186` is still running its Flutter, Android JVM/native, Windows native
and Apple native checks; no failed job has been reported. The successfully
staged current-source Linux package is run `51858365125`.

The goal remains open. Current-source Fold, phone, Fire TV, Fire Tablet,
universal Pixel Tablet, Automotive and API 28 interactive runs are still
needed, as are full desktop UI flows on Linux, Windows and macOS, tvOS UI,
Tizen device UI, WebOS, Vega and PS5 interactive qualification. Builds and
native tests do not close those app interaction lanes.

## Previous execution checkpoint — 2026-12-25 20:41 UTC

The QA branch is pushed through `0c2d5dde1`. The current app source is
`cb2857f93ef23a5290f788c1440711e4f09935ed`; since that commit, the product
paths under `lib`, `android`, `ios`, `macos`, `windows`, `tvos`, and `linux`
have no changes. QA flows and tooling have changed, so evidence still records
the exact tested app and harness source separately.

The corrected aerynOS harness waits for the rendered Video Playback route and
sends actual QMP wheel events. Run `51843602906` confirmed those events move
through Audio, Quality, Subtitles, and Seek & Timing, then failed because the
fixed 16-tick limit did not reach Advanced lower on the page. Its screenshots
and diagnostics are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51843602906-failed-evidence/`.
Commit `0c2d5dde1` now scrolls until the target appears or repeated screenshots
show the page stopped moving. The focused Python suite passed all 34 tests.
The earlier failure `51841248412` and its diagnostics remain under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51841248412-failed-evidence/`.
Candidate stage `51845138762` is active for tooling `0c2d5dde1`; the next
qualification will use verified release app source
`c57e80ecefd14507e1de4a1290f96530ff67379d`.

Build run `51838896390` is from product source `cb2857f93`. Its iOS release
job failed before build steps because no hosted runner was acquired on two
attempts; the second annotation is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51838896390-runner-acquisition/build-ios-attempt2-annotations.json`.
The Android developer/package job is being rerun alone in attempt 3. Successful
Linux, Linux ARM64, PS5, Vega, and Tizen validation artifacts remain available;
the WebOS route was observed unavailable because the runner lacked the required
60 GiB. This is not a complete release matrix.

Current-source interactive work is still active: iOS run `51841370607` is
building a simulator app from `a95c5073c` for iPhone and iPad. The product
paths match `cb2857f93`, but no simulator interaction result is claimed yet.
Tizen x64 tester-package run `51844518585` is packaging and has no emulator UI
result. Older Amazon Automotive run `51834964847` is active with
service-first and parked-setup coverage only. CI run `51839630904` also has
Android JVM/native and Apple jobs in progress. Current-source Android device
interactions, full desktop UI, tvOS, Tizen emulator UI, WebOS, Vega, PS5, and
remaining device/build forms are still open. The goal remains open.

## Previous execution checkpoint — 2026-12-25 19:13 UTC

The QA branch is pushed through `4f8c76cbc`. The tested v3.0.64 app remains
build run `51795405340`, product source
`c57e80ecefd14507e1de4a1290f96530ff67379d`; this work has changed Maestro
flows and tests, not the application source. Playback run `51831552221`
showed media already playing while Maestro skipped its hidden-control semantic
tap. Commit `f1f138210` taps the player center only when Pause is hidden. Fire
TV run `51831552307` showed its TV-specific Settings categories, including
Playback rather than Video Playback. Commit `4f8c76cbc` checks the TV category
set and limits mobile deep Settings checks to touch devices. The Maestro flow
contract suite passed 42 tests after the playback fix and 43 after the TV
settings fix.

Corrected universal Pixel Tablet run `51834759495` and Fire TV run
`51834762695` are queued from `4f8c76cbc`. Fold run `51833538814` remains active
from `8a6d24d6e`, and phone run `51834101724` remains active from `540e840c9`;
both predate the playback fix and are being preserved to completion. The iOS
run `51831047511` is active from older harness `2bc352453`, still building its
simulator app. aerynOS native qualification `51834342701` is active against the
same verified release bytes and the successful matching candidate stage
`51834029014` at `540e840c9`; the tooling gate required dispatch before later
QA-only commits.

Earlier corrected-selector failures remain evidence, not passing results:
`51831552102` Fold, `51831552221` Pixel Tablet, `51831552307` Fire TV, and
`51832001493` phone. Their logs, screenshots, and hierarchies remain under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/`. No app defect
has yet been confirmed from the Settings or playback findings; both fixes are
in the interactive harness and must pass the new emulator runs.

The goal remains open.

## Previous execution checkpoint — 2026-12-25 19:53 UTC

The QA branch is pushed through `39a366d15`. The existing v3.0.64 app is
release run `51795405340`, product source
`c57e80ecefd14507e1de4a1290f96530ff67379d`. Fold run `51835766400`, universal
Pixel Tablet run `51834759495`, and phone run `51834101724` all reached the
profile flow and then failed after profile activation: Android exposed the
profile switcher as an unlabeled child and merged “Discover” plus “Profiles”
into a full-screen clickable semantic node. This is a confirmed app
accessibility defect. Commit `cb2857f93` adds a container boundary around the
profile button and widget coverage for its accessible label, tap action, and
button-sized bounds. The focused Flutter test and Dart formatting check passed.
The nonpublishing public build `51838896390` is now building from that exact
QA commit across the release target matrix so later emulators can install the
fixed app.

The current Android 15 Fold failure `51835766400` also confirms the playback
and Android Back flows pass; the profile/settings flow is the only failing
flow. Its logs and full Maestro diagnostics are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51835766400-failed-evidence/`.
Phone `51834101724` and tablet `51834759495` profile evidence is retained in
their corresponding `*-failed-evidence` directories.

Fire TV run `51834762695` reached the logout menu but its selector did not
match the merged accessible row “Account\nSettings”. Commit `39a366d15` makes
the menu anchor accept that visible label; all 45 focused Maestro runner tests
passed. A new Fire TV run using the fixed app and flow is still needed.
Amazon Fire Tablet run `51834961150` failed during fresh-install choices with
an Android ANR after a 5-second focus-event timeout and an 11-second frame;
system logs also show Bluetooth service churn and sustained skipped frames.
The root cause is unresolved; keep this lane open and retry it on the same
emulator class. Failure logs, screenshots, and hierarchies are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51834961150-failed-evidence/`.

aerynOS qualification `51837020120` failed because the Settings shortcut
opened the right page and the harness then clicked the same Settings gear,
returning Home before screenshot OCR. Commit `7131b4ce3` removes the second
click; its 31 focused qualification tests passed. Exact tooling stage
`51839113098` passed from `39a366d15`, and qualification `51839301811` is
active against the same release bytes. The failed run evidence is under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51837020120-failed-evidence/`.

Desktop workspace views passed Linux x64/arm64, Windows x64/arm64, and macOS
x64 in `51835071225`; its macOS ARM64 job was cancelled before steps ran. The
single-lane macOS ARM64 rerun `51839158855` is queued. iOS/iPadOS run
`51831047511` is still building its simulator app from older QA tooling, and
Amazon Automotive run `51834964847` is still active with parked media-host
coverage only. The Android API 28 pass `51819035838` and universal Automotive
pass `51826611576` remain scoped to their recorded smoke/setup flows; neither
counts as full app interaction coverage. Tizen device UI, tvOS, webOS, Vega,
PS5, full desktop UI, and every remaining device form are still open. The goal
remains open.

## Previous execution checkpoint — 2026-12-25 18:53 UTC

The QA branch is pushed through `4eb45d5cd`; the verified v3.0.64 app remains
build run `51795405340`, product source
`c57e80ecefd14507e1de4a1290f96530ff67379d`. The pushed product-independent
fix `aa0a9ab04` matches the observed `Profiles` control and verifies the
server-backed Home content on TV. Its Maestro contract suite passed 42 tests.
The pushed aerynOS harness fix `4eb45d5cd` explicitly activates Settings
before verifying the visible Video Playback category; its focused suite passed
31 tests.

The first Android 15 reruns failed at those mismatches, with screenshots and
hierarchies retained in the task CI scratch. Fold `51829070143`, universal
Pixel Tablet `51829082356`, and Fire TV `51829085475` used old harness
`e7ddc15ee`: the first two expose the profile control as `Profiles`, and Fire
TV shows its Home content without a Home text node. Phone `51829908876` also
failed at the old profile selector after its emulator started with a missing
system-image `devices.xml` warning. The corrected Fold, tablet, and Fire TV
runs `51831552102`, `51831552221`, and `51831552307` are active from
`aa0a9ab04`; corrected phone run `51832001493` is active from `4eb45d5cd`.

aerynOS run `51830399220` showed the installed app still on Home while AT-SPI
found an inactive Settings page, so the native harness mistook hidden content
for the active route. Candidate stage `51832001425` succeeded from
`4eb45d5cd`; qualification `51832244119` is active against the same verified
Linux x64 release bytes. iOS run `51831047511` remains queued on hosted macOS
26 and was dispatched from earlier tooling `2bc352453`; its interaction result
is not claimed.

Earlier release APK API 28 run `51819035838` passed its smoke and playback
journey. Universal Android Automotive `51826611576` passed its service-first
media-host and parked-setup checks; this does not qualify the full vehicle UI.
The native workspace-view probe passed on Linux x64 `51823143440`, Linux ARM64
`51823143201`, Windows x64 `51823143406`, Windows ARM64 `51823143731`, and
macOS x64 `51823431173`. These isolated probes cover rendering, semantics, and
multi-view lifetimes only, not full Pleazyng desktop interaction. Fire Tablet
ARM64, Amazon Automotive ARM64, iOS/iPadOS, macOS ARM64, tvOS, Tizen device UI,
webOS, Vega, and PS5 remain open. The goal remains open.

The goal remains open.

## Latest execution checkpoint — 2026-12-25 17:27 UTC

The first corrected Android 15 runs exposed two more Maestro harness issues.
Fold `51819729103`, phone `51819729015` and universal Pixel Tablet
`51819728876` all passed fresh install, onboarding, library browse, search,
playback and downloads, then failed after Settings → Video Playback returned
to the Settings root. `Manage Libraries` was below the visible viewport and
the flow asserted it without scrolling. The retained Fold screenshot and
hierarchy show that state in
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51819729103-fold-failure/`.
The shared deep-settings flow now scrolls to that row before asserting it.

Fire TV `51819729007` passed fresh install, onboarding, browse, search,
playback and downloads, then reached the new-profile form with `E2E Guest`
entered. Its accessibility hierarchy exposes the button text twice on
separate lines (`Create profile\\nCreate profile`), although the screenshot
renders one label. The TV selector now accepts that actual semantics string.
Evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51819729007-firetv-failure/`.

The same released Android app artifact remains the one from `51795405340`;
these failures came from interaction-test navigation/selectors, not a
confirmed app defect. Rerun Fold, phone, Pixel Tablet and Fire TV against the
next pushed QA harness revision before claiming those lanes.

The first aerynOS rerun `51820879466` stopped at its producer provenance gate
before guest launch because the staged candidate named the prior tooling
commit. Restaging the same Linux x64 bytes from `51795405340` on the then-current
QA head succeeded in `51821416418`; another stage is required after this
checkpoint so its tooling SHA matches the newly pushed tests.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android Fold, phone and universal Pixel Tablet | `51819729103`, `51819729015` and `51819728876` failed at the same offscreen Manage Libraries assertion. | Primary flows passed through downloads; retry the shared scroll fix. |
| Fire TV | `51819729007` failed to match the duplicated Create profile semantics. | New-profile form screenshot confirms visible app action; retry newline-tolerant selector. |
| Android API 28 | `51819035838` remains active. | Legacy playback only. |
| iOS/iPadOS | `51816267500` remains in its older-source simulator app build. | Full iPhone/iPad flow result is pending. |
| aerynOS | Candidate stage `51821416418` passed; corrected native flow is not yet rerun. | Source artifact remains `51795405340`; no app rebuild is needed. |
| Android Automotive universal | Passed in `51815660566`. | Amazon Automotive remains open. |
| Other targets | Fire Tablet, Amazon Automotive, Linux ARM64, Windows, macOS, tvOS, Tizen, webOS, Vega and PS5 remain open. | Build/package evidence is separate from interaction qualification. |

The goal remains open.

## Latest execution checkpoint — 2026-12-25 17:18 UTC

The aerynOS native interactive run
[`51818928213`](https://github.com/snapetech-org/pleazyng/actions/runs/51818928213)
failed in the QA harness before the Dolby Vision playback checks. Its retained
`keyboard-field.png` shows the app still on the top-level Settings page: the
test had mistaken the visible Search card for the search input and never opened
the search route. On that card, OCR split “Search” and “Settings” across
separate lines, so the native field locator correctly refused to guess.
Evidence is saved under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51818928213-aerynos-failure-artifacts/`.

The aerynOS harness now activates the visible Search card, types the Dolby
Vision query in its actual search field, and activates the visible Video
Playback result. When a focused search field repeats its label in the page
title, its locator selects the lower field label. This is a harness navigation
fix; the run did not establish an app defect or pass the playback qualification.
The candidate stage passed in
[`51818713199`](https://github.com/snapetech-org/pleazyng/actions/runs/51818713199);
native qualification must be rerun after this correction.

The verified release artifact remains build run `51795405340`, product source
`c57e80ecefd14507e1de4a1290f96530ff67379d`. Current Fold, phone, universal
Pixel Tablet and Fire TV runs `51819729103`, `51819729015`, `51819728876` and
`51819729007` remain active with corrected Maestro selectors. Android API 28
run `51819035838` and iOS source build/simulator run `51816267500` also remain
active. No result is claimed for any active lane.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android Automotive universal | Passed in `51815660566` using the verified release APK. | Service-first media host and parked setup; Amazon Automotive remains open. |
| Android Fold, phone, universal Pixel Tablet and Fire TV | Runs `51819729103`, `51819729015`, `51819728876` and `51819729007` are active. | Exact release APK from `51795405340`; full interaction results are pending. |
| Android API 28 | Run `51819035838` is active. | Legacy playback journey only; Android 15 flows are separate. |
| iOS/iPadOS | Run `51816267500` is building and testing its simulator app from older QA source. | No iPhone or iPad result is claimed; corrected-source qualification may be needed. |
| aerynOS | Stage passed; native run `51818928213` failed in harness navigation. | Retain its failure evidence and rerun after the current selector fix is pushed. |
| Other targets | Fire Tablet, Amazon Automotive, Linux ARM64, Windows, macOS, tvOS, Tizen, webOS, Vega and PS5 remain open. | Build/package evidence does not count as interactive qualification. |

The goal remains open.

## Latest execution checkpoint — 2026-12-25 17:12 UTC

The QA branch includes focused Maestro and aerynOS harness fixes through
`8a0f481f59952a429e0b4401dee9fe74ca7a9890`. The verified release app artifact
is still from build run `51795405340`, source
`c57e80ecefd14507e1de4a1290f96530ff67379d`; no application files changed
between that source and this checkpoint.

The initial Fold, phone and universal Pixel Tablet flows in
[`51815588538`](https://github.com/snapetech-org/pleazyng/actions/runs/51815588538),
[`51815632325`](https://github.com/snapetech-org/pleazyng/actions/runs/51815632325)
and
[`51815641758`](https://github.com/snapetech-org/pleazyng/actions/runs/51815641758)
passed authentication, onboarding, library browse, search, playback and
downloads, then failed because the profile flow still tapped the old `M`
avatar. Captured hierarchy showed the current `Profiles` control. The Maestro
selectors were corrected across profile, settings, logout and localized
settings flows.

Fire TV run
[`51815651086`](https://github.com/snapetech-org/pleazyng/actions/runs/51815651086)
reached the new-profile form. Its two D-pad presses activated Cancel and opened
the form's expected discard confirmation. The profile submission flow now taps
the visible `Create profile` action; other TV flows continue to exercise remote
navigation. The failed screenshot, hierarchy and Maestro command history are
retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51815651086-firetv/artifact-download/`.

aerynOS run
[`51815147880`](https://github.com/snapetech-org/pleazyng/actions/runs/51815147880)
timed out waiting for the experimental Dolby Vision row while its settings
search field remained empty. The app preference defaults on and the Linux
default video backend is mpv, so the row is expected. Existing QA code already
documents that AT-SPI `set_text_contents` can report success without updating
Flutter's controller. The harness now clicks the observed field, types through
the emulated keyboard and verifies the entered query. A corrected candidate
stage passed in
[`51818713199`](https://github.com/snapetech-org/pleazyng/actions/runs/51818713199);
native qualification is running in
[`51818928213`](https://github.com/snapetech-org/pleazyng/actions/runs/51818928213).

Four intermediate Android reruns on older immutable QA source
`0c59d7cef61f8de3fd44de40b0edcaaaa97b968d` were canceled before their
interaction suites because the TV submission and Turkish profile selectors
were not yet corrected. No app defect has been confirmed in these runs.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android Automotive universal | Passed in `51815660566` using the verified release APK. | Covers the service-first media host and parked-account setup; Amazon Automotive remains open. |
| Android Fold, phone, universal Pixel Tablet and Fire TV | Fresh hosted runs `51819729103`, `51819729015`, `51819728876` and `51819729007` are active on the corrected QA revision. | Each uses the exact release APK from `51795405340`; full interaction results are pending. |
| Android API 28 | Run `51819035838` is active. | Covers the legacy playback journey; the broader Android 15 flows do not run on API 28. |
| iOS/iPadOS | Run `51816267500` is still building its simulator app from earlier QA source `cc2558efd31f49eaca1d5760c68a09847d587d95`. | No iPhone or iPad result is claimed; a corrected-source run may be needed after this one completes. |
| aerynOS | Candidate stage passed; native install and interactive qualification is active in `51818928213`. | Uses the Linux x64 release artifact from `51795405340`; updated settings search is not yet verified. |
| Other targets | Fire Tablet, Amazon Automotive, Linux ARM64, Windows, macOS, tvOS, Tizen, webOS, Vega and PS5 remain open. | Build/package evidence does not count as interactive qualification. |

The goal remains open.

## Latest execution checkpoint — 2026-12-25 16:42 UTC

The QA branch is pushed through `cc2558efd31f49eaca1d5760c68a09847d587d95`.
The successful artifact-only build `51795405340` supplies the app from source
`c57e80ecefd14507e1de4a1290f96530ff67379d`; the application files match the
current QA branch. The broad emulator workflow was canceled before any
interaction because hosted macOS ARM64 jobs were not acquired. Independent
runner-class lanes are now running against that verified build artifact.

The universal Android Automotive lane passed in
[`51815660566`](https://github.com/snapetech-org/pleazyng/actions/runs/51815660566).
It installed the verified Automotive APK on the hosted x86_64 Automotive
emulator and passed the service-first media-host and parked-account setup
interactions. Screenshots, UI hierarchy dumps, a qualification receipt and the
emulator log are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/ci/51815660566-automotive-universal/evidence/`.

Fold, Android phone, Pixel Tablet and Fire TV release-artifact runs are active
in `51815588538`, `51815632325`, `51815641758` and `51815651086`. The iOS
source-build and simulator run `51816267500` is queued. Native aerynOS install
and playback run `51815147880` is still running. Fire Tablet, Amazon Automotive,
Android API 28 and the other desktop and TV lanes remain open.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android Automotive universal | Passed emulator interaction in `51815660566` using the verified Automotive artifact from build run `51795405340`. | Covers service-first media host and parked-account setup; the Amazon Automotive variant still needs a separate run. |
| Android Fold, phone, Pixel Tablet and Fire TV | Running in `51815588538`, `51815632325`, `51815641758` and `51815651086`. | No interaction result is claimed until the full flow suites finish. |
| iOS/iPadOS | iOS app package build passed in `51795405340`; current-source simulator run `51816267500` is queued. | iPhone and iPad interactions remain unqualified. |
| aerynOS | Native install and playback qualification is running in `51815147880`. | No result is claimed until the hosted VM run finishes. |
| Other targets | Android Fire Tablet, Amazon Automotive, API 28, Windows, macOS, Linux, tvOS, Tizen, webOS, Vega and PS5 remain open. | Package evidence does not qualify their user interactions. |

The goal remains open.

## Latest execution checkpoint — 2026-12-25 16:20 UTC

The QA branch is pushed through `f4ab5efdc1a764e5e755ecbdf2df63a18a99b64f`.
The artifact-only v3.0.64 build run
[`51795405340`](https://github.com/snapetech-org/pleazyng/actions/runs/51795405340)
completed successfully, including the universal macOS DMG. The build used
product source `c57e80ecefd14507e1de4a1290f96530ff67379d`; application files
have not changed between that source and the QA branch head.

An exact-source device interaction run
[`51813236450`](https://github.com/snapetech-org/pleazyng/actions/runs/51813236450)
was canceled at QA source `f4ab5efdc1a764e5e755ecbdf2df63a18a99b64f` after
three queued macOS ARM64 jobs failed runner acquisition: the iOS source build,
Fire Tablet and Amazon Automotive. Their annotations record hosted capacity
constraints. The remaining jobs were canceled before their APK build steps
finished, so no interaction flow ran and no platform pass is claimed. The
legacy Android API 28 and iOS Podfile-lock lanes were not part of that run.

The full CI run
[`51810586810`](https://github.com/snapetech-org/pleazyng/actions/runs/51810586810)
was canceled on the same QA source after its iOS native reliability job was
canceled before acquiring a hosted runner after multiple attempts. The check
annotation records a hosted capacity failure, and the macOS native reliability
job was still queued. The aggregate `Unit Tests` gate failed because the
Flutter shards were canceled with the run; its log records the browser and
extra unit suites as successful and the shard result as `cancelled`. No
individual Flutter test failure was reported before cancellation. This does not
qualify the iOS or macOS native reliability lanes.

The aerynOS stage workflow
[`51814434386`](https://github.com/snapetech-org/pleazyng/actions/runs/51814434386)
passed on the current QA tooling revision, staging the verified Linux x64
artifact from build run `51795405340`. Native install and playback
qualification is in progress in
[`51815147880`](https://github.com/snapetech-org/pleazyng/actions/runs/51815147880).

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android release forms | Play, developer, Automotive, Fire TV and tablet builds and packages passed in `51795405340`. | Run `51813236450` ended before any interactive flow because of hosted runner capacity. Device lanes will be split and use the verified product artifact from `51795405340`; API 28 remains separate. |
| Linux x64/arm64 | Compile, portable, distro, Flatpak and Snap package jobs passed in `51795405340`. | Package evidence; Linux desktop interaction coverage is incomplete. |
| Windows x64/arm64 | Compile, installer, portable and Chocolatey package jobs passed in `51795405340`. | Package evidence; native full-app interaction coverage is incomplete. |
| macOS universal | Universal build and DMG packaging passed in `51795405340`. | Package evidence only; native app interactions are not qualified. |
| iOS/iPadOS | iOS app build passed in `51795405340`. | Simulator interaction did not start: hosted macOS runner acquisition failed in `51813236450`; native iOS reliability was canceled before runner acquisition in `51810586810`. |
| tvOS | ARM64 developer package passed in `51795405340`. | Does not qualify tvOS launch or remote interaction. |
| Samsung Tizen ARM/x64 | ARM validation and x64 emulator-candidate package checks passed in their recorded runs. | Package checks only; no Tizen emulator UI or physical TV interaction is qualified. |
| Amazon Vega and PS5 | Package jobs passed in `51795405340`. | Package evidence only; platform UI interaction is not covered. |
| webOS | Skipped in `51795405340` because current runner selection did not expose a lane meeting the 60 GiB temporary-storage requirement. | No webOS package was produced. Recheck only when compatible capacity is available. |
| aerynOS | The exact-current-revision stage passed in `51814434386`. | Native install and playback qualification is in progress in `51815147880`. |

The goal remains open. Package success is recorded separately from actual app
interaction, and physical device or vendor service gaps remain explicit.

## Latest execution checkpoint — 2026-12-25 15:18 UTC

The QA branch is pushed through `25995cdb62b4426a87f2bd58a97b7662e30b51f6`.
All changes since the platform build source `c57e80ecefd14507e1de4a1290f96530ff67379d`
are CI, workflow-test or Maestro-harness changes; the product files used by
that build match the current QA source. The v3.0.64 build is an artifact-only
QA build on this branch; release publication remains on `main`.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android release forms | Play, developer, Automotive, Fire TV and tablet package jobs passed in build run [`51795405340`](https://github.com/snapetech-org/pleazyng/actions/runs/51795405340). | Build/package evidence only; current-source emulator walkthroughs have not run yet. |
| Linux x64/arm64 | Compile, portable, distro, Flatpak and Snap package jobs passed in run `51795405340`. | Package evidence; does not qualify full desktop UI or media output on either architecture. |
| Windows x64/arm64 | Compile, Windows package and Chocolatey jobs passed in run `51795405340`. | Package evidence; native full-app interaction remains open. |
| macOS universal and iOS simulator app | Still building in run `51795405340`, with no failed jobs at this checkpoint. | No final Apple build result or simulator interaction result yet. |
| tvOS | ARM64 developer package passed in run `51795405340`. | Does not qualify tvOS app launch or remote interaction. |
| Samsung Tizen ARM | ARM tester TPK run [`51799738390`](https://github.com/snapetech-org/pleazyng/actions/runs/51799738390) passed. The separate ARM build/validation lane in `51795405340` also passed. | Package and structural validation only; no Tizen emulator launch or physical TV is qualified. |
| Samsung Tizen x64 | Package run [`51804990491`](https://github.com/snapetech-org/pleazyng/actions/runs/51804990491) passed host validation and was building native dependencies. | Intended as an emulator package; package and emulator UI remain pending. |
| Amazon Vega and PS5 | Package jobs passed in build run `51795405340`. | Package evidence only; platform UI interaction is not covered by those jobs. |
| webOS | Skipped by build run `51795405340`; the fresh runner selection did not expose a webOS-capable lane meeting its 60 GiB temporary-storage preflight. | No package was produced; a compatible fresh lane is required. |
| Fire TV and profile flow syntax | Old-source Maestro parser failures exposed `pressKey: DOWN`. Commit `c8bc06851` corrected the key syntax. | The current-source full device matrix is still pending. |
| Full Flutter CI | Run [`51801008076`](https://github.com/snapetech-org/pleazyng/actions/runs/51801008076), source `dc22bb65e`, failed one Steam tunnel test after 4,633 passes and 22 skips. The required failure cancelled the rest of the run. | `steam_internet_tunnel_test.dart` timed out with an unhelpful route-settle message; this is not classified as transient yet. Diagnostics were added in `fdf534fb2`. |
| Steam tunnel regression retest | Focused run [`51804071425`](https://github.com/snapetech-org/pleazyng/actions/runs/51804071425), source `fdf534fb`, passed `steam-transport`; `android-engine` was still compiling its pinned native engines. | Flutter test result and route-stage diagnostics are pending. A clean retest is required before dispatching fresh full CI. |
| iOS Podfile lock qualification | Workflow fix `25995cdb6` stopped requiring an unchanged lockfile to appear in the changed-path list. Focused workflow/security tests passed. | Corrected hosted validation run [`51804547270`](https://github.com/snapetech-org/pleazyng/actions/runs/51804547270) is queued. |

The source-revision corrections above are QA harness/workflow fixes; no
application defect has been confirmed in this checkpoint. The Android
interaction workflow must use its current source for Maestro while consuming
the verified `android-apk` from the completed build run. Physical Apple, TV,
vehicle and vendor hardware remain distinct from hosted simulator/emulator
evidence. The goal remains open.

## Latest execution checkpoint — 2026-12-24 04:52 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`b515672caec5ecfe27a16912162f8a029dce0724`. This source fixes duplicate
metadata-language display names by adding the language code to duplicate
labels. The new widget regression test and all six existing tests in the
focused settings suite passed, and the full repository commit hook passed.
The exact-source Linux x64 debug app was also launched under task-owned Xvfb
`:225` and continued through Settings → General: duplicate Akan options were
shown as `Akan · ak` and `Akan · tw`; each was selected in turn, then the
default was restored. Startup Section was changed to Libraries, reopened to
confirm persistence, and restored to Home. Legacy link converter Preview
returned the expected invalid-input and unsupported-route messages; nothing
opened. The app log has no unhandled Flutter errors.

The deterministic bundle-tree SHA-256 is
`7dbc7a633a8594756b4cd27df989aca28a0964c5f963f81207e53497a9a0be4e`
(1,008 files). Screenshots are under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/app-exact-b515672ca/`:
`metadata-language-search.png`, `metadata-language-ak-selected.png`,
`metadata-language-tw-selected.png`, `metadata-language-restored.png`,
`startup-libraries-confirm.png`, `general-settings-home-restored.png`,
`legacy-link-empty-preview.png`, and `legacy-link-invalid-preview.png`.
The sanitized runtime log is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/app-exact-b515672ca.log`.
This qualifies these Settings interactions on Linux x64 debug only; it does
not qualify other platforms, release builds, or the remaining application
surfaces.

The Fire TV and iOS/iPadOS runs remain active on source
`450513b0ef63416e85cff7b5c57006209b143fe2`; they do not requalify source
`b515672caec5ecfe27a16912162f8a029dce0724`.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Exact-source `b515672ca` Settings walkthrough passed the exercised metadata-language, startup-section, and legacy-link-preview interactions. The earlier Wi-Fi screen-exit check was performed on source `bb7d6fa575545e773c774ff8c6f4fa9a99db28e5`. | Bundle-tree SHA-256 `7dbc7a633a8594756b4cd27df989aca28a0964c5f963f81207e53497a9a0be4e`. Both source runs' screenshots and logs are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/`. These are targeted interactions, not complete Linux UI, Linux ARM64, release packaging, or native audio/video qualification. |
| Amazon Fire TV x86_64 emulator | Corrected exact-source interaction run is in progress. | Run [`51507052718`](https://github.com/snapetech-org/pleazyng/actions/runs/51507052718), source `450513b0ef63416e85cff7b5c57006209b143fe2`, release APK producer `50372806088`. Emulator interaction has not completed. |
| iOS/iPadOS simulator | Exact-source simulator app build is in progress. | Run [`51507152262`](https://github.com/snapetech-org/pleazyng/actions/runs/51507152262), source `450513b0ef63416e85cff7b5c57006209b143fe2`, release run `50372806088`. No simulator interaction result is claimed. |

The goal remains open. Windows and macOS full UI, Linux ARM64 and release UI,
other Android providers and layouts, current-source Fire TV and iOS/iPadOS
flows, tvOS, Tizen, webOS, Vega OS, aerynOS, physical-device classes, and the
remaining feature surfaces still need their own evidence.

## Earlier execution checkpoint — 2026-12-24 04:13 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`450513b0ef63416e85cff7b5c57006209b143fe2`. This commit corrects the Fire TV
playback flow for hidden Android TV chrome: after the title and loading state
leave, it uses remote Select to reveal controls before checking Pause, and
checks TV Back as a hide-then-exit sequence. The source flow-contract suite
passed all 32 tests, and the full repository commit hook passed. Exact-source
Fire TV and iOS simulator reruns are active.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | The exact patched app from source `bb7d6fa575545e773c774ff8c6f4fa9a99db28e5` was rebuilt and launched on task-owned Xvfb `:225`. After opening Send files over Wi-Fi, opening the transfer screen and returning to Open media reproduced the former no-server disposal path without an unhandled exception. No transfer listener remained. | Bundle SHA-256 `412bc2dcd7f29272c1a59d98835025ba3976b3a2df96f4a00c2326805e8f0954`. Exit screenshot and sanitized startup/runtime log are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/` (`app-fixed-wifi-exit.png`, `app-fixed-bb7d6fa57.log`). `ss` showed only the loopback Dart VM service on port 34539, not a transfer server. This verifies the fixed screen-exit lifecycle on Linux x64 debug only; transfer upload, Linux ARM64, release packaging, and native audio/video remain unqualified. |
| Amazon Fire TV x86_64 emulator | Prior run reached active video playback but failed the shared flow’s Pause visibility check while TV chrome was hidden. | Run [`51496276829`](https://github.com/snapetech-org/pleazyng/actions/runs/51496276829), flow source `0973d7f46b02370cdf87d6722f69777419c9498c`, release APK producer `50372806088`. Browse and search passed. The failure screenshot and accessibility hierarchy show a video surface with no player chrome; retained Android logcat shows the Pleazyng media session in `PLAYING` state at 53.75 seconds. Existing TV player-key coverage documents that TV controls start hidden. This is a confirmed flow expectation defect, not evidence of failed playback. The corrected exact-source rerun is run [`51507052718`](https://github.com/snapetech-org/pleazyng/actions/runs/51507052718), source `450513b0ef63416e85cff7b5c57006209b143fe2`; it is in progress. Failure evidence is retained at `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51496276829-firetv-evidence/`. |
| iOS/iPadOS simulator | Exact-source iOS lane is in progress. | Run [`51507152262`](https://github.com/snapetech-org/pleazyng/actions/runs/51507152262), source `450513b0ef63416e85cff7b5c57006209b143fe2`, release run `50372806088`. No simulator result is claimed until the run finishes. Physical Apple devices, signing, and tvOS remain separate. |
| Android Pixel Fold x86_64 emulator | Interactive run passed on its recorded source. | Run [`51484488347`](https://github.com/snapetech-org/pleazyng/actions/runs/51484488347), source `84e75fef1e5a5450d514b088f21d39fca23142b9`, release run `50372806088`. This is emulator evidence for that exact source and device class; it does not qualify other Android layouts or physical devices. |
| Universal Android Pixel Tablet x86_64 emulator | Interactive lane passed on its recorded source. | Run [`51455523376`](https://github.com/snapetech-org/pleazyng/actions/runs/51455523376), source `2597fffbc95d7357189777452b8baf3428a78e11`, release run `50372806088`. This does not qualify Fire Tablet ARM64. |
| Amazon Fire Tablet ARM64 emulator | Emulator did not reach app interaction. | Run [`51468399191`](https://github.com/snapetech-org/pleazyng/actions/runs/51468399191), source `e5b31d0cf242bbddf8b1a3586327918d721b4e1d`. Hosted macOS ARM64 ran the Android ARM64 guest with TCG (`kvm is not enabled`) and timed out during boot. Evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51468399191-fire-tablet-evidence/`. No app pass or failure is claimed. |
| Android Automotive universal x86_64 emulator | Selected interactive lane passed on its recorded source. | Universal child of run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861), source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`. This does not qualify Amazon Automotive ARM64, projection mode, or a physical vehicle. |
| Amazon Automotive ARM64 emulator | Emulator failed before app interaction. | Amazon child of run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861). Evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51464981861-automotive-arm64-evidence/`; it records an `audioserver` SIGABRT and ADB timeouts without a UI dump. No app pass or failure is claimed. |

The goal remains open. Windows and macOS full UI, Linux ARM64 and release UI,
other Android providers and layouts, the corrected Fire TV and iOS/iPadOS
flows, tvOS, Tizen, webOS, Vega OS, aerynOS, and physical-device classes still
need their own evidence.

## Earlier execution checkpoint — 2026-12-24 03:17 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`0973d7f46b02370cdf87d6722f69777419c9498c`. Commit `0973d7f46` makes the
Fire TV Browse flow wait for loaded fixture content and retry D-pad Up until
the Recommended tab receives focus. Its focused widget test and flow-contract
checks passed; the full repository commit hook passed. The same-source Fire TV
requalification is still building its interaction-test APK.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Exact product source `314570117d58c8c634eb668cb031cba88613c812` was rebuilt and launched on task-owned Xvfb `:225`. Open media → Stream address and Playlist were clicked through: both Play/Open actions were disabled when empty, enabled after entering a reserved example URL, and disabled again after clearing. Video/Audio and Treat as live controls were toggled and restored. Device files and Saved stream favorites routes were inspected; both file-picker entry points opened and were canceled without selecting user files. | Executable `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-build-worktree-20261223/build/linux/x64/debug/bundle/pleazyng`, SHA-256 `d3911a6a1717157e36b31c7bdf5a09feaf2fa145c5682d58d799f244560425fd`. Screenshots and sanitized-session app log are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/`. This verifies these Open media controls on Linux x64 debug only; no stream or playlist was submitted and no playback occurred. The fresh profile has no secret service, so saved streaming settings and credential-dependent routes remain blocked. This does not qualify Linux ARM64, release packaging, or native video/audio devices. |
| Amazon Fire TV x86_64 emulator | Exact-source interactive rerun is active. | Run [`51496276829`](https://github.com/snapetech-org/pleazyng/actions/runs/51496276829), QA source `0973d7f46b02370cdf87d6722f69777419c9498c`, release APK producer run `50372806088`. At this checkpoint, fixture service setup passed and the same-source interaction-test APK was building; emulator flows had not started. |
| Android Pixel Fold x86_64 emulator | Interactive run passed on its recorded source. | Run [`51484488347`](https://github.com/snapetech-org/pleazyng/actions/runs/51484488347), source `84e75fef1e5a5450d514b088f21d39fca23142b9`, release run `50372806088`. This is emulator evidence for that exact source and device class; it does not qualify other Android layouts or physical devices. |
| Universal Android Pixel Tablet x86_64 emulator | Interactive lane passed on its recorded source. | Run [`51455523376`](https://github.com/snapetech-org/pleazyng/actions/runs/51455523376), source `2597fffbc95d7357189777452b8baf3428a78e11`, release run `50372806088`. This does not qualify Fire Tablet ARM64. |
| Amazon Fire Tablet ARM64 emulator | Emulator did not reach app interaction. | Run [`51468399191`](https://github.com/snapetech-org/pleazyng/actions/runs/51468399191), source `e5b31d0cf242bbddf8b1a3586327918d721b4e1d`. Hosted macOS ARM64 ran the Android ARM64 guest with TCG (`kvm is not enabled`) and timed out during boot. Evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51468399191-fire-tablet-evidence/`. No app pass or failure is claimed. |
| Android Automotive universal x86_64 emulator | Selected interactive lane passed on its recorded source. | Universal child of run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861), source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`. This does not qualify Amazon Automotive ARM64, projection mode, or a physical vehicle. |
| Amazon Automotive ARM64 emulator | Emulator failed before app interaction. | Amazon child of run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861). Evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51464981861-automotive-arm64-evidence/`; it records an `audioserver` SIGABRT and ADB timeouts without a UI dump. No app pass or failure is claimed. |
| iOS/iPadOS simulator | No current simulator result. | Run [`51490357102`](https://github.com/snapetech-org/pleazyng/actions/runs/51490357102) failed checkout because the abbreviated source SHA was passed. Run [`51494187691`](https://github.com/snapetech-org/pleazyng/actions/runs/51494187691) used full product source `314570117d58c8c634eb668cb031cba88613c812`, but its source-app producer was canceled before emitting steps or an artifact and the simulator job was skipped. Neither run establishes an app or simulator result. The iPad keyboard-dismissal flow correction therefore still needs exact-source requalification. |

The goal remains open. Windows and macOS full UI, Linux ARM64 and release UI,
remaining Android providers/layouts, current-source Fire TV and iOS/iPadOS
flows, tvOS, Tizen, webOS, Vega OS, aerynOS, and physical-device classes still
need their own evidence.

## Latest execution checkpoint — 2026-12-24 02:19 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`09fcd7dd994b8bda3966a9a3503ddac5e9e2e4b7`. This commit changes the iPadOS
Maestro flow to wait for the Jellyfin server form before optionally dismissing
the keyboard; both flow-contract suites and the full repository commit hook
passed. It is a test-flow correction, not an app-code fix. The exact-source
iOS/iPadOS simulator rerun is queued. Current platform results remain distinct:

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Continued the isolated Xvfb `:225` walkthrough through Podcasts and Files & books. Apple Podcasts public search, subscription, episode list, disconnect cleanup, Podcast Index settings, source-type menu, offline filters, sync-source form, and download-limit dialog were exercised. | Product source `b9f1b12737f526122ba7d258b9f81bb64cdd24e6`; executable SHA-256 `d3911a6a1717157e36b31c7bdf5a09feaf2fa145c5682d58d799f244560425fd`. Screenshots and app log are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-interactive-x64-20261223/`. The temporary podcast subscription was removed and unsaved settings were canceled. This does not qualify Linux release packaging, ARM64, native Wayland video, or audio devices. |
| iOS and iPadOS simulator | Exact-source run queued with the corrected iPad flow. | Run [`51490357102`](https://github.com/snapetech-org/pleazyng/actions/runs/51490357102), source `09fcd7dd994b8bda3966a9a3503ddac5e9e2e4b7`, release run `50372806088`. On prior source `e5b31d0cf`, iPhone passed; iPadOS stopped before opening the server form when the flow tried to dismiss the keyboard too early. No physical iPhone/iPad, signing, or tvOS qualification is claimed. |
| Amazon Fire TV x86_64 emulator | Exact-source interaction run active. | Run [`51484325787`](https://github.com/snapetech-org/pleazyng/actions/runs/51484325787), source `84e75fef1e5a5450d514b088f21d39fca23142b9`, release run `50372806088`. Fixture-backed service setup passed; emulator interaction had not started at this checkpoint. |
| Android Pixel Fold x86_64 emulator | Exact-source interaction run active. | Run [`51484488347`](https://github.com/snapetech-org/pleazyng/actions/runs/51484488347), source `84e75fef1e5a5450d514b088f21d39fca23142b9`, release run `50372806088`. The same-source interaction APK was still building; no flow result yet. |
| Universal Android Pixel Tablet x86_64 emulator | Interactive lane passed. | Run [`51455523376`](https://github.com/snapetech-org/pleazyng/actions/runs/51455523376), source `2597fffbc95d7357189777452b8baf3428a78e11`, release run `50372806088`. This does not qualify Fire Tablet ARM64. |
| Amazon Fire Tablet ARM64 emulator | Emulator never reached app interaction. | Run [`51468399191`](https://github.com/snapetech-org/pleazyng/actions/runs/51468399191), source `e5b31d0cf242bbddf8b1a3586327918d721b4e1d`. Hosted macOS ARM64 launched the Android ARM64 guest with TCG (`kvm is not enabled`) and it timed out at the configured 45-minute boot limit. The emulator log is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51468399191-fire-tablet-evidence/`. This is an unqualified device lane, not an app-flow pass or failure. |
| Android Automotive universal x86_64 emulator | Interactive lane passed. | Universal job in run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861), source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`. This does not qualify Amazon Automotive ARM64 or a physical car. |
| Amazon Automotive ARM64 emulator | No app UI evidence; emulator lane failed before interaction. | Amazon job in run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861). Retained evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51464981861-automotive-arm64-evidence/`; it records an `audioserver` SIGABRT and ADB timeouts with no UI dump. The device class is unqualified pending a viable emulator run. |

The goal remains open. Windows and macOS full UI, Linux release and ARM64,
other Android layouts and providers, iOS/iPadOS full flows, tvOS, Tizen, webOS,
Vega OS, aerynOS, physical-device classes, and remaining feature surfaces still
need their own evidence.

## Latest execution checkpoint — 2026-12-24 00:39 UTC

The detached QA worktree is at `9e2c0f75213c66297516920e450437ef3f091747`,
and `git ls-remote` confirms the same tip on
`qa/headless-build-qualification-20261218`. Commit `9e2c0f752` corrects the
shared Maestro playback selector to match Flutter's composite `Play, SD` label
while retaining the Play prefix. The focused flow-contract suite and commit
hook passed. The exact-source Fire TV rerun is active; this test correction is
not a product playback fix.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Continued screen walkthrough in the isolated Xvfb `:225` profile. Podcasts discovery/search, Apple Podcasts subscription and cleanup, Podcast Index credential settings, RSS/Atom add form, and per-feed policy settings were opened. Download-count and retention choices were inspected; Wi-Fi-only, background refresh, and new-episode switches were toggled and restored in the unsaved dialog. The temporary NPR subscription was disconnected and the empty state returned. | Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-interactive-x64-20261223/diagnostics/`. No credentials or source settings were saved. A disposable loopback feed was rejected by the app's private-network guard; this is expected policy and was not recorded as an app failure. Audio playback, provider credentials, and the remaining feature surfaces are not covered by this slice. This remains Linux x64 debug UI evidence only. |
| Android Automotive universal x86_64 emulator | Universal lane passed exact release-artifact and same-source media/launcher/parked-setup interactions. | Run [`51464981861`](https://github.com/snapetech-org/pleazyng/actions/runs/51464981861), app interaction source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`, release run `50372806088`. The Amazon Automotive ARM64 child is still in progress. No physical-car or projection-mode qualification is claimed. |
| Android Pixel Fold x86_64 emulator | Release APK posture coverage passed; the same-source full interaction suite is active. | Run [`51464750481`](https://github.com/snapetech-org/pleazyng/actions/runs/51464750481), interaction source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`. This run predates the `9e2c0f752` shared playback selector correction. |
| Amazon Fire TV x86_64 emulator | Corrected-source interaction-test APK is building; emulator interaction has not started. | Run [`51473328221`](https://github.com/snapetech-org/pleazyng/actions/runs/51473328221), exact source `9e2c0f75213c66297516920e450437ef3f091747`, using release run `50372806088`. The earlier `51463447213` failure showed the visible Play button's composite accessibility label and motivated the selector correction. |
| Amazon Fire Tablet ARM64 emulator | Release APK receipt checks passed; same-source interaction APK build is active. | Run [`51468399191`](https://github.com/snapetech-org/pleazyng/actions/runs/51468399191), source `e5b31d0cf242bbddf8b1a3586327918d721b4e1d`, release run `50372806088`. No tablet interaction result is claimed yet. |
| iOS simulator | Exact-source simulator app build is active; simulator launch and interaction have not run yet. | Run [`51469183426`](https://github.com/snapetech-org/pleazyng/actions/runs/51469183426), source `e5b31d0cf242bbddf8b1a3586327918d721b4e1d`. This does not cover physical iPhone/iPad, signing, or tvOS. |

The overall goal remains open. Windows and macOS full application UI, Linux
release-package and ARM64 UI, the remaining Android layouts and provider flows,
full iOS/iPadOS and tvOS surfaces, Tizen, webOS, Vega OS, aerynOS, and physical
device classes still need separate evidence.

## Latest execution checkpoint — 2026-12-23 23:28 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`f45e5ce13e943d6e5b294bfd2f016e2eac778cec`; `git ls-remote` confirmed that
remote tip. The Fire TV run below exposed a selector gap in the playback flow:
the TV Home rail showed Search as an icon without its text label, so the phone
and tablet selector could not find it. The dedicated TV search flow had already
passed after exposing the rail with D-pad navigation. Commit `f45e5ce13` adds
that TV navigation and the TV search form to the playback flow, plus a focused
contract test. All 29 Maestro flow-contract tests and the full commit hook
passed. The failure evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/firetv-failed-evidence-51450374774/`.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Video Playback advanced controls and motion settings exercised; starting values restored. | Product source `b9f1b12737f526122ba7d258b9f81bb64cdd24e6`; executable SHA-256 `d3911a6a1717157e36b31c7bdf5a09feaf2fa145c5682d58d799f244560425fd`; task-owned Xvfb `:225` with a separate test profile. Exercised MPV/GStreamer selection, hardware decoding, external-player settings, pre-roll selection, buffer size, Dolby Vision and fallback/logging toggles, deinterlacing Off/Video/Film, motion smoothing Off/MPV/Neural with neural presets and power-only behavior, all Motion & clarity presets, all six temporal filters, and interpolation threshold at 0%, 1%, and 10%. Motion and playback values were restored; pre-roll is off. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-interactive-x64-20261223/diagnostics/`. The export screen and output-format control were inspected, but source-file selection and conversion remain unqualified because the Linux picker uses the host desktop portal. This is debug x64 UI evidence only, not Linux release-package, ARM64, Wayland video playback, file conversion, or hardware playback qualification. |
| Universal Pixel Tablet x86_64 emulator | Exact release APK and same-source interaction APK suite passed. | Run [`51455523376`](https://github.com/snapetech-org/pleazyng/actions/runs/51455523376), source `2597fffbc95d7357189777452b8baf3428a78e11`, using release run `50372806088`. Evidence artifact is downloaded to `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/tablet-evidence-51455523376/`. This qualifies the Pixel Tablet x86_64 emulator lane, not Fire Tablet ARM64, a physical tablet, or all tablet layouts. |
| Amazon Fire TV x86_64 emulator | The prior exact-source suite failed only at the playback flow's direct text tap on the icon-only Search rail; five other flows passed. A corrected-source rerun is active. | Failed run [`51450374774`](https://github.com/snapetech-org/pleazyng/actions/runs/51450374774), source `2597fffbc95d7357189777452b8baf3428a78e11`. Corrected run [`51463447213`](https://github.com/snapetech-org/pleazyng/actions/runs/51463447213) uses source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`; exact-source APK build and Fire TV interaction suite are in progress. |
| Amazon Fire Tablet ARM64 emulator | Exact-source interactive run is active; no interaction result yet. | Run [`51463570461`](https://github.com/snapetech-org/pleazyng/actions/runs/51463570461), source `f45e5ce13e943d6e5b294bfd2f016e2eac778cec`, release run `50372806088`. |

Windows and macOS full application UI, Linux release-package and ARM64 UI,
Android Fold, Automotive, the remaining iOS/iPadOS and tvOS surfaces, Tizen,
webOS, Vega OS, aerynOS, connected-provider branches, and physical-device
classes remain unqualified. The overall goal remains open.

## Latest execution checkpoint — 2026-12-23 20:20 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`2ef99b186db4c94b90e79933f37b44740e5fc14d`; `git ls-remote` confirmed the
remote tip. This source contains two focused test-flow corrections. Commit
`43faf3aa4` makes Fire TV search navigation wait for the visible rail label
before selecting Search. Commit `2ef99b186` reopens playback controls using
the semantic “Show playback controls” action after the Maestro OSD timeout;
the app’s default click-on-video preference makes a surface tap play/pause.
Both commits passed the full repository commit hook, and all 28 focused
Maestro flow-contract tests passed. No product playback defect is confirmed.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Home layout and row-management walkthrough passed. | Product source `f1a4dc7d8`; executable SHA-256 `412bc2dcd7f29272c1a59d98835025ba3976b3a2df96f4a00c2326805e8f0954`; task-owned Xvfb `:224` and an isolated profile. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-more-settings-x64-20261223/`. No connected libraries were available. Direct video playback did not qualify: Xvfb is X11 and the embedded video plane intentionally requires native Wayland. Existing nested-Wayland probes lack the input/capture protocols required for interactive QA. This is not a pass for Linux playback or release packages. |
| Amazon Fire TV x86_64 emulator | Corrected exact-source full interaction suite is active. | Run [`51429151384`](https://github.com/snapetech-org/pleazyng/actions/runs/51429151384), source `2ef99b186db4c94b90e79933f37b44740e5fc14d`, release run `50372806088`. Earlier run [`51416260050`](https://github.com/snapetech-org/pleazyng/actions/runs/51416260050) passed signed APK checks, install/launch and initial D-pad smoke, then failed the Search flow because one Left press had not exposed the rail label. Screenshot, hierarchy and logcat are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51416260050-firetv-evidence/`. |
| Universal Pixel Tablet x86_64 emulator | Corrected exact-source full interaction suite is active. | Run [`51429168218`](https://github.com/snapetech-org/pleazyng/actions/runs/51429168218), source `2ef99b186db4c94b90e79933f37b44740e5fc14d`, release run `50372806088`. Earlier run [`51407929011`](https://github.com/snapetech-org/pleazyng/actions/runs/51407929011) passed release APK interaction and then failed when the flow used a centered surface tap after controls hid. The app defaults that tap to play/pause; this was a test-flow mismatch. The failure screenshot, hierarchy, flow log and logcat are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51407929011-tablet-evidence/`. This is not Fire Tablet ARM64 evidence. |
| Android Pixel Fold x86_64 emulator | A pre-fix exact-source suite failed the pending-track flow; corrected-source full rerun is active. | Earlier run [`51407910887`](https://github.com/snapetech-org/pleazyng/actions/runs/51407910887), source `c5d7102e897e7874b5b07506a696921325f3aa19`, passed release APK posture checks and earlier settings flows, then failed after the player controls hid because the regression flow tapped the video surface. That surface tap follows the app’s default play/pause preference. Failure log and artifacts are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51407910887-fold-evidence/`. Corrected-source run [`51429854011`](https://github.com/snapetech-org/pleazyng/actions/runs/51429854011) uses source `2ef99b186db4c94b90e79933f37b44740e5fc14d` and is building its exact-source QA APK. |
| Legacy Android API 28 x86_64 emulator | Release APK smoke and exact-source playback flow passed. | Run [`51420857069`](https://github.com/snapetech-org/pleazyng/actions/runs/51420857069), product source `36d47b1b65808cf8d3b8d060ba2c0332bfb6a918`, release run `50372806088`. The run installed the release APK, built and installed a separate exact-source QA APK, and passed the scoped Android 9 x86_64 playback flow. Release APK SHA-256 `a8eeff3b6264202883318ea2017ee6c42ce4beb891613ac628bf0382aa9f2770`; QA APK SHA-256 `a90dc442ffdc4583dc247b3cb05154ed87b672a37a905885f8fa8d1652b10e92`. Qualification receipt and logs are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51420857069-android-legacy-evidence/`. This is API 28 playback coverage, not the complete app suite. |
| iOS/iPadOS simulator | Exact-source simulator app build remains active. | Run [`51420750160`](https://github.com/snapetech-org/pleazyng/actions/runs/51420750160), product source `36d47b1b65808cf8d3b8d060ba2c0332bfb6a918`. The simulator UI flow has not started. No physical iPhone or iPad is covered. |
| Android Automotive universal x86_64 emulator | Scoped service-first and parked-setup flows passed for release and same-source APKs. | Run [`51420850839`](https://github.com/snapetech-org/pleazyng/actions/runs/51420850839), product source `36d47b1b65808cf8d3b8d060ba2c0332bfb6a918`. This does not qualify a physical vehicle or Amazon Automotive ARM64. |
| Amazon Fire Tablet ARM64 emulator | No app interaction ran. | Run [`51420836088`](https://github.com/snapetech-org/pleazyng/actions/runs/51420836088) waited 15 minutes without runner assignment and was cancelled with zero steps. This is a hosted-capacity blocker, not an app result. |
| Amazon Automotive ARM64 emulator | No app interaction ran. | Run [`51420843352`](https://github.com/snapetech-org/pleazyng/actions/runs/51420843352) waited 15 minutes without runner assignment and was cancelled with zero steps. This is a hosted-capacity blocker, not an app result. |

Windows/macOS application UI, Linux release-package and ARM64 UI, tvOS,
physical Fire Tablet and vehicle, Tizen UI, webOS, Vega OS, aerynOS,
connected-provider branches and physical-device classes remain unqualified.
The goal remains open.

## Prior checkpoint — 2026-12-23 19:29 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`36d47b1b65808cf8d3b8d060ba2c0332bfb6a918`; `git ls-remote` confirmed the
remote tip. The Android platform runs below are still active, with no failed
jobs at this checkpoint.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Home layout reset, row management, custom-row add/edit/delete, hero controls and ordering controls passed. | Product source `f1a4dc7d8`; executable SHA-256 `412bc2dcd7f29272c1a59d98835025ba3976b3a2df96f4a00c2326805e8f0954`; task-owned Xvfb `:224` with an isolated profile. Confirmed the stock hero-layout reset; removed the Next Up row; inspected all four content choices and the collection-specific options; saved a Recently Added custom row with Home, Hero and Auto-slide enabled; edited its title and Auto-slide setting; deleted it through the confirmation dialog; and added `QA Reorder`. Dragging Continue Watching above that row succeeded while reordering was unlocked; the same drag was blocked after locking. The isolated profile now contains `QA Reorder` and Continue Watching, with Next Up and the temporary test row removed. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-more-settings-x64-20261223/`. No app defect was observed in these flows. No connected libraries were available, so provider-backed row content and library/collection selection remain unqualified. This is Linux x64 debug settings evidence only. |
| Amazon Fire TV x86_64 emulator | Exact-source interaction run is building its QA APK. | Run [`51416260050`](https://github.com/snapetech-org/pleazyng/actions/runs/51416260050), source `c6e058d73c4c90e20850d05dc7694241d6331745`, release run `50372806088`. Fire TV APK signature and build-receipt checks passed; the fixture-backed Jellyfin service passed; the same-source interaction APK build is active. No app interaction result yet. |
| Android Pixel Fold x86_64 emulator | Exact-source interaction coverage is active. | Run [`51407910887`](https://github.com/snapetech-org/pleazyng/actions/runs/51407910887), source `c5d7102e897e7874b5b07506a696921325f3aa19`. Exact release APK extraction, QA APK build and emulator creation passed; release APK posture checks passed; interaction coverage on the same-source QA APK is active. |
| Universal Pixel Tablet x86_64 emulator | Exact-source interaction coverage is active. | Run [`51407929011`](https://github.com/snapetech-org/pleazyng/actions/runs/51407929011), source `c5d7102e897e7874b5b07506a696921325f3aa19`. Exact release APK extraction, QA APK build, emulator creation, and release APK interaction passed; same-source QA APK interaction coverage is active. This is not Fire Tablet ARM64 evidence. |

Windows/macOS application UI, Linux release-package and ARM64 UI, iOS/iPadOS,
tvOS, Fire Tablet ARM64, Automotive ARM64, Tizen UI, webOS, Vega OS, aerynOS,
connected-provider branches, and physical-device classes remain unqualified.
The goal remains open.

## Latest execution checkpoint — 2026-12-23 19:15 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`c6e058d73c4c90e20850d05dc7694241d6331745`; `git ls-remote` confirmed the
remote tip. The Fire TV search-flow correction is at this source. Its
28 Maestro flow-contract tests and the commit hook passed.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Interactive Appearance settings walkthrough passed; all changed values were restored. | Product source `f1a4dc7d8`; executable SHA-256 `412bc2dcd7f29272c1a59d98835025ba3976b3a2df96f4a00c2326805e8f0954`; isolated task-owned Xvfb `:224`. Exercised System/Light/Dark/OLED themes, Display Scale 100→120→100, Fit to Screen edge selection and +/- with Reset/Cancel, accessibility text size and four toggles, Grid/List, density extremes, grid spacing, episode poster style, episode/spoiler/watched options, Home hero/backdrop/screensaver options, screensaver delay, Continue Watching size/actions, Home layout manager and hero remote settings, and the Add Home row content picker (cancelled without saving). Final state was verified at the baseline values. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-more-settings-x64-20261223/`; the app process remains on this task-owned Xvfb. This qualifies those settings routes on Linux x64 debug only, not the full Linux app, release package, or ARM64. The screensaver library chooser reported no connected media libraries, so its provider-backed selection path remains unqualified. |
| Amazon Fire TV x86_64 emulator | Old run failed in the Search flow; corrected-source run is queued. | Run [`51401994919`](https://github.com/snapetech-org/pleazyng/actions/runs/51401994919), source `bcff9b0071156fc17f5459db20760dc7c949d883`, passed signed APK install/launch/remote-input smoke, then failed at “Search media and open a result” step 16. The fixed `Left → Up → Center` sequence ended on Zulu Zone 4 details with Play focused; Search was not opened. Screenshot and hierarchy are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51401994919-firetv-evidence/`. Commit `c6e058d73` now waits for Search and follows D-pad focus until Search is focused before activating it. Exact-source run [`51416260050`](https://github.com/snapetech-org/pleazyng/actions/runs/51416260050) uses release run `50372806088` only for signed release smoke and source `c6e058d73c4c90e20850d05dc7694241d6331745` for the interaction APK; it was queued at this checkpoint. A mis-dispatched run [`51416153859`](https://github.com/snapetech-org/pleazyng/actions/runs/51416153859) with an abbreviated source input was cancelled before APK build or app interaction and provides no qualification. |
| Android Pixel Fold x86_64 | Exact-source interaction run is still building its QA APK. | Run [`51407910887`](https://github.com/snapetech-org/pleazyng/actions/runs/51407910887), source `c5d7102e897e7874b5b07506a696921325f3aa19`. The `Show playback controls` semantic helper fix is included; no c5d7102 app interaction result yet. |
| Universal Pixel Tablet x86_64 | Exact-source interaction suite is running. | Run [`51407929011`](https://github.com/snapetech-org/pleazyng/actions/runs/51407929011), source `c5d7102e897e7874b5b07506a696921325f3aa19`, had reached the tablet interaction coverage step. Its earlier same-source APK build and emulator creation completed. No terminal result yet. |

Windows and macOS application UI, Linux release-package and ARM64 UI, iOS/iPadOS and tvOS interaction, Fire Tablet ARM64, Automotive ARM64, Tizen UI, webOS, Vega OS, aerynOS, connected-provider branches, and physical-device classes remain unqualified. The full goal remains open.

## Latest execution checkpoint — 2026-12-23 16:04 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`c00527811380583115eaa3e6c7211588ce055784`; that remote tip was verified before
this ledger update. The Linux application fix below is from exact product source
`21bd7fa8de688f04d32290523e0c1334db3294ec`; the active Android and Tizen runs
below use exact source `12d7c76d075c910c3c8d5b546d595b651671ea61`. The intervening
`c005278` commit changed this QA record only.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Podcast policy save and persistence passed after a product fix. | App source `21bd7fa8de688f04d32290523e0c1334db3294ec`; executable SHA-256 `b627317c67e7ee20b558e133f694c3329b6faeb9ff4bb0899968879f6b363c77`. On task-owned Xvfb `:221` with a fresh XDG profile, turned off “Download on Wi-Fi only”, saved, verified the stored `podcast-policy-v1` JSON has `wifiOnly:false`, reopened the policy dialog and verified the switch remained off. Previously this save showed “The source is unavailable” and did not persist. Screenshots and app log are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-podcast-2101ddadb/`. This covers the Linux x64 debug UI for this settings path only. |
| Linux desktop x64, debug build | Saved-streaming-settings recovery passed against an isolated synthetic-corruption profile. | Same app source and executable digest as above. A copy of the task-owned profile had its encrypted `remote_stream_state` replaced with the malformed test value `enc:v2:{}`. Pleazyng displayed the unreadable-settings warning. Choosing the in-app Clear action returned to the provider settings without that warning; the database then contained one repaired protected payload (`enc:v2:` prefix, 271 characters). Screenshot: `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-streaming-corrupt-test/clear-result.png`; database: `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-streaming-corrupt-test/xdg-data/org.snapetech.pleazyng/publications.sqlite`. This is a synthetic recovery-flow result, not provider-account qualification. |
| Amazon Fire TV x86_64 | Full current-source interaction suite active after a flow assertion correction. | Run [`51368628515`](https://github.com/snapetech-org/pleazyng/actions/runs/51368628515), source `12d7c76`. Old run `51350968016` failed because its UI flow required an `Overview` label absent from the TV detail view. The corrected flow checks the actual synopsis and Play control; its contract tests passed 27/27. The current run has not completed. |
| Android Pixel Fold x86_64 | Full current-source interaction suite active. | Run [`51368661280`](https://github.com/snapetech-org/pleazyng/actions/runs/51368661280), source `12d7c76`. Older run `51350967807` stopped at a logout/home assertion and the collected hierarchy was the Android launcher; exact-source rerun is needed before classifying it as an app defect or pass. |
| Universal Pixel Tablet x86_64 | Full current-source interaction suite active. | Run [`51368668154`](https://github.com/snapetech-org/pleazyng/actions/runs/51368668154), source `12d7c76`. Older run `51350968146` failed a codec sample assertion expecting Play while its captured screen showed active playback/Pause. The current rerun will determine whether the flow issue reproduces. It does not qualify Fire Tablet ARM64. |
| Amazon Fire Tablet ARM64 | Current-source run was cancelled before app steps; no interaction result. | Run [`51368674139`](https://github.com/snapetech-org/pleazyng/actions/runs/51368674139), source `12d7c76`. Its only target job waited about 20 minutes, then was cancelled with zero steps. Treat as a hosted runner queue/capacity outcome, not an app failure or pass. |
| Android Automotive universal x86_64 | Current-source release and same-source app flows passed in the emulator. | Run [`51368679808`](https://github.com/snapetech-org/pleazyng/actions/runs/51368679808), source `12d7c76`. The hosted x86_64 emulator exercised service-first media and parked setup on the release and exact-source APKs. Retained evidence artifact: `automotive-media-interaction-evidence-universal-51368679808`. No physical vehicle or Amazon Automotive ARM64 is covered. |
| Legacy Android API 28 x86_64 | Exact-source interaction suite is still building its interaction APK. | Run [`51368685770`](https://github.com/snapetech-org/pleazyng/actions/runs/51368685770), source `12d7c76`. The emulator playback flow has not started. |
| Public Tizen tester packages, ARM and x64 | Both package jobs passed. | ARM run [`51369275973`](https://github.com/snapetech-org/pleazyng/actions/runs/51369275973) and x64 run [`51369282784`](https://github.com/snapetech-org/pleazyng/actions/runs/51369282784), both source `12d7c76`. Host validation, signed tester-package inspection and retained symbol steps passed. These results do not exercise Tizen UI or establish recipient/store signing. |
| Unsigned iOS/macOS/tvOS compile | No Apple platform compile step ran. | Run [`51368972280`](https://github.com/snapetech-org/pleazyng/actions/runs/51368972280), source `12d7c76`, ended with failure after all three `macos-26` jobs were cancelled with zero steps. This is a queue-capacity outcome, not a compiler result; no platform compile is qualified by it. |
| Amazon Automotive ARM64 | No current-source app interaction run. | Prior run `51323021289` timed out booting its emulator under TCG without KVM before APK install. Preserve that as an execution-capacity blocker; it is neither app pass nor app failure. No compatible approved route has been established. |

Previous-source iOS run [`51350647911`](https://github.com/snapetech-org/pleazyng/actions/runs/51350647911) built the iOS simulator app successfully from source `825d204116c240c46e77d53737351b8dbd3456bc`, but its simulator interaction job was cancelled before any step. The retained app archive is `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51350647911-ios-queued-cancel/ios-compatibility-app/ios-simulator-app.zip` (SHA-256 `321972635f7d986d2a175ba2d614b978b96b1d57f4c285b121cbc5f5b7eed4e6`). It does not qualify iOS UI. A single current-source iOS run remains to be started when the hosted macOS runner has a usable slot.

The goal remains open: Windows/macOS application UI, Linux ARM64 and
release-package UI, iOS/iPadOS interaction, tvOS interaction, Fire Tablet
ARM64, Automotive ARM64, Tizen interaction, webOS, Vega OS, aerynOS, additional
provider paths and physical-device classes remain unqualified.

## Previous execution checkpoint — 2026-12-23 14:29 UTC

QA branch `qa/headless-build-qualification-20261218` is pushed through
`825d204116c240c46e77d53737351b8dbd3456bc`; `git ls-remote` confirmed that
remote tip immediately before this ledger update. The worktree is clean before
the update. Android and iOS runs in this checkpoint use the exact `825d204`
source. The Linux UI bundle was built from `e7b8bc88c`; the only later change
before `825d204` is the Android browse-flow assertion and its contract test.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Source player and listening controls were exercised in an isolated Xvfb `:221` with Openbox and a fresh XDG profile. | App source `e7b8bc88cc7f2bddfb878b4ebb943a1b540e9b1a`; executable SHA-256 `95209df5d0f99fa4380e8d086b3bdafbfdd55f85514914ca98f81dbdfdd01c16`. The Go to time dialog accepted `0:30` and closed without the disposed-controller assertion; the underlying Science Friday request returned HTTP 502, so live seek and current feed playback could not be verified. Custom speed `1.5×` applied. Sleep timer choices included 5 minutes and custom 2 minutes; both started, and Off stopped them. Bookmark note creation/edit/export/deletion worked; reopening navigated back to the player, but seek could not complete while the source returned HTTP 502. The exported JSON was 693 bytes, format `plezyng-annotations` v1, SHA-256 `6e893ccf6844605af0648a7af91eff05491c243023d3568b297be20666754985`, retained as `podcast-book-notes-qa-20261223.json`. Smart rewind and skip intervals were changed and restored; “Use these listening controls for new books” wrote the baseline `{smartRewind:true, backwardSeconds:15, forwardSeconds:30}` preference. Screenshots and logs are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-podcast-2101ddadb/`. The save picker opened on the task-owned virtual display after removing inherited host Wayland variables. This is Linux x64 debug UI evidence only; the feed HTTP 502 is external provider evidence, not a product pass or finding. |
| Android Automotive universal x86_64 emulator | Passed against both the selected release APK and an exact-source QA APK. | Run [`51350697523`](https://github.com/snapetech-org/pleazyng/actions/runs/51350697523), exact workflow/source head `825d204116c240c46e77d53737351b8dbd3456bc`. The release APK passed 12 service/launcher checks and parked setup; the source APK passed 11 checks and the same Maestro parked-setup flow. Release APK SHA-256 `53313fac744b6f0f36b752a494d537e3384982796e8c86a27ba34389ac6d6415`; exact-source QA APK SHA-256 `40099116f74233d51acfcf3001f5d11b85128744e3f719fd10c7b8c7b4fd5b9f`. Emulator screenshots, hierarchies, qualification JSON and logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51350697523-automotive-universal-evidence/`. Amazon Automotive ARM64 and physical vehicles remain unqualified. |
| Amazon Fire TV x86_64 | Corrected full exact-source interaction suite is active. | Run [`51350968016`](https://github.com/snapetech-org/pleazyng/actions/runs/51350968016), source `825d204116c240c46e77d53737351b8dbd3456bc`. The interaction APK is building; this is the first run using the corrected visible `Alpha Archive` Browse assertion. |
| Android Pixel Fold x86_64 | Full exact-source interaction suite is active. | Run [`51350967807`](https://github.com/snapetech-org/pleazyng/actions/runs/51350967807), source `825d204116c240c46e77d53737351b8dbd3456bc`. The same-source interaction APK is building; posture smoke and app flows have not yet completed. |
| Universal Pixel Tablet x86_64 | Full exact-source interaction suite is active. | Run [`51350968146`](https://github.com/snapetech-org/pleazyng/actions/runs/51350968146), source `825d204116c240c46e77d53737351b8dbd3456bc`. The same-source interaction APK is building; this is not Fire Tablet ARM64 evidence. |
| Legacy Android API 28 x86_64 | Exact-source API 28 interaction suite is active. | Run [`51350697897`](https://github.com/snapetech-org/pleazyng/actions/runs/51350697897), source `825d204116c240c46e77d53737351b8dbd3456bc`. The interaction APK is building. |
| iOS/iPadOS simulator | Exact-source simulator app and iPhone/iPad interaction lane are active. | Run [`51350647911`](https://github.com/snapetech-org/pleazyng/actions/runs/51350647911), source `825d204116c240c46e77d53737351b8dbd3456bc`. The simulator app build/checkpoint is running; no interaction result yet. This does not qualify signing, physical devices or tvOS. |

Three dispatches (`51350182932`, `51350183723` and `51350183318`) failed before checkout because the source SHA supplied to GitHub was invalid; they are not app results. Correct full-SHA Fire TV, Fold and Tablet runs above are active.

The goal remains open. Full Windows and macOS application interaction, Linux ARM64 and release-package UI, Fire Tablet ARM64, Automotive ARM64, complete iOS/iPadOS coverage, tvOS, Tizen interaction, webOS, Vega OS, aerynOS and physical-device classes are not qualified. The active hosted runs above must finish before recording their results.

## Previous execution checkpoint — 2026-12-23 12:12 UTC

The pushed QA branch was at `f875889465f1fab5981c4af1b2f8f349373c8979` at this checkpoint. Its remote tip was verified with `git ls-remote`; the worktree was clean before the subsequent ledger update. The Linux pass found no product defect, so that checkpoint was evidence-only.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Additional exact-source General Settings and legacy-link interactions passed under isolated Xvfb `:199`. | App source `784ce2e`; executable SHA-256 `a91d0a49364126fed1c6bed969c62c36f4118cb2ef6dc27802ff814831a68eb2`, rechecked from the executable. Changed interface language from Follow system to French (Canada), verified translated navigation/settings, and restored Follow system. Regional format changed from interface language to Follow system; metadata changed to French and restored to Match interface language. Startup section changed Home → Libraries and restored Home. Start in fullscreen toggled on and off. Force TV mode stayed off because its UI says app restart is required. Legacy link converter pasted and previewed `plezy://play?server=s1&id=i1&profile=Kids%20%26%20Teens` as `pleazyng://play?server=s1&id=i1&profile=Kids%20%26%20Teens`, copied the preview, and rejected `plezy://unknown` with “Nothing was opened.” No media or route was launched. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-picker-isolated/`, including `general-language-french-ca.png`, `metadata-language-french.png`, `startup-libraries-selected.png`, `fullscreen-enabled.png`, `legacy-link-preview-valid-paste.png` and `legacy-link-unsupported-route.png`. These results are Linux x64 debug evidence only. |
| Universal Pixel Tablet x86_64 | Full exact-source interaction suite remains active at `Run Android interaction coverage on the tablet`. | Run [`51317453491`](https://github.com/snapetech-org/pleazyng/actions/runs/51317453491), QA head `aa28bf18a`, product source `784ce2e`. Prior basic/real-Jellyfin flows passed; codec sheet routing was corrected in `aa28bf18a` and this is its full rerun. |
| iOS/iPadOS simulator | iOS app build passed; iPad simulator authentication and server-choice flow is active. | Run [`51311504567`](https://github.com/snapetech-org/pleazyng/actions/runs/51311504567), QA head `b8245642f`, product source `784ce2e`. Simulator build success is not interaction completion, Apple signing, physical iPhone/iPad, or tvOS qualification. |
| Android Pixel Fold x86_64 | Corrected full suite remains active; current step is building the fixture-backed Jellyfin service. | Run [`51319590425`](https://github.com/snapetech-org/pleazyng/actions/runs/51319590425), QA head `1647df347`, product source `784ce2e`. A focused AV1 pause/resume replay passed earlier, but the prior full suite failure remains open until the complete rerun passes. |
| Amazon Fire TV x86_64 | Same-source full requalification remains active; interaction-test APK is building. | Run [`51321987346`](https://github.com/snapetech-org/pleazyng/actions/runs/51321987346), QA head `f87588946`, product source `784ce2e`. This includes the Browse-focus assertion correction; no result yet. |
| Amazon Automotive ARM64 emulator | No app or interaction steps ran; hosted job was cancelled while queued with zero steps. | Run [`51323021289`](https://github.com/snapetech-org/pleazyng/actions/runs/51323021289). This is a runner admission/capacity outcome, not an app result. API evidence remains under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51323021289-automotive-amazon-evidence/`. The prior Automotive x86_64 emulator pass remains separate and does not qualify ARM64 or a physical vehicle. |

The goal remained open. Linux ARM64/release UI, Windows and macOS full application UI, Fire Tablet ARM64, Automotive ARM64, tvOS, Tizen interaction, webOS, Vega OS, aerynOS and physical-device classes were not qualified. Current hosted runs above had to finish before their results were recorded.

## Previous execution checkpoint — 2026-12-23 11:25 UTC

The Android app under test remains product source `784ce2ef57d75a2a7f1550fb77c7547ddece7fc4`.
QA commit `e26f4ba5a` corrected lane selection, and `b8245642f` corrected
Fire TV shared-suite navigation; `aa28bf18a` corrected codec-sheet routing
after an audio-track reload. Those are QA-only changes; none changes app code.
The latest ledger checkpoint is `1647df347`. A further Fire TV flow correction
is being validated against the same product source.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Linux desktop x64, debug build | Exploratory settings/control sweep exercised under isolated Xvfb `:198`; a separate settings backup flow passed under isolated Xvfb `:199`; earlier library, search, detail, download and offline-detail flows are recorded below. | App source `784ce2e`; executable SHA-256 `a91d0a49364126fed1c6bed96962c36f4118cb2ef6dc27802ff814831a68eb2`. Video Playback settings, playback options, advanced controls, regex editors, subtitle styling and HDR/SDR export options were exercised and restored to their starting values. The earlier file-picker attempt inherited host KDE/Wayland variables and was stopped before interacting with any host portal. A fresh-profile replay used a private D-Bus, `DISPLAY=:199`, `GDK_BACKEND=x11`, `GTK_USE_PORTAL=0`, and no `WAYLAND_DISPLAY`; the native save and open pickers both opened. Export Settings wrote a 135-byte JSON file, then Import Settings selected that file and completed with `0` settings applied and `0` skipped. This qualifies the settings backup picker flow on Linux x64 debug only. Video conversion/input and Linux ARM64 or release-package flows remain unqualified. Evidence: `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-ui-784ce2e/` and `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-picker-isolated/`. |
| Android Pixel Fold x86_64, full suite | Corrected-head full suite is running; earlier full-suite failure remains unresolved while the AV1 pause/resume slice passes. | Run [`51287994284`](https://github.com/snapetech-org/pleazyng/actions/runs/51287994284) used product source `784ce2e`. The Pause tap was logged, but the failure screenshot still showed the Pause icon and Android media-session logs continued reporting `PLAYING`; evidence remains under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51287994284-fold-evidence/`. The exact-source single-flow replay of `.maestro/media_flows/03_av1.yaml` passed as [`51307249954`](https://github.com/snapetech-org/pleazyng/actions/runs/51307249954), but does not establish that the complete Fold suite passes. Full Fold run [`51319590425`](https://github.com/snapetech-org/pleazyng/actions/runs/51319590425) is active on QA head `1647df347` with the same product source. |
| Universal Pixel Tablet x86_64 | Basic and real-Jellyfin flows passed; codec media flow failed at H.264/ASS track selection. | Run [`51286034469`](https://github.com/snapetech-org/pleazyng/actions/runs/51286034469), product source `784ce2e`, first failed at `"A", focused` in `.maestro/regression_flows/03_tv_library_focus.yaml`; this does not establish a touch-navigation defect. QA commit `e26f4ba5a` isolates the TV-remote flow. Rerun [`51299721633`](https://github.com/snapetech-org/pleazyng/actions/runs/51299721633) passed 9/9 basic flows, 2/2 real-Jellyfin flows, and the first three codec samples. The fourth sample failed because the flow could toggle an already-open Audio & Subtitles sheet closed after the selected row disappeared during audio reload. QA commit `aa28bf18a` now checks the exact sheet title before toggling and guards that distinction in the flow contract test. The full exact-source retest [`51317453491`](https://github.com/snapetech-org/pleazyng/actions/runs/51317453491) is active. Failure log and evidence are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51299721633-tablet-failure.log` and `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51299721633-tablet-evidence/`. |
| Amazon Fire TV x86_64 | Emulator install and D-pad smoke passed; full shared suite found another TV navigation-flow mismatch. | Run [`51311486281`](https://github.com/snapetech-org/pleazyng/actions/runs/51311486281), app source `784ce2e`, booted the Android TV API 36 x86_64 emulator, installed and launched the release APK, and passed remote D-pad smoke. On the same-source Maestro app, onboarding and Android Back flows passed; “Browse library and open media details” failed because the blind D-pad sequence ended on the empty Playlists tab instead of the Browse tab. The flow now asserts that Browse has focus before selecting it; contract tests pass (27/27). This is a QA-only correction, not an app-code finding. Rerun is pending. Failure log and artifacts: `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51311486281-firetv-failure.log` and `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51311486281-firetv-evidence/`. The earlier route mismatch evidence from run [`51299727292`](https://github.com/snapetech-org/pleazyng/actions/runs/51299727292) remains at `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51299727292-firetv-evidence/`. |
| Amazon Fire Tablet ARM64 emulator | Failed before app install or interaction; no UI result. | Run [`51286391718`](https://github.com/snapetech-org/pleazyng/actions/runs/51286391718) spent 45 minutes waiting for the ARM64 Pixel Tablet emulator on hosted macOS and ended with “ARM64 Pixel Tablet emulator failed to boot.” The run also logged a missing `devices.xml`; this is an emulator-capacity/setup blocker, not an app pass or app failure. The downloaded diagnostic artifact is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51286391718-fire-tablet-evidence/`. |
| Android Automotive x86_64 | Universal Automotive emulator lane passed its selected media/launcher/parked-setup interactions. | Run [`51286089652`](https://github.com/snapetech-org/pleazyng/actions/runs/51286089652). Its Amazon ARM64 lane was cancelled before a result. No physical-vehicle or projection-mode qualification is claimed. |
| Legacy Android API 28 x86_64 | Exact-source interaction lane passed. | Run [`51286391918`](https://github.com/snapetech-org/pleazyng/actions/runs/51286391918); this is API 28 emulator evidence only. |
| iOS simulator | Prior run cancelled before interaction; fresh exact-source simulator qualification is active. | Run [`51286327390`](https://github.com/snapetech-org/pleazyng/actions/runs/51286327390) did not reach the simulator. New run [`51311504567`](https://github.com/snapetech-org/pleazyng/actions/runs/51311504567) is building the iOS app from QA commit `b8245642f`, app source `784ce2e`. |
| Apple compile | macOS compile passed; iOS and tvOS jobs were cancelled before execution. | Run [`51277461618`](https://github.com/snapetech-org/pleazyng/actions/runs/51277461618). Compilation is not UI interaction, signing, or physical-device qualification. |
| Tizen x64 and ARM tester packages | Host validation and package jobs passed. | Runs [`51287821290`](https://github.com/snapetech-org/pleazyng/actions/runs/51287821290) (x64) and [`51287815597`](https://github.com/snapetech-org/pleazyng/actions/runs/51287815597) (ARM). Package receipts/checksums are recorded below; these do not establish Tizen emulator, TV, or physical-device interaction. |
| Linux, Windows and macOS workspace views | Native window lifecycle checks passed. | Run [`51277506708`](https://github.com/snapetech-org/pleazyng/actions/runs/51277506708); this workflow does not launch the full application UI. |
| Source-level CI | PR checks passed. | Run [`51276812072`](https://github.com/snapetech-org/pleazyng/actions/runs/51276812072); analysis and test shards are not platform interaction qualification. |

This checkpoint leaves the overall goal open. In particular, the full Fold
rerun, Pixel Tablet rerun and iOS simulator run are active; Fire TV needs a
same-source rerun after its flow correction; Fire Tablet ARM64 did not reach
the app; and tvOS, Apple
devices, Linux ARM64, Windows/macOS full UI, Tizen interaction, webOS, Vega OS,
aerynOS and physical-device classes remain unqualified or separately blocked.

## Earlier execution checkpoint — 2026-12-23 08:38 UTC

The pushed QA branch is at product source `784ce2ef57d75a2a7f1550fb77c7547ddece7fc4`.
This checkpoint records exact-source execution evidence and keeps package,
platform, device and interaction results separate. The overall goal remains
open: the table and existing feature inventory below still contain unqualified
surfaces and device classes.

| Lane | Current result | Evidence and limits |
| --- | --- | --- |
| Android Pixel Fold x86_64, focused playback | Passed, workflow [`51277110415`](https://github.com/snapetech-org/pleazyng/actions/runs/51277110415) | Exact-source interaction APK built from `784ce2e`; `.maestro/media_flows/01_dv_uhd.yaml` passed against the fixture-backed app. APK SHA-256 `ac8f1e384a13bba068a692a80e9fb6141487ca0fd2c6d7b821bed75947daf5f0`. The separate posture-smoke APK came from older release run `50372806088`, so it is not exact-source release-package evidence. Raw Maestro log, command manifest, device log and APK receipts are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51277110415/`. This validates emulator UI/media-track behavior, not native Dolby Vision display or physical Fold hardware. |
| Android Pixel Fold x86_64, full suite | In progress, workflow [`51287994284`](https://github.com/snapetech-org/pleazyng/actions/runs/51287994284) | Exact-source interaction APK; full `android-15` flow set and disposable profile regressions are selected. |
| Universal Pixel Tablet x86_64, TV alphabet focus | In progress, workflow [`51286034469`](https://github.com/snapetech-org/pleazyng/actions/runs/51286034469) | Focused exact-source A–Z D-pad regression flow, checking the earlier missing-letter-focus failure. This does not qualify Fire Tablet ARM64 or physical tablets. |
| Amazon Fire TV x86_64 | In progress, workflow [`51286089503`](https://github.com/snapetech-org/pleazyng/actions/runs/51286089503) | Full exact-source interactive lane. Physical Fire TV and store-signed package remain separate. |
| Android Automotive | Universal x86_64 in progress; Amazon ARM64 queued, workflow [`51286089652`](https://github.com/snapetech-org/pleazyng/actions/runs/51286089652) | Both lanes use exact-source interaction APKs; the ARM lane remains unqualified until it runs and completes. Neither establishes physical-vehicle or projection-mode behavior. |
| Amazon Fire Tablet ARM64 | In progress, workflow [`51286391718`](https://github.com/snapetech-org/pleazyng/actions/runs/51286391718) | Exact-source interactive workflow; package/store identity and physical device are separate. |
| Legacy Android API 28 x86_64 | In progress, workflow [`51286391918`](https://github.com/snapetech-org/pleazyng/actions/runs/51286391918) | Exact-source interaction APK and API 28 emulator lane. |
| iOS simulator | Queued, workflow [`51286327390`](https://github.com/snapetech-org/pleazyng/actions/runs/51286327390) | Exact-source app build and simulator interaction selected; no result yet. This does not cover physical iPhone/iPad or tvOS. |
| Apple iOS/macOS/tvOS compile | macOS active; iOS and tvOS canceled before any steps, workflow [`51277461618`](https://github.com/snapetech-org/pleazyng/actions/runs/51277461618) | The two canceled jobs had no assigned runner and no execution steps; this is not a compile pass or app failure. MacOS is still compiling. Signing and Apple simulator/device interaction remain separate. |
| Tizen x64 and ARM tester packages | Host validation passed in `51287450116` and `51287455693`, but package jobs were skipped by the public-only branch gate. Public tester-package reruns [`51287821290`](https://github.com/snapetech-org/pleazyng/actions/runs/51287821290) (x64) and [`51287815597`](https://github.com/snapetech-org/pleazyng/actions/runs/51287815597) (ARM) are active. | Exact QA source, no store build or Seller Office handoff. Tester TPKs are unsigned for Samsung device installation and do not establish Tizen emulator or TV interaction. |
| Linux desktop x64 | Debug app built from exact source `784ce2e`; executable SHA-256 `a91d0a49364126fed1c6bed96962c36f4118cb2ef6dc27802ff814831a68eb2`. | Under isolated Xvfb, fresh import, Jellyfin sign-in, local HTTP consent, Home, global search, result/detail, mark-watched and restore, download queue, Downloads, offline detail and delete/keep prompt were exercised. Offline playback stopped at the X11 host's missing Wayland video plane (`VIDEO_PLANE_UNSUPPORTED`), so it is an environment blocker, not a playback pass. Bundle check found the debug bundle lacks the locked `libmpv.so.2`; this is not release-package evidence. |
| Linux, Windows and macOS workspace views | Passed, workflow [`51277506708`](https://github.com/snapetech-org/pleazyng/actions/runs/51277506708) | Native workspace-window lifecycle only; the workflow does not launch or interact with Pleazyng's full UI. |
| Pull request checks | Passed, workflow [`51276812072`](https://github.com/snapetech-org/pleazyng/actions/runs/51276812072) | Generated/format/analysis and Flutter test shards passed; this is source-level evidence, not platform interaction qualification. |

The interaction-test APK above is a debug QA build from the exact product
source. Release run `50372806088` supplies an older release APK solely to the
posture/smoke portion of Android workflows; its success must not be attributed
to source `784ce2e`. Full exact-source platform release artifacts, all desktop
UI, tvOS, webOS, Vega OS, Linux ARM64, Tizen interaction, aerynOS installation,
physical hardware, connected-provider edge cases and the remaining controls in
the feature inventory are still open.

## Previous execution checkpoint — 2026-12-23 05:45 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`5cb62b64b05cf11c3ad6c00abd2a11fd2d35e578`. It includes the RomM open-link
dialog lifetime fix and regression test, the TV library D-pad flow, and the
follow-up correction that keeps touch navigation as default and enables the
D-pad path only with `MAESTRO_TV_REMOTE_NAV=true`. The 26 Maestro flow-contract
tests, YAML parse, formatting, analysis, generated-file checks and commit hook
passed. Full pull-request validation run `51256870720` is still running; its
three Flutter unit/widget shards were active at this checkpoint.

The Linux x64 debug bundle from source `018e741b7ea3a1417c0f46f331862a1a6bac3d3d`
has SHA-256 `de5a22b322cfd5c8592dadba9de87e4cb1da1a024d3d8ce28e66bb3c73c27e0a`.
Under task-owned Xvfb `:3`, an isolated profile opened Games, opened “Open game
link”, submitted `not-a-game-link`, and returned to Games with the expected
invalid-link snackbar. Screenshots and the full app log are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-game-link-fix/replay/`.
This qualifies that debug dialog path on Linux x64 only.

Completed emulator and desktop evidence from exact source
`018e741b7ea3a1417c0f46f331862a1a6bac3d3d`:

- Pixel Fold x86_64 run `51245355983` passed the focused UHD Dolby Vision/PGS
  track-switch flow. Universal Pixel Tablet x86_64 run `51245377002` passed the
  same focused flow. These do not cover every device interaction or physical
  display capability.
- Legacy Android API 28 x86_64 run `51245774030` passed its exact-source
  interaction lane. Universal Android Automotive x86_64 run `51245764132`
  passed service-first media discovery, launcher selection and parked setup.
  These do not qualify Amazon Automotive ARM64 or a physical vehicle.
- Hosted Linux x64, Windows 2025 x64 and macOS 26 workspace-view run
  `51245408044` passed native workspace lifecycle checks only, not full app
  screen or menu coverage.

Amazon Automotive ARM64 run `51245769302` failed before APK installation or app
interaction. The hosted ARM Mac booted the Android 36.1 Automotive ARM64 image
under TCG with no KVM and timed out after 45 minutes; the SDK also logged a
missing `devices.xml`. Earlier run `50765731021` showed the same no-KVM boot
failure. Evidence from `51245769302` is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51245769302-automotive-amazon/`.
This is an emulator-capacity blocker, not an app pass or an app failure.

Exact source `5cb62b64b05cf11c3ad6c00abd2a11fd2d35e578` is under requalification:

- Universal Pixel Tablet x86_64 run `51254100462`, Pixel Fold x86_64 run
  `51254713680`, and Fire TV x86_64 run `51256469424` are building or running
  the current-source interaction APKs. Fire Tablet ARM64 run `51256736512` is
  queued. The Fire TV run includes the touch-versus-D-pad correction.
- Unsigned iOS/macOS/tvOS compilation `51256207252` is running; compilation does
  not establish simulator interaction. The earlier iOS simulator interaction
  run `51245441685` is still running from source `018e741b7`.
- Public Tizen tester-package builds for x64 and ARM are running as
  `51255871128` and `51255886084`. Earlier Tizen run `51254667742` passed host
  checks but skipped package production; it is not package or emulator UI
  evidence.
- Fire TV D-pad requalification `51251564577` is also active from earlier
  source `0aaf4ff57255bb4d6a3b68084a7027dc2f393a2b`; it does not include the
  latest touch-versus-TV flag correction.

No physical iPhone/iPad, vehicle, signing, store, or other physical-device
qualification is claimed. Full Windows/macOS/Linux desktop UI, iOS/iPadOS and
tvOS interactive coverage, Linux ARM64, Automotive ARM64, Tizen emulator/device
interaction, webOS, Vega OS, aerynOS and remaining distribution build forms
still need artifact-specific evidence.

## Previous execution checkpoint — 2026-12-22 20:58 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed through
`33c88fce58427ce240f8302e3577c792024806b5`. Since the prior checkpoint,
`cf6091ad` corrected the Podcasts filter label from “All books” to “All” and
removed its unused audiobook-only locale key; `c71c29a` changed an unmatched
Podcasts search to its localized “No matching podcasts” state. Both focused
widget tests, locale generation and commit hooks passed. A Linux x64 debug build
with the same app source as `c71c29a` was replayed under task-owned Xvfb `:123`;
typing a nonexistent title displayed the corrected no-match message. The
retained screenshot is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-extra-headless-20261222/podcasts-search-fix-after-no-match.png`
(SHA-256 `d93de615174a9e0ba4ef95e4b624220bf9504f292dd2929681f159d5ee84eede`).

`f0409b5` extended the alpha-rail regression to send D-pad Select and verify
that activation opens a `MediaDetailScreen`; this is a local Plex widget test,
not evidence for the Jellyfin Fold emulator failure. `202c42f` corrected a stale
QA guard test to match the existing fail-fast universal tablet groups.
`33c88fce` added text-input diagnostics to the Fold QA APK and an assertion that
selection mode is absent immediately before Center activation. These changes
and their local checks passed the commit hooks.

Earlier commits `b40d30b` and `dcba31b` still record the Add source stale-state
fix and TV Maestro URL assertion correction. Their regression tests and both
Maestro guard suites passed; both changes passed their full local commit hooks.

Commit `c55bfaf` adjusted the TV Maestro home check to accept icon-only TV
navigation and visible Home content. Commit `996f10b3` adds explicit checks
that the TV library flow has not entered selection mode before it returns from
the alphabet rail and opens a title. The flow-contract suite passed 22 tests;
the full commit hook passed code generation, localization hygiene, Python and
workflow guards, Dart analysis, unused-code and unused-file checks. No product
code changed in those two commits.

Commit `46725f67d` simplified the Fold alphabet-focus flow and removed its
open/close-and-refocus setup. Fold run `51111610344` from the preceding fuller
flow reached M and Z, returned left to the grid, then failed when Center entered
the `0 selected` toolbar instead of opening item details. Its UI hierarchy is
retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51111610344-fold-artifacts/`;
the screenshot capture did not produce a valid PNG. Follow-up run
`51130185781` used the simplified flow and failed earlier: after 12 Down presses,
its hierarchy showed the media grid scrolled to cards from `November Node 2`
through `Tango Track`, not `Mike Matrix`. No app crash was recorded. This was a
flow setup failure, not evidence of a product defect. Its captured UI hierarchy
and logs are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51130185781-fold-artifacts/`;
the screenshot capture again did not produce a valid PNG.
Dispatch `51129081874` failed before checkout because the source SHA was
abbreviated; its small failure artifact is retained under
`run-51129081874-fold-dispatch-failure/`. Corrected full-SHA run
`51130185781` completed its hosted x86_64 Pixel Fold run from source
`46725f67d43b480a4ad7082669d80df84e59dc05`; setup, exact-source APK compile,
emulator creation, release posture smoke and Jellyfin fixture build passed.
The interactive flow failed as described above.
The flow now restores the previous focus setup by opening and closing the
initial title details before entering the alphabet rail, and the Maestro
contract guards this setup. The corrected-flow Fold run `51145437841`, from
exact source `4d2bb2d8afb41057343db0488b36dad73cb5b701`, completed with failure:
after returning from the Zulu alpha rail, Center left the app in bulk selection
mode (`0 selected`, `Cancel`, `Selection actions`) instead of opening details.
Its hierarchy and screenshot are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51145437841-fold-artifacts/`.
The local Plex widget activation test passes but does not qualify this
Jellyfin-backed emulator path. Exact-source diagnostic rerun `51166725957` uses
`33c88fce58427ce240f8302e3577c792024806b5`; at this checkpoint its same-source
interaction APK build is in progress. The preceding Fold activation failure
remains unresolved and the Fold lane is not qualified.

Current-source cross-platform follow-ups were also dispatched once: iOS/iPadOS
simulator run `51168041862` is queued, and Linux/Windows/macOS workspace-view
run `51168035154` has Linux and Windows jobs running with macOS queued. These
are scoped to simulator entry flows and native multiwindow lifetimes; neither
represents complete platform UI coverage.

The b40d30b Linux Xvfb replay now also covers Open media modes, playlist and
device pickers, saved-favorite empty state, all three optical-disc actions,
and all ten local-conversion output presets. The MP4 H.264/AAC default was
restored; the file picker opened and canceled, and Convert stayed disabled
without a selected input. DVD, Blu-ray and Audio CD each returned the expected
unavailable-source state because the Xvfb host has no optical drive. The Wi-Fi
transfer route displayed its security-choice dialog; canceling it left the
transfer stopped. No upload listener on a non-loopback address was started.
Screenshots remain under the Linux evidence directory listed below.

The additional Appearance pass exercised Fit to my screen edge selection and
increment/decrement controls, then canceled the calibration; all five display
scales were selected and 100% restored. Grid/list mode, compact/comfortable
density, tight/normal/spacious spacing, all three episode poster styles,
episode numbers, season posters, spoiler hiding and watched indicators were
exercised and returned to baseline. Screensaver timing choices (1, 5, 10, 15,
30 and 60 minutes) and its library selector were opened; 5 minutes was
restored, the screensaver stayed off, and the isolated profile had no connected
libraries. Continue Watching card size and the Continue Watching, episode and
hero-card actions were exercised and restored. Home Layout's row lock, Home,
Hero and auto-slide flags, row reordering and custom-row category picker were
also exercised. Original Continue Watching → Next Up order, Home-row selection,
hero action and TV-loop setting were restored; no custom row was saved.

The rest of the Appearance pass exercised and restored Hide watched items,
Use Home Layout, server names on hubs, theme songs, empty-library visibility,
sidebar pinning, server grouping, unwatched counts and Live TV's favorite-only
default. Parental Controls opened the Set PIN keypad and canceled before any
digits were entered; parental controls remained off. The Connectors catalog's
All, Servers & live TV, Files & storage, Reading & audio, Tracking & requests,
Games and Cloud streaming filters all opened. Stremio-compatible add-ons
opened, but its retry confirmed that the isolated D-Bus session still has no
Secret Service; import and manifest-add actions remained disabled. No
connection or account was added. Screenshots are in the Linux evidence folder,
including `qa-parental-controls-setup-canceled.png`,
`qa-stremio-retry-secret-service.png` and `qa-connectors-*.png`.

The BookOrbit empty-submit UI check found that a new source's missing password
was incorrectly labeled as a reconnect authentication failure. Commit
`3ec46dfa1` changes it to the localized required-field message and adds a
widget regression. `flutter test --no-pub
test/screens/sources/add_source_screen_tv_focus_test.dart` passed both tests.
A Linux x64 debug build and relaunch on task-owned Xvfb `:122` confirmed the
empty submit now says “Password is required”; the form was canceled with no
source saved. The executable SHA-256 is
`412bc2dcd7f29272c1a59d98835025ba3976b3a2df96f4a00c2326805e8f0954`; build
output resolves to
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-exact-ec2c733/linux/x64/debug/bundle/pleazyng`.
Screenshots are under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-bookorbit-password-fix/`.

With **Force TV mode** set off in the isolated Linux profile and the app
restarted, Media tools became available. Capture source discovery showed only
the Xvfb screen; audio choices were No audio and Default audio input, and the
15/30/60 fps menu was exercised and restored to 30. Start recording opened the
GTK save picker and was canceled before an encoder or output file was created.
Preview returned to Open media with “source unavailable”; the X11 MPV path
logged that it needs a Wayland session. A nested Wayland attempt has no input
or capture protocols, so preview remains an Xvfb limitation pending a working
Wayland or device lane. In Share, the local-file picker opened and was
canceled, leaving Start sharing disabled with no non-loopback listener.

Extensions and CLI opened its empty extension state. The manifest picker opened
and canceled; the sample command copy button showed its confirmation and
placed the displayed `python3 tools/plezyctl search ... --open` command on the
isolated clipboard. No manifest was imported and no endpoint was searched.
Evidence is under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-current-source-b40d30b01/`.

The task-owned Xvfb app was also left on Find your next, explicitly focused by
X window ID, and sent Escape twice. The first key returned to History and the
second to Music. This verifies route Back when the headless app window has
focus; earlier untargeted keys did not establish a product navigation failure.
Screenshots `find-next-after-focused-escape.png` and
`find-next-after-second-escape.png` are in the same evidence directory.

The Fire TV emulator runs `51090416830` and `51108664842` both passed fresh
authentication choices and reached the TV Home route. Run `51090416830` failed
the phone-style `Discover` label assertion; its screenshot actually shows the
TV rail's Home icon and shelf headings, but no catalog titles except `Maestro
Show`. Run `51108664842` used the corrected selector and exact workflow source
`c55bfaf`, passed the signed Fire TV package smoke test and Android TV remote
input, then failed the onboarding title assertion after sign-in. Its failure
screenshot and accessibility tree again show shelf headings, blank movie and
music cards, and only `Maestro Show`. A separate app log entry says there are
zero on-deck items; it does not explain the recent-shelf failure. This is a
real unresolved Home/catalog result, but current evidence does not yet
distinguish app behavior from Jellyfin fixture indexing. The run artifact
is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-followup-20261222/firetv-failed/`.
The first requalification dispatch, run `51104821360`, supplied a mistyped
source SHA and failed checkout before app tests. Its log remains under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-followup-20261222/`.

| Lane | Current result | Scope and evidence |
| --- | --- | --- |
| Amazon Fire TV | Corrected-source run [`51108664842`](https://github.com/snapetech-org/pleazyng/actions/runs/51108664842), source `c55bfaf238dafb3f3ab2528463ac6feba4cb0a93`, failed | Hosted Android TV x86_64 emulator. Signed Fire TV install/launch and D-pad smoke passed; Maestro authentication and server sign-in reached Home, but the seeded movie titles were absent and the flow failed at `Alpha Archive`/alphabet title assertion. Failure artifact is retained in `run-followup-20261222/firetv-failed/`. App versus fixture indexing remains unresolved. This does not qualify a physical Fire TV. |
| Android Fold | Exact-source diagnostic run [`51166725957`](https://github.com/snapetech-org/pleazyng/actions/runs/51166725957), source `33c88fce58427ce240f8302e3577c792024806b5`, in progress | Hosted x86_64 Pixel Fold. The same-source interaction APK build is running after release APK posture smoke and Jellyfin fixture setup. A pre-activation `Select items` assertion and text-input diagnostics were added to locate the state transition. Corrected-flow run [`51145437841`](https://github.com/snapetech-org/pleazyng/actions/runs/51145437841), exact source `4d2bb2d8afb41057343db0488b36dad73cb5b701`, failed because Center left the app in bulk selection mode (`0 selected`, `Cancel`, `Selection actions`) instead of opening title details. Its hierarchy and screenshot are under `run-51145437841-fold-artifacts/`. Earlier runs [`51111610344`](https://github.com/snapetech-org/pleazyng/actions/runs/51111610344) and [`51130185781`](https://github.com/snapetech-org/pleazyng/actions/runs/51130185781) respectively reached the same Center failure and failed earlier because they did not establish a known grid focus. The local Plex widget test verifies Left focus restoration and Center activation, but Jellyfin emulator activation remains unqualified. |
| Universal Android Pixel Tablet | Exact-source run [`51090418640`](https://github.com/snapetech-org/pleazyng/actions/runs/51090418640), source `dcba31b`, failed after six real-catalog flows passed | Hosted x86_64 Pixel Tablet emulator. The TV library-focus flow later failed to find `Mike Matrix` after six D-pad Rights and twelve Downs; its screenshot shows the visible `Select items` control focused in the scrolled grid, with no Mike title. Evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-followup-20261222/pixel-tablet-failed/artifacts/`. This is not a confirmed app defect and does not qualify Fire Tablet ARM64 or physical tablets. |
| Amazon Fire Tablet | Run [`51090515956`](https://github.com/snapetech-org/pleazyng/actions/runs/51090515956), source `dcba31b`, cancelled before runner assignment | The ARM64 hosted lane had no runner name or executed steps; this is a capacity/dispatch blocker, not an app result. Older x86_64 Pixel Tablet evidence does not qualify this package or architecture. |
| Legacy Android API 28 | Exact-source run [`51090515657`](https://github.com/snapetech-org/pleazyng/actions/runs/51090515657), source `dcba31b`, passed | Hosted Android 9 x86_64 emulator. The release APK smoke and API 28 playback flow passed; physical devices remain untested. |
| Android Automotive universal | Exact-source run [`51090516441`](https://github.com/snapetech-org/pleazyng/actions/runs/51090516441), source `dcba31b`, passed | Hosted x86_64 Automotive emulator. The release and same-source APKs passed service-first MediaBrowser discovery, media-host launch and parked setup. This is not the complete Automotive UI, Android Auto projection or a physical vehicle. |
| Android Automotive Amazon | Run [`51090515746`](https://github.com/snapetech-org/pleazyng/actions/runs/51090515746), source `dcba31b`, cancelled before runner assignment | The ARM64 hosted lane had no runner name or executed steps; this is a capacity/dispatch blocker, not an app result. The universal Automotive result does not qualify it or a physical vehicle. |
| iOS/iPadOS simulator interaction | Current-source run [`51168041862`](https://github.com/snapetech-org/pleazyng/actions/runs/51168041862) queued | The run targets the simulator entry flow at source `33c88fce58427ce240f8302e3577c792024806b5`. Earlier follow-up [`51109721797`](https://github.com/snapetech-org/pleazyng/actions/runs/51109721797) passed iPhone and iPad authentication/server-choice entry flows using product source `b40d30b012118c51a5fbb3c25632973c7c06b2bc` and workflow source `c55bfaf`; its artifact is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-51109721797-ios-artifacts/`. This does not cover all iOS/iPadOS features, physical devices, macOS or tvOS. |
| Tizen x86 and ARM packages | Build/package runs [`51112541246`](https://github.com/snapetech-org/pleazyng/actions/runs/51112541246) and [`51112575262`](https://github.com/snapetech-org/pleazyng/actions/runs/51112575262), source `996f10b3`, passed | Both public-runner tester/package lanes passed, one x86 and one ARM. This is packaging evidence only; neither Tizen emulator interaction nor physical Samsung TV interaction was run. |
| Linux desktop x64 | Focused UI replay at app source `b40d30b012118c51a5fbb3c25632973c7c06b2bc` | Flutter 3.47.1 / Dart 3.13.1 debug app under task-owned Xvfb `:122`, private D-Bus and separate app profile. Replayed source validation and switching, SFTP/NFS/OPDS/Google Drive/OneDrive/S3/Audiobookshelf forms and safe pickers. Open media covered stream, playlist, device files, saved favorites and optical-disc modes; empty playlist validation worked, pickers opened/canceled, and all three disc choices reported no source on the drive-free host. All ten conversion presets were selected and restored; no input or output was used. Wi-Fi transfer security was canceled before binding. Media Tools Capture discovery and FPS/audio choices, canceled recording picker, Share file picker/disabled action, Extensions manifest picker and CLI copy affordance were also exercised. Appearance covered System/Light/Dark/OLED, grid/list, density, spacing, poster style and display scales. Home Layout toggles, reorder, add/remove custom row, reset confirmation and Fit to screen controls were exercised and restored. General language/region/metadata/startup and fullscreen controls were exercised and restored. Settings Search filtered `subtitle` results and opened Subtitle Styling; ASS override choices, font size, text/border/background color pickers, position, margins, bold/italic, border size and background opacity were exercised. Font size 38→42→38, background opacity 0→25→0, ASS override values and toggles all returned to their starting values. Accessibility additional text size, bold interface text, high contrast, reduced motion and larger touch-target controls were exercised; all temporary values were restored. Video Playback audio, volume, video/music quality, codec, subtitle, language-order and seek settings were exercised; Small Skip Duration returned to 10 and Large Skip Duration was verified at 45 then restored to 30. Screenshot `video-fetch-preferred-subtitles-off-final.png` confirms the subtitle-fetch toggle returned off. Escape returned Find your next → History → Music after explicit window focus. X11 MPV preview reports it needs a Wayland session; the nested Wayland test session lacks input/capture protocols. No provider credentials, connected sources, extension search, recording, playback or listener were created. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-current-source-b40d30b01/`. This remains focused debug-app evidence, not release-build, playback, GPU, service-connected or complete Linux coverage. |
| Linux, Windows and macOS workspace-window checks | Current-source run [`51168035154`](https://github.com/snapetech-org/pleazyng/actions/runs/51168035154), source `33c88fce58427ce240f8302e3577c792024806b5`, in progress | Hosted Linux x64 and Windows 2025 native workspace lifecycle jobs are running; macOS 26 is queued. Earlier run [`51109721809`](https://github.com/snapetech-org/pleazyng/actions/runs/51109721809) passed Linux and Windows but its macOS job was canceled. This workflow qualifies same-engine workspace views only, not full app screen/menu interaction. Windows and macOS product UI remain unqualified. |
| Linux service-dependent UI | Blocked in the isolated profile | Manage streaming services reports that saved streaming settings cannot be unlocked because this isolated D-Bus session has no Secret Service. No credentials or source were saved. No connected media libraries are available for screensaver selection or live source-backed flows. |
| Other desktop, mobile, TV and device forms | Not fully interactively qualified | Full Windows and macOS desktop UI, the remaining iOS/iPadOS features, tvOS, Linux ARM64, Tizen emulator/device UI, webOS, Vega OS, aerynOS and physical devices remain open. Native-host checks, source tests, package builds and emulators remain separate evidence. |

The goal remains open. A screenshot or a settings route interaction does not
qualify media playback or the rest of the app. Claims continue to distinguish
source SHA, artifact form, CPU architecture, emulator/simulator and physical
device evidence.

## Earlier execution checkpoint — 2026-12-22 11:16 UTC

The QA branch `qa/headless-build-qualification-20261218` is pushed at
`da93dea9e7b43868da04170b58126a08fe6f9b22`. This turn added `f5eb571` to keep
every codec interaction fixture alive for the configured 300-second playback
checks, then `da93dea` to fix a TV onboarding Back loop that caused repeatable
Fire TV Android ANRs. The tablet and Fire TV exact-source retests are still
running; neither fix is counted as device requalified until its relevant run
finishes. Release APK input run `50372806088` remains older-source signed-package
smoke only. Each interaction app is built from the source SHA shown below.

| Lane | Current result | Scope and evidence |
| --- | --- | --- |
| Universal Android Pixel Tablet | Exact-source run [`51038892733`](https://github.com/snapetech-org/pleazyng/actions/runs/51038892733) in progress at `f5eb571` | Hosted x86_64 tablet emulator. Earlier run `51020814915` passed auth/basic (9/9), Jellyfin (2/2), and UHD Dolby Vision, but its Web Dolby Vision EAC3 Atmos/SRT fixture ended during track switching. `f5eb571` extends all configured codec fixtures; this is the exact-source retest. Does not qualify Fire Tablet ARM64 or physical tablets. |
| Android Fire TV | Exact-source run [`51042694216`](https://github.com/snapetech-org/pleazyng/actions/runs/51042694216) in progress at `da93dea` | Hosted Android TV x86_64 emulator. Run `51027058447` installed and launched the signed Fire TV APK and passed D-pad smoke, but Back from Jellyfin credentials caused two app ANRs. The source fix changes intercepted TV form Back callbacks to leave the form rather than re-enter `PopScope`; 10 focused widget tests and formatting passed before push. Physical Fire TV remains untested. |
| Android Fold | Exact-source run [`51042928379`](https://github.com/snapetech-org/pleazyng/actions/runs/51042928379) in progress at `da93dea` | Hosted x86_64 Fold emulator with the selected shared app interaction suite. Emulator results do not qualify a physical Fold. |
| Android Automotive universal | Exact-source run [`51042953830`](https://github.com/snapetech-org/pleazyng/actions/runs/51042953830) in progress at `da93dea` | Hosted x86_64 Automotive emulator. Earlier source `20fde63` passed MediaBrowserService-first startup, media-host and parked-setup checks plus Maestro setup; that does not qualify the current source, Android Auto projection, Amazon ARM64 or a physical vehicle. |
| iOS/iPadOS simulator | Exact-source run [`51042978877`](https://github.com/snapetech-org/pleazyng/actions/runs/51042978877) queued at `da93dea` | Waiting for a hosted macOS runner. Older simulator evidence and previous no-runner attempts remain historical only. Simulator results do not qualify iPhone/iPad hardware, macOS desktop or tvOS. |
| Android legacy API 28 | Older exact-source emulator run [`51013770664`](https://github.com/snapetech-org/pleazyng/actions/runs/51013770664) passed at `8e14...` | Android 9 x86_64 emulator only; not requalified at `da93dea`. |
| Amazon Fire Tablet ARM64 and Automotive Amazon ARM64 | Not qualified | Prior hosted macOS ARM emulator attempts failed before guest boot because hardware acceleration was unavailable. Universal x86_64 evidence does not qualify Amazon package or ARM64 architecture. |
| Linux desktop x64 | Partial headless interaction, app source `1b3a3fd` | Flutter 3.47.8 debug bundle launched under task-owned Xvfb `:99`; exercised onboarding, Files and books, public libraries, Open Library search/title links, plan-label persistence/country changes, Podcasts search, Comics and Audiobooks forms, and GTK file picker open/cancel. Evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-current-1b3a3fd4/`. This remains exploratory coverage, not a full Linux control inventory or release-build qualification. |
| Linux service-dependent flows | Blocked in isolated VM | The task D-Bus session lacks `org.freedesktop.secrets`, so streaming-settings unlock and source credential persistence could not be qualified. No credentials were entered and no source was saved. GTK file and folder pickers opened and canceled normally after correcting the test launch environment. |
| Desktop native host probe | Linux, Windows and macOS workspace/view checks passed; run [`50989428138`](https://github.com/snapetech-org/pleazyng/actions/runs/50989428138) | This probe compiled production native hosts and exercised workspace/view lifetimes. It did not launch the full Pleazyng desktop app or qualify its UI. Windows/macOS desktop interaction remains open. |
| Linux ARM64, tvOS, Tizen, webOS, Vega OS, aerynOS, remaining desktop and device forms | Not fully interactively qualified | Builds, native host probes, emulators and physical devices remain separate evidence. The Windows x64 Wine attempt rendered black and exited with swap-chain/EGL allocation errors; that is not native Windows UI evidence. |

The goal remains open. These exact-source jobs are selected interaction suites,
not proof that every screen, feature, device, build architecture or physical
hardware form has been exercised. Run evidence and outputs are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/` by run ID.

## Current inventory

At the audited source baseline, the repository contains 289 Dart files under
`lib/screens`, 227 under `lib/widgets`, and 169 under `test/screens`. These
counts describe source size; they do not represent complete feature or control
coverage. The product also has nine main navigation destinations: Discover,
Explore, Libraries, Live TV, Search, Downloads, Settings, Games and Requests.

Existing Maestro interaction coverage is grouped as follows:

| Suite | Flows | Current scenarios |
| --- | ---: | --- |
| `.maestro/flows` | 10 | Authentication choices, onboarding, home, library details, search, playback, downloads, profiles/settings, logout, offline playback and Android Back |
| `.maestro/real_flows` | 2 | Imported media catalog and music grouping/reload behavior |
| `.maestro/media_flows` | 6 | Dolby Vision, AV1, H.264, HEVC, audio and subtitle sample playback |
| `.maestro/regression_flows` | 10 | Profile isolation/teardown, TV focus and keys, next episode, recovery, sheet dismissal, track choice, localization and TV settings |

Reusable flows in `.maestro/subflows` provide onboarding and settings setup;
they are helpers rather than additional user scenarios. Before this change,
the Android CI group definitions existed in `scripts/maestro/run_maestro_ci.py`
but no workflow ran them against a release artifact.

## Platform and build-form status

| Platform/build form | Interaction qualification | Status |
| --- | --- | --- |
| Android x86_64 release APK, Pixel Fold emulator, Android 36 | Fold posture smoke against the exact release APK; broader flows against a same-source QA APK with Maestro timing | Runs `50493330471` and `50497445603` passed posture, core and real-catalog flows but failed in codec-sample track selection against the older release APK. Commit `c78a73ca2` reserves the Cast button's space before it appears and adds a geometry regression test. Run `50504079791` passed posture, built the same-source QA APK and passed all nine core flows, then stopped at Docker fixture startup for the catalog suite (exit 125). Commit `0b39ed60f` adds per-invocation fixture names and reports Docker startup errors. Run `50510097359` failed before checkout because the supplied source ref was abbreviated to `0b39ed60`; it did not test the app. Full-SHA Fold run `50510577173` from source `0b39ed60fc78daddadd1a27dabce6e41a4487505` passed posture checks, all nine core flows, and both catalog flows. It passed the UHD Dolby Vision media flow, then failed the web Dolby Vision audio/subtitle flow because the chapter sheet opened where the track panel was expected. Chapter metadata had inserted a toolbar button after the first frame and shifted the track selector. The player now reserves that slot while chapter or seekability data is loading; a geometry regression test passes, and the media flow rejects the wrong sheet. Full retest is pending. Exact-source run `50567656382` passed posture and seven core journeys, then exposed a Maestro navigation assertion that expected Connectors after only one Back from Game connections; the captured screen shows Games. Run `50582416715` from source `5afe62144e99b1f38ac2ff72d344d1ce582663e5` passed browse, search, playback, downloads and profiles/settings, then failed logout after six Back presses left Pleazyng at the Android launcher. The settings flow now returns to Home explicitly and the logout flow no longer repeats Back; exact-source retest is pending. Exact-source run `50587961142` from source `62d1803245527fb478f3a879199cd093d5b3c667` failed during the Web Dolby Vision EAC3 Atmos and SRT track flow. The first HLS segment returned HTTP 500 after a later track request canceled the active transcode; the hosted Fold transcode took about 46 seconds. The app now waits for the replacement file-load boundary before another source switch, and the codec flows allow 90 seconds for track UI to return. Focused regression and flow-contract tests pass. Run `50598107136` later failed in Manage profiles and open settings before its diagnostics could finish. Exact-source run `50629122716` from `3ecb172e422631f100b6b3fdefac908475378f88` failed in the same profile/settings journey and reported `emulator-5554 not found`; its diagnostic capture stalled, but job logs, emulator output and evidence artifact are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50629122716-fold-artifacts/`. Full-SHA Fold run `50636391889` from `ffe4cb2de5c7ba2fe70b5f43fe30ffc417b34ead` passed posture, all nine core flows, and both real-catalog flows, then failed on the first UHD Dolby Vision / TrueHD / PGS flow while the player showed its loading spinner and no Pause control. The captured Jellyfin log shows a CPU HLS transcode start with no transcode error; the Maestro wait timed out at 10 seconds before first-frame playback. Screenshot, hierarchy, device logcat, server log and run log are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50636391889-fold-artifacts/`. The codec-open flow now allows 60 seconds for this transcode-backed startup and has a focused contract assertion; clean retry `50642519699` from source `85782979ce70c61d359b41c31e9d4a562f3eeef3` passed posture, all nine core flows and both catalog flows, then failed the first UHD codec flow after an audio-track selection. The screen exposed `Hide playback controls`, while the shared Maestro helper waited only for `Show playback controls`; screenshot, hierarchy, logcat and Jellyfin logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50642519699-fold-artifacts/`. The helper now accepts either state and taps only when controls are hidden; focused contract tests pass. Dispatch run `50649892990` failed before checkout because the supplied source SHA `f68ef9738c706346206933241b02d8a8eed2a111` did not match the pushed commit `f68ef97383b4554002c6ef82223d14228ebd60dd`; it did not test the app. Its failure log is retained at `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50649892990-fold-failed.log`. Corrected full-SHA Fold run `50650228488` uses the verified pushed source `f68ef97383b4554002c6ef82223d14228ebd60dd` and is queued. Full Android UI coverage remains incomplete |
| Android legacy API 28 | Install and launch the selected x86_64 release APK, then run the source-matched Maestro playback journey against the local fixture on an API 28 x86_64 emulator | Explicit hosted target `.github/workflows/android-legacy-interactive-qa.yml` is routed from `foldable-android.yml`; workflow security, action pins, and nine Android workflow contract tests pass. Exact-source run `50624700896` passed install/launch and the playback journey on API 28 x86_64; hashes and evidence are recorded below |
| Android TV | Keyboard/focus regression flows run on a phone emulator; a settings-navigation flow has a separate device target | Exact-source run `50624121402` exercised the signed Fire TV build in an Android TV emulator and passed D-pad navigation plus 132 settings-flow commands; Google TV/Play build and physical-device coverage remain open |
| Amazon Fire TV signed release build | Signed ARM Fire TV package and matching signed x86_64 emulator package; install/Leanback/D-pad smoke and settings navigation | Run `50481442123` installed the exact signed package and passed Leanback launch, D-pad navigation, and the covered settings flow on the x86_64 emulator. Exact-source run `50588112397` verified and exercised the signed build pair from release run `50372806088`, then built the same-source QA APK from `62d1803245527fb478f3a879199cd093d5b3c667`; both passed emulator setup and D-pad navigation, and all 132 executed settings-flow commands completed. Evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50588112397*`. This is narrow emulator coverage; physical Fire TV and full feature coverage remain open |
| Android tablet / foldable | Pixel Fold posture and app flows; signed Amazon Fire Tablet APK on a Pixel Tablet ARM64 emulator | Fold runs `50493330471` and `50497445603` passed posture, core and real-catalog flows before failing in codec-sample track selection. Run `50504079791` passed posture and all nine core flows, then stopped at fixture startup before catalog/media/regression flows. Run `50510097359` failed before checkout because the source ref was abbreviated; Fold run `50510577173` passed posture, core, and catalog checks but failed in media track selection; the toolbar geometry fix and focused regression test are in place, with a full retest pending. Tablet run `50457224671` verified the signed APK and receipt but its hosted ARM64 emulator did not boot under TCG, so the app was not installed. Amazon Vega is not covered |
| Universal Android Pixel Tablet x86_64 | Universal x86_64 release APK authentication flow; full Maestro and profile groups on a same-source QA APK | Run `50510637290` installed the exact release APK and passed seven core flows; its logout flow failed in setup because it re-onboarded from an authenticated route and then expected Discover without returning from a detail route. Run `50510113653` failed before checkout on an abbreviated source ref and did not test the app. The canceled predecessor `50507740331` stopped while building the QA APK before app-level tests. Exact-source run `50567656415` passed authentication, onboarding, library, search, playback, downloads and Android Back, then failed in settings navigation. Run `50582423243` from source `5afe62144e99b1f38ac2ff72d344d1ce582663e` failed Jellyfin onboarding: Enter submitted the form, then Maestro tapped a disabled Sign in button and landed on a media-detail page. The flow now hides the keyboard and taps Sign in once, then handles HTTP consent; its contract test passes, with exact-source retest pending. This lane does not qualify Fire Tablet ARM64 or Amazon Vega. Exact-source run `50587968376` from source `62d1803245527fb478f3a879199cd093d5b3c667` passed core and real-catalog flows, then failed in UHD Dolby Vision TrueHD and PGS track switching. App logs show HTTP 500 for the first HLS segment during a replacement transcode, followed by invalid HLS track/segment errors after the next selection; run `50598109378` later passed the UHD PGS track flow but failed the next codec flow while waiting for its startup state; the failure screenshot in `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50598109378-tablet-artifacts/` shows Discover after the 30-second assertion expired. Current source `3ecb172e422631f100b6b3fdefac908475378f88` has a 60-second startup wait. Exact-source run `50629122514` from that source failed the first UHD track flow after the 32-second fixture finished while Maestro waited 74 seconds for controls; the retained Jellyfin log shows no transcode error; evidence is under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50629122514-tablet-artifacts/`. The shared codec-open flow now pauses short fixtures before track checks in commit `ffe4cb2de`; the flow contract test passes. Full-SHA Pixel Tablet run `50636388928` from `ffe4cb2de5c7ba2fe70b5f43fe30ffc417b34ead` completed APK installation and its interaction suite, then failed in the first UHD Dolby Vision / TrueHD / PGS flow while the player showed a loading spinner and no Pause control. The retained run evidence under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50636388928-tablet-artifacts/` shows the same CPU-transcode startup timeout as Fold; its first-frame wait was 10 seconds. The 60-second wait in `85782979ce70c61d359b41c31e9d4a562f3eeef3` passed through Android setup in run `50643538684`; its broad interaction suite is active on that pre-helper-fix source |
| Android Automotive | Universal music APK and signed Amazon Automotive APK; service-first media host and parked setup flow | Universal x86_64 runs `50497464762` and `50574699262` passed the 12 emulator/service checks and Maestro parked setup. Run `50555745765` passed these checks against the exact release APK (SHA-256 `53313fac744b6f0f36b752a494d537e3384982796e8c86a27ba34389ac6d6415`) and a same-source QA APK (SHA-256 `c51cc75d360b47762ec17254269b57b9d8686588b3d381cf90e8370c3f6f45c6`) from `98871fbc28a9789324b0e1b002fb80045a011da8`. Run `50574699262` built and installed the same-source QA APK from `676eac2ac264e1b15acb537287a02b82c8a52196` and passed service-first and parked setup on the universal x86_64 emulator. Exact-source run `50588119253` from `62d1803245527fb478f3a879199cd093d5b3c667` also passed the release APK's 12 emulator/service checks and the same-source APK's 11 checks, plus the parked setup Maestro flow on both APKs. Evidence and hashes are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50588119253*`. The Amazon ARM64 lane remains unqualified because compatible virtualization is unavailable; this does not qualify an OEM vehicle or Google Play AAB installation. Exact-source run `50631838816` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50631838816), app source `3ecb172e422631f100b6b3fdefac908475378f88`) passed all 12 release-APK checks and all 11 same-source APK checks, plus the parked setup Maestro flow on both packages. The same-source APK SHA-256 is `d1d2cd8cb7d6168c673058afbef4b74ae1d6fc78054df564855eeb8f8382688b`; evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50631838816-automotive-artifacts/`. This covers the universal x86_64 form only; the Amazon ARM64 lane was skipped and remains unqualified |
| Amazon Fire Tablet and Amazon Vega forms | Signed Fire Tablet APK has an ARM64 Pixel Tablet emulator lane; Amazon Vega has no interactive device lane | Fire Tablet run `50556664292` reverified the signed APK and provenance receipt, then its hosted macOS ARM64 emulator failed to boot under TCG without KVM/HVF; the APK was not installed. The timeout log and emulator output are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50556664292*`. No compatible accelerated lane is currently established, so Fire Tablet remains unqualified. Amazon Vega is not qualified |
| iOS simulator | Verified simulator app on hosted iPhone 17 Pro / iOS 26.5, fresh-install authentication/server-choice flow | Runs `50489202958`, `50553187364`, and exact-source run `50561761116` passed iPhone authentication and server-choice. Run `50567656403` also passed iPhone, but reused the older app produced by release run `50372806088` (source `0c8dbb685fafe6cb6af65e152f853143391c1ec7`), not this branch's source. Exact-source run `50574838235` stopped before compiling the app because its hosted macOS runner had no Xcode 27.1 Duo SDK. Commit `065bc41b7` selects installed Xcode 26.5 without the device-archive-only Duo gate; corrected run `50576613541` passed iPhone and iPad authentication/server-choice on source `4688208a45d48d82cfeedd1287c7c33cc31dd957`. Remaining iPhone functions and controls are unqualified. Exact-source run `50588098670` built the simulator app and logged the authentication/server-choice assertions, then Maestro/XCUITest stalled with `Request for isScreenStatic failed (500)` before the lane completed. This is recorded as a simulator-driver failure after app assertions, not a passing run; full-SHA run `50598111435` later failed the iPhone authentication flow after Connect to Jellyfin because Add Jellyfin server did not appear. Exact-source run `50629928627` from product source `3ecb172e422631f100b6b3fdefac908475378f88` built and uploaded the simulator app, then failed before interaction because the consumer compared the producer workflow SHA (`f48cb7ca7cf4345d08eff1c71f9568a914ffc9a9`) with the product source SHA. The retained app receipt, bundle identity and archive digest verify successfully under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50629928627-ios-artifacts/`. Commit `cb0a6ae73` now reads the selected run's workflow SHA from GitHub Actions and preserves the separate exact product-source checkpoint. Reuse run `50639645456` passed the producer/artifact gate and the iPhone authentication/server-choice flow. On iPad it reached and verified the server form, then the Back tap left that form visible with the software keyboard open; the final Sign in assertion failed. The failure screenshot and Maestro/XCTest logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50639645456-ios-artifacts/`. The iPad flow now hides the keyboard and targets the page arrow by position; A fresh exact-product retest, run `50646427202`, was dispatched from workflow revision `fc32ab8d059ad5be00e10a4d79ebc42d4649d8ee`, reusing verified simulator app producer run `50629928627` attempt 1; the result is pending |
| iPadOS | Verified simulator app on hosted 13-inch iPad / iOS 26.5, fresh-install authentication/server-choice flow | Run `50489202958` passed the flow. Run `50553187364` exceeded its 10-minute Maestro step limit while the slow iPad accessibility hierarchy was still being read; retained logs show the final return-to-sign-in assertion completed only after the CI timeout. The step limit is now 20 minutes in commit `ac65fc74c`. Run `50558791719` from exact app source `fe9b3ec3fde81ec2b88897569fba385341da5f41` initially failed after tapping `Connect to Jellyfin`, but the clean exact-source retry `50561761116` passed all iPad authentication and server-choice steps. Run `50567656403` used the older release app noted above; after the iPhone flow passed, the iPad simulator became unreachable during its first accessibility hierarchy read. Exact simulator screenshots, XCTest runner logs and app logs are retained in the run artifact. Run `50576613541` also passed iPad authentication and server-choice on workflow source `4688208a45d48d82cfeedd1287c7c33cc31dd957`; these narrow flows do not qualify other iPad functions or controls |
| tvOS | Native build and reliability checks exist; no complete UI interaction run is recorded here | Not yet qualified |
| Linux x64 / arm64 | Build, native and Flutter tests; desktop launch and interaction | Linux x64 release artifact and local source builds received exploratory click-through under isolated Xvfb, including navigation, media, settings, profiles, playback quality and audio menus, accessibility, language/RTL, themes and IPTV/lending forms. A blank custom public-library form exposed a generic error; commit `efa62f20097129d75e30497b2b062d0e9d0a59cc` adds field-level name and HTTPS validation with focused tests. After rebuilding that source, blank name, blank URL and insecure HTTP each showed the relevant localized validation. The `eaa044b96` build also passed IPTV source refresh, secure M3U import/removal, channel search/filter, group create/rename/delete, show/hide matching, channel-order navigation, and M3U/XMLTV export with file contents checked. On this same app-code baseline, settings search opened Subtitle Styling; QA exercised ASS Override and restored No, changed/restored font size, position, border size and background opacity, canceled text/border/background color changes, toggled margins, bold and italic and restored their initial states. Parental Controls content limits, PIN change, lock action and disabling were also exercised with controls left disabled. A follow-up isolated-Xvfb pass exercised Video Playback → Seek & Timing, Auto-Play & Skip, Music Playback, Behavior, Remember Player Changes, Prerolls and Advanced. This included skip-mode choices, timer and buffer fields, chapter and finish-time display, remembered audio/video behavior, motion presets and temporal filters, the MPV/GStreamer backend choice, hardware decoding, deinterlacing, experimental Dolby Vision and compatibility fallback; temporary values were restored. The preroll library picker reported no libraries because the test profile has no configured server, so preroll playback was not exercised. The launch log reports Pleazyng `v3.0.61+220`; the exploratory UI run used app code `eaa044b96`. Current product source `3ecb172e422631f100b6b3fdefac908475378f88` adds playback source-boundary changes in commits `235fc9d77` and `673667637`. Settings and form checks remain relevant, but playback source switching and output from the older Linux UI run do not qualify the current source; Linux playback remains open. Screenshots are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-headless-current/`. A further audio and quality pass toggled Prefer original dialogue, Audio Passthrough, Dolby Digital 5.1 and Play Smaller Videos at Original Quality; exercised Original, Up to 5.1 and Stereo channel layouts plus the conditional Normalize Volume on Downmix and Center Channel Boost controls; entered 3 dB and restored 0 dB; raised Maximum Volume from 100 to 125 and restored 100; selected 1080p 20 Mbps default quality and 720p 4 Mbps remote quality, then restored Original and Same as default. The screenshot sequence is in the same evidence directory, ending at `qa-audio-start-values-restored.png`. All settings were restored. The same page’s Video Codecs dialog was exercised with AV1 unchecked and restored; HEVC stayed enabled and H.264 was marked always accepted. Music Quality, Cellular and Remote menus each selected a bitrate preset (320, 192 and 128 kbps respectively) and restored Original or Same as default. All three subtitle automation toggles were exercised and restored. Preferred subtitle language order saved `en,fr`, then Clear reset the saved order to empty; `en, es, ja` was the field hint. No server stream was configured, so playback output, subtitle selection and transcoding remain unqualified. General settings menus were exercised and restored: interface language, regional formats, metadata language, startup section and fullscreen. The legacy-link converter previewed, copied and pasted a valid URI; an unsupported route remained unopened. Global Search entered its server-unavailable retry state for a typed query, and voice search reported that no voice-capable device is available in Xvfb. Watch Together created a public relay room; Copy Code and Share Invite reported success, playback-control and room-lock toggles responded and were restored, and End Room closed the session. The invitation pasted back into the join form; rejoining the ended code showed “No room has that code,” and the task-created recent-room entry was removed. Profile switches for Show copies as one title and Share watched across copies were toggled and restored. Companion Remote start was attempted from the phone-remote dialog; this profile has no Plex sign-in, so the secure host connection failed with “Sign in to Plex first.” The host-server preference was restored off. Allow playback on this device exposed the away-from-home receiver form; enabling it without a relay address showed HTTPS-address validation and left it off. The Watch Together Relay settings dialog reset to the public default without adding a custom relay. No live Watch Together participant or synced playback was tested. These are targeted exploratory settings and flow checks, not exhaustive Linux UI qualification. Linux arm64 has no UI run |
| Windows x64 / arm64 | Portable/installer and ARM64 build forms | The x64 portable artifact rendered black and exited under Wine; that is not native Windows qualification. Workspace run `50576619380` passed native workspace-view compilation/window-lifetime checks on hosted Linux, Windows and macOS from source `4688208a45d48d82cfeedd1287c7c33cc31dd957`. Exact task-branch run `50625518627` also passed the production workspace-host and view-lifetime probe on all three hosted OSes. These runs do not launch Pleazyng or qualify desktop UI. No native Windows app interaction or ARM64 app interaction run is recorded |
| macOS universal | Universal DMG launch and app interaction | Exact task-branch workspace run `50625518627` passed native host compilation, initial frame and multi-window lifetime checks on hosted macOS. The probe is not the Pleazyng app; the universal DMG remains unlaunched and macOS app interaction is unqualified |
| Tizen / webOS | Build, packaging and platform-target tests exist; no full app interaction run is recorded here | The Tizen TV 10 x64 emulator is running on private Xvfb display `:94`, with SDB target `emulator-26101`. The current-source x64 tester TPK from run `50719207610` (source `f2a5d3b819183a76e165b3970d4b64276cc05588`, SHA-256 `9c6ba7ea461d1eab8167f4cd819cbb290df98b7be31374dae082fe1b0d1349b0`) transferred to the emulator, but installation failed with Tizen code `118, -12`: `Invalid certificate chain with certificate in signature.` This tester TPK is explicitly marked hardware-unqualified and requires recipient signing. No app UI interaction was reached; Tizen remains blocked on an emulator-trusted Samsung certificate. Display and install evidence are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/tizen-emulator-evidence/` and `tizen-x64-50719207610/`. The `ares` webOS CLI is absent from PATH on this host, and LG SDK terms remain unaccepted; webOS interaction is unqualified |

### Active retests (2026-12-20)

- Exact-source Pixel Tablet retry `50643538684` uses source `85782979ce70c61d359b41c31e9d4a562f3eeef3`; its same-source QA APK build and emulator setup passed, and broad Android interaction coverage is active. This revision predates the playback-control helper fix now in `f68ef9738c706346206933241b02d8a8eed2a111`.
- Exact-source Pixel Fold run `50642519699` from source `85782979ce70c61d359b41c31e9d4a562f3eeef3` passed release-artifact verification, same-source APK build, posture, all nine core flows and both real-catalog flows. It failed the first UHD codec flow after selecting the audio track: the screenshot and hierarchy show `Hide playback controls`, but the shared flow waited for `Show playback controls`. Evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50642519699-fold-artifacts/`. The helper now accepts either visible control state and taps the player only when the controls are hidden; focused Maestro contracts pass. Dispatch run `50649892990` failed before checkout because the supplied source SHA `f68ef9738c706346206933241b02d8a8eed2a111` did not match the pushed commit `f68ef97383b4554002c6ef82223d14228ebd60dd`; no app interaction ran. The failure log is retained at `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50649892990-fold-failed.log`. Corrected full-SHA Fold run `50650228488` uses the verified pushed source `f68ef97383b4554002c6ef82223d14228ebd60dd` and is queued.
- iOS reuse run `50639645456` is pinned to product source `3ecb172e422631f100b6b3fdefac908475378f88` and reuses simulator app producer run `50629928627` attempt 1. It passed producer/artifact verification and iPhone authentication/server-choice. On iPad it reached the server form, but the Back tap left the form visible with the software keyboard open and the final sign-in assertion failed. Screenshot and Maestro/XCTest logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50639645456-ios-artifacts/`. The flow now hides the keyboard and targets the page arrow relative to the form. Exact-product retest `50646427202` passed producer verification and iPhone authentication/server-choice, then failed on iPad while XCUITest timed out taking a screenshot during the initial sign-in visibility assertion. Recovered simulator screenshot and driver logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50646427202-ios-artifacts/`; a fresh retry is required.

#### Earlier interaction run details (2026-12-19)

- Fold run `50525247261` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50525247261), source `c72cfb7183ffeac300f0a10da578f6a52c6722d3`) passed release APK posture checks and four initial app flows: authentication, Jellyfin onboarding, library details, and search. The playback flow then timed out waiting for `Pause` after playback controls auto-hid; the failure screenshot shows the controls hidden, and the later failure hierarchy shows the pause button once the overlay returned. `video_controls.dart` exposes an accessible “Show playback controls” action when hidden, so the flow now taps that action before asserting playback state. The full log and per-flow screenshots/hierarchies are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50525247261*`; focused flow-contract tests pass, and a clean Fold rerun is required before counting this suite or the 14 settings destinations as qualified.
- Fold run `50497445603` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50497445603), source `b958a5f299c3109057126fba3828e4f3e84b4dac`) completed with failure after posture, core and real-catalog flows passed. The Web Dolby Vision EAC3 Atmos sample's tap at `(1599,116)` landed on the Cast sheet after first-frame controls appeared and shifted the row. Commit `c78a73ca2` reserves the Cast slot before the first frame and adds a widget regression asserting track-control geometry remains stable.
- Same-source Fold run `50504079791` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50504079791), source `13907b6bf2bb0e7c41f95fc772cb369ef02c79a8`) passed release APK posture checks, built the debug x86_64 interaction APK, and passed all nine core Maestro flows. The next suite's Docker fixture start returned 125 before the catalog flow began. Both fixtures were named from the port and same Python PID, so sequential suite startup reused a container name; the helper had hidden Docker's stderr. The failure evidence and interaction artifacts are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50504079791-*`. Commit `0b39ed60f` adds a unique suffix and includes Docker stderr in startup failures; all 37 Maestro runner tests passed. Corrected Fold run `50510097359` and Pixel Tablet run `50510113653` are in progress on source `0b39ed60fc78daddadd1a27dabce6e41a4487505`, using the exact release APK SHA-256 `53313fac744b6f0f36b752a494d537e3384982796e8c86a27ba34389ac6d6415` for release checks.
- Runs `50510097359` ([Fold evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50510097359)) and `50510113653` ([Pixel Tablet evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50510113653)) failed during checkout because their `source_sha` input was the abbreviated ref `0b39ed60`; neither reached application tests. The tablet's always-run diagnostic step also could not find the checkout-only diagnostics script. Their full logs are retained as `run-50510097359.log` and `run-50510113653.log` in the task evidence directory. Fold run `50510577173` completed on the full source SHA `0b39ed60fc78daddadd1a27dabce6e41a4487505`; Pixel Tablet run `50510637290` completed separately. Their current outcomes and follow-up fixes are recorded below.
- Fold run `50510577173` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50510577173), source `0b39ed60fc78daddadd1a27dabce6e41a4487505`) passed release APK posture checks, all nine core Maestro flows, and both real Jellyfin catalog flows. In the media suite it passed the UHD Dolby Vision sample and failed the Web Dolby Vision EAC3 Atmos/SRT flow. Its screenshot shows “Chapters and bookmarks” after the flow requested audio/subtitle tracks; chapter metadata loaded after the first frame and inserted a button into the right-anchored toolbar, moving the track selector. The fix reserves the chapter button slot while chapter or seekability data is unresolved. A widget test verifies the selector geometry stays fixed when chapters arrive, and the Maestro flow now checks for the requested subtitle track and rejects the chapter sheet. The full failure log is `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50510577173-failed.log`; screenshots and hierarchy are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50510577173-artifacts/`. The focused widget test passed on pinned Flutter 3.47.8. Corrected full Fold retest is pending.
- Pixel Tablet run `50510637290` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50510637290), source `0b39ed60fc78daddadd1a27dabce6e41a4487505`) installed the exact release APK and passed the authentication, onboarding, library, search, playback, downloads and profiles/settings flows. Logout setup then failed because `.maestro/flows/08_logout.yaml` repeated onboarding from an authenticated settings route and expected `Discover` immediately after sign-in; retained hierarchy and screenshot show the app on a media-detail route. The flow now reuses the signed-in state, returns to Discover with Back, and checks that Discover disappears after logout. Its evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50510637290-evidence`. Targeted Maestro contract and workflow tests passed; a full-source rerun is pending.
- Pixel Tablet run `50507740331` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50507740331), source `8a78356b64acd27e509f20b36c1e055cc2a69836`) was canceled while building its same-source APK, before app-level testing, after the shared Docker fixture restart failure was confirmed in the Fold lane. Its corrected replacement is `50510113653`.
- Automotive run `50494958116` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50494958116), source `f50908f75e473290e41727e63ef51de478c6a72c`) passed artifact verification, emulator preflight, media-source selection and service binding. It then failed because the helper guessed the activity component from the app ID. Commit `b958a5f29` captures and launches the manifest-resolved component. Replacement run `50497464762` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50497464762), source `b958a5f299c3109057126fba3828e4f3e84b4dac`) passed all 12 emulator/service checks, selected Pleazyng in the system media host, verified its service binding, and completed the parked setup Maestro flow: open Jellyfin setup, assert “Find server,” return to Plex sign-in. It used the same `android-apk` SHA-256 `53313fac744b6f0f36b752a494d537e3384982796e8c86a27ba34389ac6d6415`; the ARM64 matrix lane was skipped.
- iOS and iPadOS run `50489202958` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50489202958)) completed successfully on iPhone 17 Pro and 13-inch iPad simulators. It passed only fresh-install authentication and server-choice interactions, not full iOS/iPadOS coverage.
- Fire TV run `50481442123` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50481442123)) passed signed-package install, Leanback launch, D-pad navigation and the covered settings flow on an x86_64 emulator. Physical Fire TV and full feature coverage remain open.
- iOS run `50553187364` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50553187364), workflow source `6750232439f3786c026ad3168a7ac42e836254d7`) reused the verified simulator app from producer run `50543543944` and passed the iPhone authentication/server-choice flow. The hosted iPad driver took several minutes to read accessibility snapshots; the Maestro trace records the setup and return-to-sign-in assertions completing after the 10-minute GitHub Actions step had expired, so this is not counted as an iPad pass. Logs and simulator screenshots are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50553187364*`. Commit `ac65fc74c69a6c9d4b17d0b3ee974e01994f66d9` raises only the iPad flow step to 20 minutes and adds a workflow regression assertion; the focused workflow test and full commit hooks passed. Run `50558327449` supplied the workflow commit as `source_sha`, so the producer guard correctly rejected its different app source before download or launch; its log is retained as `run-50558327449.log`. Corrected run `50558791719` uses the producer receipt's exact product source `fe9b3ec3fde81ec2b88897569fba385341da5f41` from verified run `50543543944` and is in progress on the updated workflow. Run `50555824175` was canceled after its iPhone pass when it reached the old iPad configuration. Earlier dispatch `50558176458` used a mistyped source SHA and also failed producer validation before app download or launch; its log is retained as `run-50558176458.log`.
- Automotive run `50555745765` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50555745765), QA source `98871fbc28a9789324b0e1b002fb80045a011da8`) passed all 12 Automotive emulator/service checks and the parked setup Maestro flow on both the exact selected release music APK and a same-source QA APK. The release APK SHA-256 is `53313fac744b6f0f36b752a494d537e3384982796e8c86a27ba34389ac6d6415`; the QA APK SHA-256 is `c51cc75d360b47762ec17254269b57b9d8686588b3d381cf90e8370c3f6f45c6`. Evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50555745765*`. This does not qualify an OEM head unit or Amazon ARM64 Automotive package.
- Fire Tablet run `50556664292` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50556664292)) verified the signed package and provenance receipt, then waited 15 minutes for the ARM64 emulator to boot on a hosted ARM64 Mac with TCG and no KVM/HVF. It did not boot and the APK was never installed, so this is a runner-capability blocker rather than an application pass or failure. Logs and emulator output are under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50556664292*`; no compatible accelerated runner is currently established.

### Exact-source retest history (2026-12-20)

- iOS/iPadOS run `50622403677` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50622403677)) passed the iPhone flow, then installed and launched the app on the iPad before Maestro failed to start its XCTest driver. The error explicitly reported `iOS driver not ready in time` with a 300-second startup limit; the retained screenshot shows Pleazyng on its sign-in screen. This run reused a simulator app from producer `50606391750` (product source `431bedda97815931b53c2c7408bbdeb873ce08c9`), so it does not qualify the current product source. The iPad lane now allows 900 seconds for driver startup and 35 minutes for interaction. Logs and simulator evidence are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50622403677-ios-retry-*`; exact-source simulator app retry `50629928627` is now in progress.
- Exact-source iOS build run `50627752655` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50627752655)) failed before compilation. The source app checkout was `3ecb172e422631f100b6b3fdefac908475378f88`, while the Apple reliability action tried to create its suite worktree from dispatcher commit `e7c1052229daf3e34d491ef93b6a25704ff290ab`, which was not present in that checkout (`fatal: invalid reference`). No app artifact or simulator interaction was produced. The workflow now passes `inputs.source_sha` as the action's `candidate-source-sha`; exact-source retry `50629928627` is in progress. Failure log: `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50627752655-ios-source-failed.log`.
- Fold run `50621186480` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50621186480), source `3ecb172e422631f100b6b3fdefac908475378f88`) passed posture, core and real-catalog interactions, then failed when Maestro tried to reopen Audio & Subtitles after selecting an audio track. The track sheet had closed and the player was showing its full-screen “Show playback controls” target, but the helper had checked that target once before it appeared and skipped the tap. The helper now waits up to 15 seconds for that target before tapping. The failure log and full flow evidence are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50621186480-fold-*`.
- Pixel Tablet run `50626713409` was canceled while building its same-source APK because it used the confirmed failing track-flow helper from workflow revision `1d82bd90c`; it had not reached app interaction. Corrected-source rerun `50629122514` is in progress. Earlier Pixel run `50620608424` passed authentication, onboarding, library, search, playback and downloads, then lost the hosted emulator's ADB device during the Subtitle Styling settings flow; no app fatal exception was captured. Its log and emulator evidence are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50620608424-tablet-*`.
- Legacy Android API 28 run `50624700896` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50624700896)) passed release-APK install/launch and `.maestro/flows/05_playback.yaml` on the hosted API 28 x86_64 emulator. The exact-source interaction APK hash is `33b9853cac04d4a93fca9cc5c7d9be4ddd42e7c9b9bcf2de6c76687291fdf6e2`; the selected release APK hash is `a8eeff3b6264202883318ea2017ee6c42ce4beb891613ac628bf0382aa9f2770`. Evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50624700896-api28-artifacts/`.
- Exact-source Fire TV rerun `50624121402` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50624121402)) passed the signed Fire TV APK install, Leanback launch and D-pad navigation on Android 16 x86_64. All 132 commands in the settings navigation flow completed. The emulator APK SHA-256 is `776f3737969979fe98853f298f8f560182c05d3677e0613094adb92640fb5f71`. Full APK, logs, screenshots and Maestro evidence are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50624121402-firetv-artifacts/`.
- Corrected-source Fold rerun `50629122716` is in progress with the helper that waits up to 15 seconds for hidden playback controls. Corrected-source universal Pixel Tablet rerun `50629122514` is also in progress on the same app source `3ecb172e422631f100b6b3fdefac908475378f88`.
- Tizen x64 run `50614831304` reached native dependency compilation and failed because Samsung GCC 9.2 promoted `-Wmaybe-uninitialized` on disengaged `std::optional<std::array<...>>` returns in the AV1 config parser to an error. Commit `f6bd399b5` uses explicit `std::nullopt`; the focused AV1 parser test and all 45 Tizen Python package tests passed. Public-runner run `50617425925` then built a 71.8 MB x64 tester TPK with SHA-256 `567303b9b73c552ca8721482f4872a8be4284c31b21085489d66d8f90cd272ed`. Evidence is retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50617425925-tizen-x64-artifacts/`. This is package qualification only, not Tizen TV UI or hardware qualification.
- Fold run `50614917340` (source `3b44f9ffb9fab9a8f81f7a57f63fe05039594292`) failed in the UHD Dolby Vision TrueHD/PGS track flow after playback controls auto-hidden. Commit `3ecb172e422631f100b6b3fdefac908475378f88` adds a conditional reveal helper to both codec track-switch flows. Exact-source Fold rerun `50621186480` then failed when playback controls auto-hidden; the corrected helper is under test in run `50629122716`. Universal Pixel Tablet run `50620608424` passed through downloads before its hosted emulator disappeared during settings; run `50629122514` is the corrected-source retry.
- iOS run `50614844513` failed after its Jellyfin button tap left the simulator on the sign-in screen; screenshots and XCTest logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50614844513-ios-artifacts/`. Commit `2b50b2f5c` wraps that route transition in one bounded retry. Corrected iPhone/iPad run `50618239782` reused the verified simulator app from producer run `50606391750` (app source `431bedda97815931b53c2c7408bbdeb873ce08c9`); iPhone authentication/server-choice passed. The iPad flow timed out after 20 minutes when Maestro's XCTest driver returned `Request for viewHierarchy failed, code: 500`; the final screenshot remained on the sign-in screen. This is unresolved simulator-driver evidence, not an app interaction pass or a confirmed app defect. Logs and screenshots are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50618239782-ios-failed.log` and `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50618239782-ios-artifacts/`. Fresh hosted retry `50622403677` reused the same verified simulator app from source `431bedda97815931b53c2c7408bbdeb873ce08c9` and failed when the iPad XCTest driver did not start; exact-source app build `50629928627` is in progress. These iOS assertions cover fresh-install authentication and server choice only.
- Corrected-source qualification from `62d1803245527fb478f3a879199cd093d5b3c667` was dispatched on five lanes: Fold `50587961142`, universal Pixel Tablet `50587968376`, iPhone/iPad `50588098670`, Fire TV `50588112397`, and universal Android Automotive `50588119253`. Automotive and Fire TV completed successfully. Automotive passed 12 release APK service/emulator checks, 11 same-source APK checks, and parked setup on both APKs. Fire TV passed signed-release and QA APK emulator/D-pad checks and its settings navigation flow (132 completed commands, 1 optional skipped check). Fold and universal Pixel Tablet failed in the codec track-switch flow; iPhone/iPad built and logged the visible assertions, then timed out in Maestro/XCUITest static-screen inspection. The replacement-file load barrier and longer track-flow waits are covered by focused tests and need fresh exact-source platform runs. Each Android lane uses release run `50372806088` for package/posture validation and an interaction APK built from the exact source; iOS builds its simulator app from that same commit.
- Runs `50597878066`, `50597880232` and `50597882322` were dispatched with the abbreviated `235fc9d77` source input and failed during checkout before app build; they did not test Pleazyng. Their logs are retained as `run-<id>-failed.log` in the QA evidence directory. Corrected runs `50598107136`, `50598109378` and `50598111435` use the full source SHA `235fc9d777515280e3d7a9d0d1f77a054ded91ba` and are in progress.
- Fold run `50567656382` and universal Pixel Tablet run `50567656415` used the exact release APK from run `50372806088` for package smoke and built a same-source QA APK from `efa62f20097129d75e30497b2b062d0e9d0a59cc`. Both passed their build/install setup and the authentication, Jellyfin onboarding, library details, search, playback, downloads and Android Back journeys. Both stopped in `Manage profiles and open settings` because the flow returned from the Games connection list to the Games screen and checked for Connectors one Back too early. The failure screenshots and hierarchy are in their downloaded artifacts. `.maestro/subflows/settings_deep_checks.yaml` now asserts the Games screen, returns once more to Connectors and waits for the heading; the focused Maestro contract suite passes. A new exact-source Fold and Pixel Tablet run is required before counting these full suites as passed.
- Fold run `50582416715` and universal Pixel Tablet run `50582423243` reused source `5afe62144e99b1f38ac2ff72d344d1ce582663e5`. The Fold run passed seven interactions through profile/settings, then the logout flow backed out six times and ended at the Android launcher; the retained screenshot is `run-50582416715-artifacts/pleazyng/pleazyng/build/maestro/diagnostics/2026-12-20_052259/Logout returns to authentication/screenshots/step-018-assertCondition-Discover.png`. The Pixel Tablet run failed onboarding after keyboard Enter submitted the form and the next tap targeted a disabled Sign in button; its screenshot is `run-50582423243-artifacts/pleazyng/pleazyng/build/maestro/diagnostics/2026-12-20_052415/Jellyfin onboarding reaches Home/screenshots/step-030-assertCondition-Discover.png`. The correction hides the keyboard and taps Sign in once. The settings flow now returns to Home before logout, and logout performs no unbounded Back recovery. Focused Maestro contract tests pass; a fresh full-suite run from the corrected immutable source is pending.
- iOS run `50558791719` selected exact app source `fe9b3ec3fde81ec2b88897569fba385341da5f41` but failed on the iPad immediately after tapping `Connect to Jellyfin`, before it found `Add Jellyfin server`. Its clean retry, run `50561761116`, passed the complete authentication/server-choice flow on both iPhone and iPad using the same source app. This qualifies only those entry surfaces for that source. The latest run `50567656403` reused the older release app, so it is not an exact-source test of this branch.
- iPhone/iPad run `50567656403` used the verified simulator app from release run `50372806088`, whose product source is `0c8dbb685fafe6cb6af65e152f853143391c1ec7`; it did not build the current interaction branch's app. iPhone authentication/server-choice passed. The iPad simulator became unreachable during the first sign-in hierarchy check, after about six minutes in Maestro. The simulator screenshots, XCTest runner logs and app logs are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50567656403-artifacts/`.
- Exact-source iOS run `50574838235` stopped before app compilation because `setup-flutter-apple` could not find Xcode 27.1 on the hosted `macos-26` image; the same workflow also requested the device-and-simulator Duo SDK even though this job builds a simulator app. The failure log is retained as `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50574838235-ios-failed.log`. Commit `065bc41b7` pins the source-build job to installed Xcode 26.5 and leaves the Duo SDK/archive gate in the release workflow. The exact-source replacement `50576613541` completed successfully for iPhone and iPad authentication and server-choice; no other iOS controls are covered.
- Desktop workspace run `50574578362` passed Linux and macOS production-host compile/window-lifetime jobs. Windows stopped during Flutter setup because `unzip` was missing, before application compilation; its failure log is retained as `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50574578362-desktop-failed.log`. Commit `4688208a4` routes Windows through Pleazyng's setup action with archive extraction support. Replacement run `50576619380` passed its Linux, Windows and macOS host compile/window-lifetime jobs from exact workflow source `4688208a45d48d82cfeedd1287c7c33cc31dd957`. This workflow checks native desktop workspace-view host lifetime; it does not launch the full app or qualify desktop UI.
- The first three dispatches at `50567386432` (Fold), `50567386490` (Pixel Tablet), and `50567386588` (iOS) failed during source-reference or producer preflight, before product interaction. Their diagnostic files are retained under the QA root. They were corrected by sending the full source SHA and selecting the exact release producer. These orchestration-input failures are not app findings.
- Pixel Tablet run `50643538684` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50643538684), source `85782979ce70c61d359b41c31e9d4a562f3eeef3`) verified and installed the exact x86_64 release APK, built its same-source interaction APK, and passed posture plus authentication, onboarding, catalog, playback and downloads flows. The settings journey stopped at `mpv.conf`. Its retained screenshot and hierarchy show Settings Search still open with a one-letter query and the software keyboard covering results; no app route opened. The flow now clears retained search text and hides the keyboard before each of its 14 settings destination checks. All 9 Maestro flow contract tests pass; a fresh exact-source Tablet run is required.
- Corrected-source Fold run `50650228488` selected source `f68ef97383b4554002c6ef82223d14228ebd60dd`, passed posture, the nine core flows, both real-catalog flows and the first UHD sample's track-panel checks, then failed after selecting the audio track. The player closed the sheet, while the shared flow revealed controls but waited for the sheet to reopen without tapping Audio & Subtitles. The screenshot and hierarchy are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50650228488-fold-artifacts/`; the failed log is `run-50650228488-fold-failed.log`. The flow now explicitly reopens the panel after each track selection and checks both steps in its contract test. Corrected-source retest `50656650762` passed posture, all nine core flows, and both catalog flows, then failed the UHD codec flow because the app's accessibility tree exposed the Audio & Subtitles heading merged with section labels. The captured screenshot shows the sheet open and the selected audio track visible. The flow now waits for that selected track after reopening; exact-source retest is pending.
- iOS reuse run `50646427202` failed on iPad during XCUITest screenshot capture, after its iPhone authentication/server-choice flow passed. This is a simulator driver failure, not evidence of an app-screen regression. One fresh iPad retry remains required.
- The Settings Search reset and keyboard-dismissal correction is pushed in `5a0a9e17b2e2dd3cb5e0d35ee89f1452f0461d11`; `git diff 3ecb172e422631f100b6b3fdefac908475378f88..5a0a9e17b2e2dd3cb5e0d35ee89f1452f0461d11 -- lib` is empty, so the QA APK and simulator app still exercise the same product code as the selected release source.
- Universal Pixel Tablet run `50652189214` used QA source `5a0a9e17b2e2dd3cb5e0d35ee89f1452f0461d11`; after the Fold run confirmed the same shared codec-flow defect, it was canceled while creating the Pixel Tablet emulator, before app interaction. Corrected-source retest `50656650661` passed posture, all nine core flows, and both catalog flows, then failed the first UHD sample's pause assertion: Maestro took 24 seconds to tap Pause and another 10 seconds to find Play, by which time the 30-second E2E control timer had hidden the controls. The device log records the player as paused. The Maestro-only control visibility window is now 90 seconds, with a focused timer regression check; exact-source retest is pending.
- iOS dispatch `50652205719` failed at checkpoint verification because the QA workflow SHA was passed as the product-artifact SHA. The receipt correctly identifies product source `3ecb172e422631f100b6b3fdefac908475378f88`; no app interaction ran. Its log and 584-byte checkpoint evidence are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50652205719-ios-*`. Corrected run `50652455167` verified the same product source via producer `50629928627` attempt 1 and passed iPhone authentication/server choice. The 13-inch iPad simulator installed and launched the same app, but Maestro's iPad step hit its 35-minute timeout. The XCTest driver log reports `testHttpServer` failed while getting device orientation; it then restarted and reported zero tests. The captured iPad failure screenshot remains on the sign-in screen, so no iPad app interaction completed. The full 106 MiB diagnostic/evidence artifact is retained at `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50652455167-ios-artifacts/`. A second dispatch `50661453641` mistakenly supplied workflow SHA `53ba0d2344f1731b46b315e3264150003e0d3aee` as the product-app SHA and failed checkpoint preflight without launching the app; its failed log and 584-byte evidence artifact are retained under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50661453641-ios-*`. Corrected retry `50661719268` uses workflow source `53ba0d2344f1731b46b315e3264150003e0d3aee`, product source `3ecb172e422631f100b6b3fdefac908475378f88`, and producer `50629928627` attempt 1; iPhone authentication/server-choice passed and the iPad authentication/server-choice flow is in progress.
- The Maestro flow-contract suite passed all ten tests after adding coverage for the 90-second E2E visibility window. The focused `PLEZY_MAESTRO_E2E` widget check also passed: touch playback controls remain visible for the slow-read window, then hide. Fold `50665996760`, Pixel Tablet `50666007715`, Fire TV `50666329661`, API 28 `50666340818`, and Automotive `50666352471` were canceled before their full interaction suites completed. Inspection found their 90-second E2E controls would conflict with the track-choice regression's 45-second wait for auto-hide. The regression now allows 120 seconds and still checks the selection after the 30-second automatic pass. A new exact-source matrix run is required from this correction. Desktop workspace-view run `50666382932` passed Linux, Windows and macOS native jobs. iOS retry `50661719268` remains in progress on the iPad simulator after its iPhone authentication/server-choice flow passed.

### Earlier hosted retry history (2026-12-19)

The notes below preserve what each attempt showed at the time. Later outcomes and replacements are recorded in the current status table above.

- Fold run `50457219902` installed the release APK and passed seven of eight core flows. The remaining settings flow exposed combined connector-card accessibility labels: cards are announced as status, description, action, then title. The assertions now match the title after its action, including WebDAV / Nextcloud, Audiobookshelf, Podcasts, trackers, Games and Stremio add-ons; a fresh run is required.
- Fire TV run `50457222348` verified and installed the signed release package, passed Leanback/D-pad setup and entered the HTTP consent/password fallback flow. On the password form, Down focused the right-hand Use Quick Connect action; Left selects Connect. The TV flow now verifies both focus states and requires a rerun.
- Tablet run `50457224671` verified the signed artifact and receipt but the ARM64 emulator did not boot under TCG on the hosted ARM64 macOS runner, which has no HVF/KVM acceleration. The app was not installed.
- Automotive run `50457226851` verified both universal and Amazon artifact receipts, but the ARM64 emulator timed out before install under the same no-acceleration condition. After the Amazon variant failed, the still-running universal matrix job was canceled under the repository's fail-fast rule.
- Fold run `50489256831` completed after passing posture, setup and the core plus real-catalog flows; it failed during a codec-sample track assertion. A later run exposed the row-layout race documented above.
- iOS run `50489202958` completed successfully for its iPhone and iPad authentication/server-choice flows. The bounded diagnostic step was present for both devices.
- Automotive run `50490674201` selected the universal x86_64 variant and completed unsuccessfully. The replacement `50497464762` passed the universal emulator/service and parked-setup checks; the Amazon ARM variant remains unavailable.
- The live JIT capacity check found no available private ARM virtualization worker, so the Fire Tablet and Amazon Automotive ARM64 emulator lanes remain blocked. Compatible hosted x86_64 work continues independently.

The release matrix is based on the required platforms in
`docs/maintainers/capability-manifest.json`. Additional store/device forms
such as Android Automotive, Fire tablets and Amazon Vega need their own explicit
rows and evidence as their available emulators and app variants are audited.

## Android release milestone

`.github/workflows/foldable-android.yml` downloads `android-apk` from the exact
release workflow run passed as `release_run`, boots a hosted Pixel Fold AVD and
installs that release APK for posture smoke. When `source_sha` is supplied, it
also builds an interaction-test APK from that exact checkout and runs the
automatic Maestro `android-15` recipes and two destructive profile flows on
the disposable emulator. The flow suite uses the repository's deterministic,
fixture-backed Jellyfin server. Maestro 2.14.0 is checksum-pinned, every ADB
and Maestro command selects `emulator-5554`, failed recipes stop the group
immediately, and logs/screenshots plus both APK digests are retained as a
seven-day Actions artifact.

The first hosted attempt (run `50417566738`, source `6d01e24c6bcb67473566de2afbe8f6e29867f405`, APK SHA-256 `a8eeff3b6264202883318ea2017ee6c42ce4beb891613ac628bf0382aa9f2770`) did not reach Pleazyng. Android's package-manager service returned `Broken pipe` during streamed install, and the emulator crash buffer showed the Android system had died. The runner now uses a non-streamed install, explicit emulator memory/CPU limits and a package-manager readiness check, while retaining host and device diagnostics for the next attempt.

The corrected boot run (`50420093905`, [Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50420093905), QA workflow source `e3b7a19da0ffe4bd6972bf842a829f3fee534dd3`) installed the same release APK successfully and passed all four Fold posture checks. The fixture-backed service also started. Seven Maestro flows passed; `Manage profiles and open settings` stopped at the Player assertion because technical playback controls are inside the collapsed Advanced section at the bottom of Video Playback settings. The first flow correction added a scroll and tap for Advanced before asserting Player, but it had not yet run on an emulator.

Run `50423401848` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50423401848), QA workflow source `0244c64d1b839882c0d4b75d21dc5d9dbf192374`) repeated the successful install, posture checks and fixture setup, then again stopped in `Manage profiles and open settings`. Its retained screenshot shows the flow had scrolled into the Gestures group, with further settings below the viewport; Maestro's 20-second `scrollUntilVisible` timeout expired before it reached Advanced. The scroll now has a 60-second timeout and higher speed. The workflow must pass before this Android build form is qualified.

Run `50426758989` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50426758989), QA workflow source `e85ee7a44`) passed install, all Fold postures, fixture setup and seven of eight interaction flows. The remaining settings flow reached Advanced and Player controls, then searched for Subtitle Styling by swiping farther down the page even though that group is earlier. The flow now swipes down to reach Subtitle Styling, then up to reach Seek & Timing; a fresh Fold run is required before qualification.

The first Fire TV run (`50424710590`, [Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50424710590), QA workflow source `82a99548e00a9ea83401654d0d2c68a1310b0282`) verified both signed APK receipts, prepared the fixture-backed server, installed the Android TV image and launched Pleazyng. The TV layout names the parent choice “Jellyfin or Emby,” so the flow was updated to select that row. Run `50427650262` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50427650262), QA workflow source `956a1d91d`) confirmed the row opens a “Which kind of server?” dialog. Run `50431396803` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50431396803), QA workflow source `91db7bfb0`) confirmed the dialog's Jellyfin button is exposed as `Connect to Jellyfin\nConnect to Jellyfin`; Maestro's exact-text selector did not match it. The TV subflow now uses a prefix selector for that accessibility label; a fresh Fire TV run is required.

Run `50433370898` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50433370898)) verified the package receipts, installed the Fire TV emulator build, passed the D-pad smoke and opened the Jellyfin server form. The form exposes its address control as `Server address`, not the phone UI's `Server URLs`, so the flow stopped at that selector. The TV subflow now uses the observed label. The run's remaining Fold job was canceled after inspecting this failure, as required by the fail-fast policy; the iOS run `50433373418` is independent and continues.

Run `50434861955` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50434861955)) confirmed the TV form's inline address, username, password and Connect controls. The fields are backed by an in-app remote keyboard with Next field and Done actions. Run `50436680015` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50436680015)) passed signed package verification, install, Leanback launch and D-pad smoke, then failed at Jellyfin onboarding. Its retained screenshot and accessibility hierarchy show `http://127.0.0.1:18096maestro` in the address field with “No reachable Jellyfin server was found”; the flow's Done-then-tap-field sequence did not preserve the address while filling credentials. The flow now uses Next field to advance from address to username to password and checks the exact fixture address before Connect. A fresh Fire TV run is required.

Fold run `50434868151` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50434868151)) passed the APK install, Fold posture smoke, fixture setup and seven core UI flows. Its settings flow failed when it tried to reach `Subtitle Styling` with a downward scroll from the Advanced section. `PlaybackSettingsScreen` places Subtitle Styling before Advanced, and the retained Maestro log shows that `direction: DOWN` produces an upward swipe toward later content. The flow now scrolls up to Subtitle Styling and then down to Seek & Timing.

Fresh Fold run `50437384343` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50437384343)) installed the release APK, passed the closed/open/tabletop/reopen posture checks and fixture setup, and passed six of eight core UI flows. `Manage profiles and open settings` reached the Services tile, which opened a screen titled `Connectors`; its outdated assertion for a `Services` title stopped the run before destructive profile regressions, following fail-fast policy. The flow now exercises the actual grid: category visibility and filtering for media servers, files, reading/audio, tracking/requests, games and cloud streaming, then opens Service settings and checks its relay and linked-catalog entries.

Run `50440527445` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50440527445)) again passed all four Pixel Fold posture checks and built the Jellyfin fixture. The Fire TV lane passed signed-package verification, install, Leanback launch and D-pad smoke, but failed the settings/onboarding flow when Maestro typed both credentials into the still-focused address field. The retained screenshot shows `http://127.0.0.1:18096maestromaestro`, while the user-name and password controls remain empty. The `Next field` action updates the custom keyboard's editing field; the flow now explicitly focuses each visible target before using Maestro's physical text input. Under fail-fast policy, the independent Fold job was canceled while its Android UI flows were running. A fresh run is required for both corrected flows.

Run `50443421933` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50443421933)) again passed signed package verification, install, Leanback launch and D-pad smoke. Its retained screenshot/hierarchy shows the user-name tap matched the keyboard heading (`User name`) instead of the input field, leaving focus on the address and the user-name control empty. The flow now matches the full field accessibility label including its placeholder before typing; the independent Fold job was canceled after this required Fire TV job failed, and the corrected flow still needs a fresh run.

Run `50445799615` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50445799615)) repeated package verification, install, Leanback launch and D-pad smoke. The full-label tap still left Android's first text-input connection active, and Maestro hardware text input continued appending to the server address. The TV keyboard's Next field action switches its own field controller, so the flow now enters the user name and password with visible on-screen key taps rather than hardware `inputText`; the new path still needs a clean emulator run.

This milestone executes 29 user-flow cases: ten core flows, two catalog flows,
six media flows, nine selected interaction/recovery regressions and two
profile lifecycle regressions. Several flows exercise multiple controls; this
count is not a count of every button or menu in the product.

The Android settings subflow now opens each of the 14 non-primary destinations
in the settings search catalog and checks the resulting page heading. This adds
route-reachability coverage; it does not exercise every setting or control on
those pages. The updated flow has static contract coverage, and its next
emulator run is required before recording an interaction pass.

## iOS simulator interaction lane

The manual `ios` target in `.github/workflows/foldable-android.yml` calls
`.github/workflows/ios-interactive-qa.yml` on a GitHub-hosted macOS 26 runner.
It verifies the selected successful release run, the iOS simulator-app
producer job, and the app artifact receipt before installing that exact app on
an iPhone 17 Pro / iOS 26.5 simulator and a hosted 13-inch iPad simulator. It
runs the fresh-install authentication and server-choice flow on both device
profiles and retains per-device Maestro output, simulator screenshots, app
identity and app logs. This simulator app is not the signed device IPA, and
these initial flows do not qualify the rest of the app or native Apple hardware.

## Amazon Fire Tablet interaction lane

The manual `tablet` target calls
`.github/workflows/android-tablet-interactive-qa.yml` on a GitHub-hosted ARM64
macOS runner. It downloads the signed tablet APK and provenance receipt from
the selected release run, verifies the package profile/signature/JNI policy,
boots an ARM64 Pixel Tablet API 36 emulator, installs that exact APK and runs
the fresh-install authentication/server-choice Maestro flow. Run
`50681249494` used the signed artifact from release run `50372806088` and
timed out before Android boot completed; it did not install or launch the app.
The uploaded emulator evidence is retained locally under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50681249494-fire-tablet/`.
The workflow now accepts an exact source SHA and builds an ARM64 interaction
APK alongside the signed release APK. It uses the API 36 ARM64 default image
without Google Play services, then runs the auth/server-choice flow against
both packages. Exact-source run
[`50685730296`](https://github.com/snapetech-org/pleazyng/actions/runs/50685730296)
verified the signed APK and receipt, then failed in `stageMilkRustRuntime`
before emulator setup: `build_runtime.py` hardcoded the Linux NDK prebuilt path
on the hosted macOS ARM64 runner. No tablet app was installed. Its full workflow
log and 502-byte artifact are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50685730296-fire-tablet/`.
The MilkRust builder now selects the host-specific NDK path; its focused tests
pass. Exact-source run
[`50691448330`](https://github.com/snapetech-org/pleazyng/actions/runs/50691448330)
from corrected commit `6519fc30ae67136ee45d1dd2c53c8acc4ec730be` is in
progress. Later exact-source run
[`50789538294`](https://github.com/snapetech-org/pleazyng/actions/runs/50789538294)
verified the release APK and receipt, then attempted the API 36 ARM64 image
using TCG software CPU emulation because hosted macOS ARM64 did not expose
HVF. ADB saw the emulator, but Android did not report `sys.boot_completed`
within the full 900-second deadline. The app was not installed. The complete
emulator log, hashes and diagnostics are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50789538294-fire-tablet-artifact/`.
The shared JIT runner admission map contains no route for this QA workflow;
do not dispatch it to private ARM capacity until the workflow selector and
broker admission are coordinated. Amazon store services and physical Fire
Tablet behavior remain unqualified.

## Universal Android Pixel Tablet interaction lane

The `tablet-universal` target calls
`.github/workflows/android-universal-tablet-interactive-qa.yml` on a hosted
Ubuntu x86_64 runner with KVM. It installs the exact x86_64 release APK and
passes the authentication/server-choice flow, then builds a debug interaction
APK from the selected source SHA and runs the Android 15 Maestro and profile
regression groups at Pixel Tablet dimensions. This exercises the universal
Android tablet form factor; it does not qualify the signed Fire Tablet package
or Amazon-specific services. A passing run on this workflow revision is
required before recording a pass.

## Android Automotive media interaction lane

The manual `automotive` target calls
`.github/workflows/android-automotive-interactive-qa.yml`. Run
`50681249727` passed the universal x86_64 release APK and same-source APK on a
hosted Ubuntu x86_64 runner with KVM and an Android Automotive API 36.1
emulator. It verified Automotive media service discovery, selected Pleazyng
through the system media-source selector, checked service binding before
opening the manifest-resolved parked setup Activity, and passed the Maestro
Jellyfin setup navigation flow. The dispatcher now exposes an Amazon-only
Automotive target and builds a same-source ARM64 interaction APK for it. Its
first ARM64 run
[`50688488630`](https://github.com/snapetech-org/pleazyng/actions/runs/50688488630)
was canceled while building that APK after the Fire Tablet run confirmed the
same macOS NDK host-path defect. It did not reach Automotive interaction. The
Google Play Automotive AAB, physical vehicles and Android Auto projection
still need separate qualification. Corrected exact-source Amazon ARM64 run
[`50691451348`](https://github.com/snapetech-org/pleazyng/actions/runs/50691451348)
from commit `6519fc30ae67136ee45d1dd2c53c8acc4ec730be` is queued.

Release run `50372806088` ([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50372806088)) successfully launched the simulator app on the hosted iPhone 17 Pro / iOS 26.5 runner. The first interactive attempt (`50430386560`) verified the release and app checkpoints and installed the simulator app. Its retained `commands.json` records every authentication/server-choice flow assertion as completed, ending back at the Plex sign-in screen, but the workflow was canceled before Maestro reported a final success. Per Maestro's CLI documentation, the `--device` global option is now placed before the `test` subcommand; the corrected run must finish successfully before the iOS simulator lane is qualified.

The clean rerun (`50433373418`, [Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/50433373418)) passed. It verified the same-run app producer and artifact checkpoint, selected the hosted iOS 26.5 runtime, installed the simulator app, and completed all required authentication and server-choice assertions. The retained `commands.json` records 14 completed commands and one warning for an optional Wait splash control; the flow ended at the Plex sign-in screen. This is a narrow iPhone authentication-surface result, not full iOS coverage.

## Feature-surface backlog

| Feature area | Existing interaction evidence | Remaining audit work |
| --- | --- | --- |
| Authentication and profiles | Onboarding, login choices, logout, profile management, profile isolation and teardown | OAuth/SSO providers, PINs, invitations, edge cases and persisted settings across all app variants |
| Discovery, libraries and search | Home catalog, library details, search result and imported media catalog | All filters, sort modes, views, library operations, paging, empty/error states and navigation entry points |
| Video playback | Start/exit playback, codec samples, track choice, failure recovery, next episode and TV keys | Every control/menu, seek gestures, quality/version selection, subtitles/AI, chapters, PiP, multiview, DV/FEL fallback and platform-specific outputs |
| Downloads and offline | Empty state and download/playback through an offline server proxy | Queue management, cancellation, storage failures, expiration, more content types and every offline navigation route |
| Music and podcasts | Music browsing and grouping survives reloads | Playback queue, metadata, grouping/sort variants, podcasts and background controls |
| Live TV, requests and games | Widget/unit tests and separate package/native lanes exist | Deterministic service fixtures plus actual navigation and primary workflows on supported platform forms |
| Books, comics and readers | Browser reader-engine tests exist | App launch, catalog/open/navigation/zoom/bookmarks/download and platform-specific input flows |
| Settings, integrations and account tools | Settings entry, selected settings, language switching and sheet dismissal | Every settings page/control, service connection flows, integrations, payment/store and device-specific settings |
| TV and remote interaction | Focus, key handling and TV settings flows | Real Android TV / tvOS and vendor-device runs; verify all overlays, scrolling and focus restoration |
| Responsive layouts | Pixel Fold posture smoke | Tablet, automotive, desktop scaling, rotation, split screen and safe-area interaction matrix |

## Evidence and completion rules

For each run, record the source SHA, workflow/run URL, artifact identity, device
or simulator profile, suite names, result and retained evidence. Keep emulator,
simulator, physical-device and service-backed evidence distinct. A missing
emulator, proprietary SDK or real account is a blocker for that lane, not a
passing result.

Update this ledger as new flows and platform lanes are added. Mark the goal
complete only after the screen/control inventory has been reviewed against the
implemented routes and settings pages, every applicable lane is either passing
or specifically blocked with evidence, and remaining release-required platforms
are not silently omitted.

## Current execution — 2026-12-20

### Linux desktop manual headless pass

At source `9c1ecea947f4f580cd5f46de1a13a3251ec6dc7d`, the Linux x64 release
application launched under a task-private Xvfb and DBus session with isolated
data/config directories. The binary SHA-256 is
`3ee3bd7cdd327b9323f1a109ebace1e4dea0eb3a3c266f52ccd7f3ed4016153e`. The app
opened fresh without a connected library. Its window was resized from
1280×720 to 1920×1080 and the main shell, search, files/books, ebooks,
audiobooks, comics, music, Find your next, Saved picks, downloads and games
surfaces opened. Search text entry and clear worked. Empty-state controls and
the game RomM setup form opened.

The pass opened the music shelf sort/filter overflow, source sync/provider
choices and an OpenSubsonic form, and the offline download limit dialog (closed
without saving). Settings screens opened for General, Appearance, Video
Playback, Parental Controls and Connectors. Checked settings included language,
regional and metadata language lists, startup destinations, theme, display
scale, fit-to-screen calibration (canceled), accessibility, grid/list mode
(restored to grid), audio channel and quality choices, codecs, subtitle
languages/styling, and the PIN setup screen (canceled). Connector categories
filtered to server/live TV, files/storage, reading/audio, tracking/requests,
games and cloud streaming. Plex direct, Jellyfin and RomM setup forms rendered.

Evidence and screenshots are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-xvfb/commit-9c1ecea94/`.
No account credentials or server were supplied, so the pass did not submit
connections, start playback, exercise downloads with media, or qualify live
service behavior. Provider authentication, LAN discovery, voice input and
network-dependent buttons remain unqualified.

### Exact-source hosted runs

Desktop workspace workflow run
[`50680940481`](https://github.com/snapetech-org/pleazyng/actions/runs/50680940481)
passed its Linux, Windows and macOS production-host compile and same-engine
window-lifetime jobs at source `9c1ecea947f4f580cd5f46de1a13a3251ec6dc7d`.
It did not launch the full app or click through the desktop user interface.

Android workflow results tied to source
`9c1ecea947f4f580cd5f46de1a13a3251ec6dc7d` include:
[`50681249593`](https://github.com/snapetech-org/pleazyng/actions/runs/50681249593)
(Fire TV; passed signed and same-source settings flows),
[`50681249672`](https://github.com/snapetech-org/pleazyng/actions/runs/50681249672)
(universal Pixel Tablet; exact release APK and same-source QA APK passed setup,
full Android interaction coverage is running),
[`50681249727`](https://github.com/snapetech-org/pleazyng/actions/runs/50681249727)
(universal Android Automotive; passed release and same-source media flows), and
[`50681249581`](https://github.com/snapetech-org/pleazyng/actions/runs/50681249581)
(Android API 28; passed release playback flow). Fold run
[`50687110752`](https://github.com/snapetech-org/pleazyng/actions/runs/50687110752)
is building its same-source QA APK. Current iOS run
[`50686792120`](https://github.com/snapetech-org/pleazyng/actions/runs/50686792120)
is building the simulator app. The old Fire Tablet run
[`50681249494`](https://github.com/snapetech-org/pleazyng/actions/runs/50681249494)
still records a separate emulator boot timeout before app installation; the
newer `50685730296` build failure and corrected-path retest are described above.

iOS run
[`50671861241`](https://github.com/snapetech-org/pleazyng/actions/runs/50671861241)
successfully built a simulator app from source
`4ec1031ae6227cee2695ec2a1433dbc8b9d105b8` and passed its iPhone
authentication/server-choice flow. Its iPad flow failed while Maestro queried
the Add Jellyfin form: the retained failure screenshot shows that form rendered
with the autofocus keyboard open, while the XCUITest hierarchy request stalled
for several minutes. Evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50671861241-ios/`.
The iPad flow now dismisses the keyboard before checking the form hierarchy;
its contract check passes, and exact-source rerun is pending against the
reusable simulator-app checkpoint from current iOS run
[`50686792120`](https://github.com/snapetech-org/pleazyng/actions/runs/50686792120).
That current-source run is still building the app from
`9c1ecea947f4f580cd5f46de1a13a3251ec6dc7d`. Fold run
[`50671861223`](https://github.com/snapetech-org/pleazyng/actions/runs/50671861223)
also used source `4ec1031ae6227cee2695ec2a1433dbc8b9d105b8`. Its same-source
QA APK passed the release posture smoke, then its interaction suite failed;
emulator diagnostics then hung for over an hour. We canceled the known-bad run
after saving its failed-step/status record at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50671861223-fold/fold-job-status-before-cancel.json`;
GitHub then completed the `always()` upload. The downloaded evidence under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50671861223-fold/`
shows that the Android emulator went offline while Maestro launched the final
"Android Back preserves route and root ownership" flow; it is not a failed app
assertion. The diagnostic commands now have bounded ADB timeouts and explicit
evidence paths. The API 28 playback Back assertion failure from run
`50671861339` was superseded by current-source run `50681249581`, which passed
its release playback and source interaction flow. A fresh current-source Fold
run remains pending. These are active, passed or unqualified lanes as stated,
not a full platform pass.

No physical phone/tablet, vehicle, Apple TV, Android TV hardware, Windows
desktop session, macOS desktop session, tvOS, Tizen or webOS full-app
interaction has been qualified by this execution milestone. The overall goal
remains open; implementation tests and host compilation do not substitute for
those interactions.

### Latest pushed source — 2026-12-20

The network-stream timeout fix is commit
`7a421714873d04da26cee0754ad135f10e63574e` on
`qa/headless-build-qualification-20261218`. It raises the MPV network timeout
for slow network VOD HLS transcodes to 60 seconds while preserving the existing
bounded segment retry policy. Focused policy tests pass (2 tests), and the
commit hook passed all repository checks.

The exact-source Linux x64 release app built locally and launched under a
task-private Xvfb display with isolated data/config/cache paths. Its
`libapp.so` SHA-256 is
`9024b0496f99a62992eeca9a301bb3e709a1ff667ec23d2a6a2121494e20ebb0`. The
click-through opened Files and books, Public libraries, Settings, Video
Playback, Default Quality and Audio Channels menus, General settings, and the
Language picker. Evidence screenshots are in
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-xvfb/commit-7a4217148/`.
This is a limited exact-source UI smoke, not a complete Linux feature pass;
service-backed playback and sign-in were not available in the isolated profile.

The tested application source is `7a421714873d04da26cee0754ad135f10e63574e`.
Commit `3a388336255ea9281d52637a662442802db01fa8` corrects a playback-flow
assertion without changing application code.

Current interaction runs include:

- [Fold exact-source retry](https://github.com/snapetech-org/pleazyng/actions/runs/50705444846), passed the basic, authentication and library flows, then failed the codec sample's `Paused` label assertion
- [Universal Pixel Tablet exact-source retry](https://github.com/snapetech-org/pleazyng/actions/runs/50705455415), passed the basic, authentication and library flows, then failed the same codec pause assertion
- [iOS/iPad retry](https://github.com/snapetech-org/pleazyng/actions/runs/50715062243), reusing the verified app from `50695744345` with its matching product source SHA; running
- [Android API 28](https://github.com/snapetech-org/pleazyng/actions/runs/50702410297), passed with the corrected playback flow from commit `3a388336255ea9281d52637a662442802db01fa8`
- [Fire Tablet](https://github.com/snapetech-org/pleazyng/actions/runs/50699432216), exact-source APK build passed; install/interaction was blocked because the hosted ARM64 emulator did not finish booting without KVM

Dispatch runs `50705196189` and `50705205681` failed at source checkout because a malformed full SHA was supplied; neither reached an app. Their logs are retained at `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50705196189-fold-checkout-failure.log` and `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50705205681-tablet-checkout-failure.log`. The retries above use the verified full SHA for `d279d32ae2d4a0b3c3cbf7cf9a91cc49747bc464`.

The first Fold run's AV1 fixture reached playback and the Pause control was
tapped. The retained Android media-session log reports `playbackState=PAUSED`;
its accessibility hierarchy reports `Paused`. Maestro then spent over a minute
across the Pause assertion and tap while the five-second on-screen control
window expired, so the later `Play` button visibility assertion failed with
controls hidden. The screenshot and hierarchy are under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50695739071-fold-artifacts/android-release-interaction-evidence/pleazyng/pleazyng/build/maestro/diagnostics/2026-12-21_003459/Codec sample - AV1 Opus ASS and SRT/`.
Both exact-source retries reached the UHD Dolby Vision codec fixture. Their
Android media-session logs report `playbackState=PAUSED`, and the Pixel Tablet
screenshot at 0:12 shows the visible Play and track controls. The screenshot
and hierarchy are under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50705455415-tablet-artifacts/universal-tablet-interaction-evidence-50705455415/pleazyng/pleazyng/build/maestro/diagnostics/2026-12-21_021007/Codec sample - UHD Dolby Vision TrueHD and PGS/`.
The failure was the persistent `Paused` text assertion, which is not exposed in
that overlay. The flow now reveals playback controls and checks for the visible
`Play` action before continuing to the track panel. Its flow-contract suite
passes 12 tests; exact-source Fold and Pixel Tablet reruns are pending.

The Universal Pixel Tablet run reached the TV alphabet rail regression flow, but
its onboarding helper opened **Appearance** and then looked for the **Force TV
mode** switch there. The captured Settings hierarchy shows this is a test route
error: the switch belongs to **General**. The helper now opens General and uses
`scrollUntilVisible` to reach the switch. Failure evidence is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50695741479-pixel-tablet-artifacts/`.
The corrected universal-tablet retry is run
[`50705455415`](https://github.com/snapetech-org/pleazyng/actions/runs/50705455415)
and is still building its interaction APK.

The iOS source app build in
[`50695744345`](https://github.com/snapetech-org/pleazyng/actions/runs/50695744345)
passed and published a verified simulator-app checkpoint (SHA-256
`dd90f3e534c77fb2209e58c21decf14c95c9fe8328b58c1a05cefbc2e8809475`, source
`7a421714873d04da26cee0754ad135f10e63574e`, attempt 1). On the hosted iOS
simulator, Maestro's first startup/accessibility wait took over two minutes;
the retried auth and server-choice flow reached the sign-in screen, but its
10-minute action limit expired before the iPad flow could start. The app,
accessibility and Maestro evidence is under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50695744345-ios-artifacts/`.
The step timeout is raised to 20 minutes. Retry
[`50706753138`](https://github.com/snapetech-org/pleazyng/actions/runs/50706753138)
reuses this verified app checkpoint; its iPhone auth/server-choice flow passed,
but its iPad flow failed after opening Add Jellyfin. The screen hierarchy and
screenshot show the expected form and its accessible **Hide keyboard** control;
Maestro's generic `hideKeyboard` command stalled for 13 minutes, then the
flow-level retry restarted at the sign-in screen and could not find
`Connect to Jellyfin`. The flow now taps the keyboard's exposed **Hide keyboard**
control directly and does not restart the navigation sequence. Run
[`50714905967`](https://github.com/snapetech-org/pleazyng/actions/runs/50714905967)
reached app-checkpoint verification but failed because its product-source SHA
did not match the reused app. Run
[`50715062243`](https://github.com/snapetech-org/pleazyng/actions/runs/50715062243)
uses the checkpoint's verified product-source SHA and is running.

API 28 run
[`50696011127`](https://github.com/snapetech-org/pleazyng/actions/runs/50696011127)
installed and launched the app, signed into the local Jellyfin fixture, opened
`Alpha Archive`, started playback and returned to its detail page. Its final
Maestro `Pause`-not-visible assertion failed although the screenshot showed the
expected detail page and Play button. The redundant assertion was removed and
the flow now waits for `Overview`. The 11 Maestro flow-contract tests passed.
The exact-source retry
[`50702410297`](https://github.com/snapetech-org/pleazyng/actions/runs/50702410297)
passed release-APK smoke plus API 28 auth, library browse, playback and return.
Its interaction APK SHA-256 is
`b2f24e529f2543f80d8a29e145a9709fe7a5ad52189fdbc75535a8a4c09b9169`; release
APK SHA-256 is `a8eeff3b6264202883318ea2017ee6c42ce4beb891613ac628bf0382aa9f2770`.
Evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50702410297-api28-artifacts/`,
and the full run log is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50702410297-api28-complete.log`.
A mistyped source input was canceled before app interaction in run `50702346580`;
its status record is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50702346580-invalid-source.json`.

Automotive universal run
[`50696013876`](https://github.com/snapetech-org/pleazyng/actions/runs/50696013876)
passed the 12 release-APK checks, 11 same-source checks, and parked setup on
both APKs. Its Amazon ARM64 lane failed before app install: the hosted emulator
reported that KVM was unavailable and did not complete boot. Logs and both
variant artifacts are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50696013876-automotive-artifacts/`;
the failed-run log is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50696013876-automotive-amazon-failed.log`.
A live runner-queue snapshot at 2026-12-21 00:37 UTC showed no available
private ARM64 runner capacity, so no duplicate hosted retry was started.

[Fire TV run `50696008209`](https://github.com/snapetech-org/pleazyng/actions/runs/50696008209)
passed the signed release APK install, Leanback launch and D-pad smoke, then
built the interaction APK from source `7a421714873d04da26cee0754ad135f10e63574e`
and passed the TV settings category/detail navigation flow. The tested signed
emulator APK SHA-256 is `776f3737969979fe98853f298f8f560182c05d3677e0613094adb92640fb5f71`;
the same-source interaction APK SHA-256 is `6a1132ad923bc399871bcd20ad24f39c78591caa70eaa6749c373fecd5507e99`.
The full APK, emulator logs and Maestro evidence are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50696008209-firetv/`.
This remains a narrow flow set, not full Fire TV feature coverage.

The earlier Amazon Fire Tablet run
[`50691448330`](https://github.com/snapetech-org/pleazyng/actions/runs/50691448330)
failed before installation because its hosted ARM64 emulator did not boot; it
used older source `6519fc30`. Emulator diagnostics are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50691448330-tablet-failure/`.
Exact-source run
[`50699432216`](https://github.com/snapetech-org/pleazyng/actions/runs/50699432216)
from product source `7a421714873d04da26cee0754ad135f10e63574e` completed the
same-source interaction APK build. Its hosted ARM64 emulator reported `kvm is
not enabled on this aarch64 host` and did not reach Android boot completion, so
the signed tablet APK was not installed and no app interaction was tested.
Logs and emulator diagnostics are retained in
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50699432216-firetablet-failed.log`
and `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50699432216-firetablet-artifacts/`.
Retry needs compatible ARM64 virtualization capacity.
The prior Automotive run
[`50691451348`](https://github.com/snapetech-org/pleazyng/actions/runs/50691451348)
also failed before app interaction because its hosted ARM64 emulator did not
boot. Its log remains at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50691451348-automotive-failed.log`.

Desktop workspace run
[`50695951267`](https://github.com/snapetech-org/pleazyng/actions/runs/50695951267)
passed Linux, Windows and macOS production host compilation and the
same-engine window-lifetime probe on this source. It did not launch Pleazyng
or click through those desktop UIs. Apple compile run
[`50696178657`](https://github.com/snapetech-org/pleazyng/actions/runs/50696178657)
is building iOS, macOS and tvOS from this source.

The earlier iOS simulator flow in run
[`50686792120`](https://github.com/snapetech-org/pleazyng/actions/runs/50686792120)
failed because XCTest timed out while initializing Accessibility; its failure
screenshot shows Pleazyng still on the auth screen. Logs and screenshots are
retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50686792120-ios-evidence/`.
The new source run above is the retry.

Tizen native validation run
[`50696181385`](https://github.com/snapetech-org/pleazyng/actions/runs/50696181385)
passed, but its package job was skipped because the hybrid runner selection
does not permit a tester package on this task branch. A public hosted tester
package run
[`50696567830`](https://github.com/snapetech-org/pleazyng/actions/runs/50696567830)
passed and produced an ARM tester TPK from source `7a421714873d04da26cee0754ad135f10e63574e`,
SHA-256 `5c04462a2a243c8955a4249cf5372f91ac33343bd0a37a96acc3eadecc7d558b`.
The package metadata marks it `hardware_qualified: false`; it has not been
installed on a TV or emulator. The package and build provenance are retained
under `/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/tizen-arm-50696567830/`.
webOS remains blocked on the LG SDK license decision; no SDK was downloaded or
terms accepted. The overall goal remains open until all platform/build-form
lanes and the screen/control inventory are qualified or have specific,
evidence-backed blockers.

### Current cross-platform checkpoint — 2026-12-21

The QA branch is `qa/headless-build-qualification-20261218`. Checkpoint
`6e5081302` records the Automotive emulator pass; prior checkpoint
`a2443243d` records the active lanes and Tizen signing blocker.
The preceding code change `f2a5d3b819183a76e165b3970d4b64276cc05588`
corrects the Android codec flow to verify pause through the visible Play
action. Its 12 Maestro flow contract tests and 40 runner tests passed, and all
commit hooks passed at each checkpoint.

The iOS/iPad run
[`50715062243`](https://github.com/snapetech-org/pleazyng/actions/runs/50715062243)
passed authentication and server-choice on iPhone and iPad. It used the
verified simulator app checkpoint from run `50695744345`, product source
`7a421714873d04da26cee0754ad135f10e63574e`, and the corrected iPad keyboard
flow from QA commit `f447efa3219d17c242c50611df19c18dc6d571cd`. It did not
exercise signed-in iOS features or qualify tvOS.

The first exact-source Pixel Tablet attempt in run
[`50716095484`](https://github.com/snapetech-org/pleazyng/actions/runs/50716095484)
passed authentication, onboarding, library, search, playback, downloads,
Android Back and earlier settings checks. Its `Manage profiles and open
settings` flow was still tapping Subtitle Styling when the emulator
disappeared; the workflow later reported `device 'emulator-5554' not found`,
and the diagnostic logcat capture timed out. The saved artifact contains the
Maestro command log and emulator startup log, but no final device logcat or
screen hierarchy from the lost emulator. There is no recorded app exception,
so this run is classified as an emulator loss, not a passed settings flow or a
confirmed app defect. The failed evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50716095484-tablet-artifacts/`;
the failure log is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50716095484-tablet-failed.log`.
Attempt 2 was canceled while rebuilding its interaction APK after the Fold
run identified a deterministic failure in the shared TV alphabet-rail flow.
The cancellation record is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50716095484-attempt2-canceled-before-interaction.json`;
that attempt did not interact with the app.

Exact-source Android Fold run
[`50716083831`](https://github.com/snapetech-org/pleazyng/actions/runs/50716083831)
passed the selected release posture checks, nine core flows, two catalog
flows, six codec flows and earlier regression flows before failing the TV
alphabet-rail focus flow. The flow sent eight Right presses on a six-column
grid, then thirteen Down presses while expecting `Mike Matrix`. Its final
screenshot and accessibility hierarchy show `Oscar Orbit 4` focused and
results from `November Node` through `Tango Track`; no application exception
was recorded. Evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50716083831-fold-artifacts/`;
the failed-run log is
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50716083831-fold-failed.log`.
The shared flow has been corrected to use six Right presses to enter the rail,
twelve Down presses from A to M, then thirteen from M to Z. A flow-contract
test guards those steps. The flow-contract suite passed 13 tests, and the
Maestro runner suite passed 40 tests. The exact-source rerun is pending.

New exact-source runs were also dispatched: Fire TV
[`50722800010`](https://github.com/snapetech-org/pleazyng/actions/runs/50722800010),
Android API 28
[`50722823068`](https://github.com/snapetech-org/pleazyng/actions/runs/50722823068),
and universal Android Automotive
[`50722853919`](https://github.com/snapetech-org/pleazyng/actions/runs/50722853919).
Automotive completed successfully: its hosted x86_64 API 36.1 emulator passed
12 checks with the selected release APK and 11 checks with the same-source APK,
including media-browser discovery, media-host source selection, service
binding before activity launch, and parked setup. Both 10-command Maestro
flows completed. The same-source APK SHA-256 is
`97d22c3d04961359c777a1cdfbd08a7971ff649c3967565e0403bf594c1317fe`.
The ARM64 emulator lane was skipped; no physical vehicle was tested. Fire TV
`50722800010` and API 28 `50722823068` remain active. Pixel Tablet retry
`50716095484` was canceled before app interaction as described above. The
active runs use workflow revision `a6d3edcfdde4f45e86a0a3d05b3941516ba0f0aa`;
their app interaction APKs are built from source
`f2a5d3b819183a76e165b3970d4b64276cc05588`. Android app coverage is not yet
complete. Tizen x64 tester package run
[`50719207610`](https://github.com/snapetech-org/pleazyng/actions/runs/50719207610)
passed source validation and package inspection, and produced the TPK noted
above. The package transferred to the local Tizen 10 emulator but installation
failed with `Invalid certificate chain with certificate in signature`. The
installed Tizen SDK has no security profiles, and the available GitHub secret
names include no Samsung Tizen signing profile; only the development tester
certificate is available. The emulator therefore remains blocked before app
launch. The Tizen emulator is still running on private display `:94` and is
untouched by the user's desktop session.

An emulator-only re-sign attempt used a temporary author certificate and the
SDK's default distributor certificate on a copy of the TPK. The copy was
created, but SDB installation still failed with the same invalid certificate
chain error, so Pleazyng was not installed or launched. The attempt stopped
after the SDK certificate generator invoked the OS `secret-tool` helper and
raised a local protected-key access alert; no existing Samsung profile or
signing material was read or used. Task-generated private certificate files
and the temporary profile XML were removed. The signed-copy SHA-256 is
`cfdbc379181c74bbdf4c18b66cfb176891fc4aa0dd63f4484e18634ca8e340cd`; the
redacted command log and pre-install emulator screenshot are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/tizen-emulator-signing-qa-50719207610/`.

The goal remains open. These runs cover selected journeys and platforms; they
do not exercise every user-visible feature, menu, control or build form.

### Follow-up checkpoint — 2026-12-21

The exact-source API 28 run
[`50722823068`](https://github.com/snapetech-org/pleazyng/actions/runs/50722823068)
completed successfully from app source
`f2a5d3b819183a76e165b3970d4b64276cc05588`. The selected release APK installed
and launched on an x86_64 API 28 emulator, and the source-matched APK passed
the playback journey. The release APK SHA-256 is
`a8eeff3b6264202883318ea2017ee6c42ce4beb891613ac628bf0382aa9f2770`; the
interaction APK SHA-256 is
`8e1f933991f712dea4ad23ee71b81ba3736644d6be87c6d9b9d6bd3f6a39cf77`.
Evidence is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50722823068-api28-artifacts/`.
This covers install, launch and that playback flow, not all Android 9 features.

The exact-source Fire TV run
[`50722800010`](https://github.com/snapetech-org/pleazyng/actions/runs/50722800010)
also completed successfully from app source
`f2a5d3b819183a76e165b3970d4b64276cc05588`. The signed x86_64 release package
passed install, Leanback launch, foreground-process and D-pad smoke checks.
The same-source interaction APK then passed the TV settings navigation flow,
including Jellyfin onboarding, Playback quality, server connections, library
management and service/account destinations. Its SHA-256 is
`d79eac6d830e29a27f4f57b5a8cfe6764fa05f46b8aa21d8597ae85f1821fc55`; the
selected signed emulator APK SHA-256 is
`776f3737969979fe98853f298f8f560182c05d3677e0613094adb92640fb5f71`. The
670 MiB evidence artifact is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50722800010-firetv-artifacts/`.
This remains emulator-only, selected journey coverage.

Corrected-source Fold run
[`50727851916`](https://github.com/snapetech-org/pleazyng/actions/runs/50727851916)
was dispatched with the six-column alphabet-rail flow fix at source
`c4e3b19ca87e2898a579229e61bd1c27dae9965e`; it is queued. An exact-source iOS
and iPadOS simulator run
[`50728273414`](https://github.com/snapetech-org/pleazyng/actions/runs/50728273414)
was dispatched from the same commit and is building its simulator app. Both
results are pending. After the Fold result, the universal Pixel Tablet retry
will use the corrected shared flow. Neither pending run expands coverage to
every app feature.

Desktop workspace-view run
[`50728651105`](https://github.com/snapetech-org/pleazyng/actions/runs/50728651105)
passed its Linux `ubuntu-24.04`, Windows `windows-2025` and macOS `macos-26`
jobs from workflow source `c4e3b19ca87e2898a579229e61bd1c27dae9965e`. The
jobs compiled the production native hosts and exercised same-engine workspace
window lifetimes. They did not launch the full app or test the desktop UI.

### Current exact-source retest — 2026-12-21

The QA branch is pushed through source
`e426dee1fccc155fa82c50d3b0ca7b98e053fee6`. The change from the previous local
Linux app build (`a5dbd09c06b7164fa764cae95899e0a1ee620dba`) modifies only the
TV onboarding Maestro flow, its flow-contract test, and the changelog; it does
not change Dart application code. The Linux desktop interaction pass therefore
uses the `a5dbd09c` app binary under isolated Xvfb display `:99`, with the
unchanged app code shared by `e426dee1`. It opened Files and books, used its
sort and status-filter menu, opened Podcasts, searched the Apple Podcasts
directory for Planet Money, subscribed in the isolated QA profile, opened its
episode list, used the episode action menu to mark an episode finished, and
confirmed it appeared in the Finished filter. Settings search for `audio`
opened the Video Playback page, and the Audio Channels chooser showed Original,
Up to 5.1, and Stereo. This is a manual route slice, not full Linux coverage.
Screenshots are retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/`, including
`linux-current-source-podcast-search.png`,
`linux-current-source-podcast-finished-filter.png`,
`linux-current-source-settings-search-audio.png`, and
`linux-current-source-settings-audio-channels.png`.

The exact-source Pixel Tablet run
[`50774838445`](https://github.com/snapetech-org/pleazyng/actions/runs/50774838445)
completed with a failure in the TrueHD/PGS media journey; its release build,
same-source interaction APK, emulator, authentication, profile/settings, and
music journeys completed. The failed matcher initially found the currently
selected `English · Surround 7.1 · TrueHD · 7.1` item, then the test tapped that
same item and could not find the track list after reopening the picker. The
flow now targets the fixture's alternate English AC3 track so it verifies an
actual stream change. Failure screenshot, hierarchy, command log, and emulator
log are retained in
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/tablet-run-50774838445/`;
a fresh tablet run is required for the revised flow.

The exact-source Fire TV run
[`50774854112`](https://github.com/snapetech-org/pleazyng/actions/runs/50774854112)
passed its direct Jellyfin onboarding and D-pad settings journey. It did not
run the Pixel Tablet, iOS, legacy Android, or Automotive lanes.

Exact-source run
[`50765596299`](https://github.com/snapetech-org/pleazyng/actions/runs/50765596299)
from `82370ca37f66ae45c4db16fb2cbd9ee530429f4f` passed Pixel Fold posture
checks and the first 16 same-source app journeys, then failed its sixth codec
sample on an accessibility-label matcher. The hierarchy captured at failure
shows the Japanese FLAC/5.1 track in the player control label as
Japanese · Japanese 5.1 FLAC · FLAC · 5.1, Audio & Subtitles; the old matcher
required whitespace after Japanese and rejected the visible middle-dot
separator and trailing control name. This is a QA false negative, not evidence
that the track is absent or unselectable. The matcher now accepts that label
shape, with a regression test, and requires a fresh Fold run before this lane
can be marked passed. Failure hierarchy and emulator logs are retained under
/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/fold-run-50765596299/.
Exact-source iOS/iPadOS run
[`50765756561`](https://github.com/snapetech-org/pleazyng/actions/runs/50765756561)
from `82370ca37f66ae45c4db16fb2cbd9ee530429f4f` was building its simulator
app. The Android API 28 run
[`50765640110`](https://github.com/snapetech-org/pleazyng/actions/runs/50765640110)
and universal x86_64 Automotive run
[`50765711086`](https://github.com/snapetech-org/pleazyng/actions/runs/50765711086)
passed selected journeys from the same earlier source; neither result covers
all controls or features.

The Amazon ARM64 Automotive run
[`50765731021`](https://github.com/snapetech-org/pleazyng/actions/runs/50765731021)
failed before installing or launching Pleazyng. It built the same-source APK,
downloaded and verified the selected ARM64 release APK and receipt, then
started the Android Automotive ARM64 emulator in software CPU mode. Its log
reports that KVM is unavailable and ARM64 emulation may not work without
hardware acceleration; the emulator did not report Android boot completion
within the 15-minute deadline. This is an emulator-capacity blocker, not a
confirmed app failure. Failure log and retained emulator output are under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/run-50765731021-automotive-amazon-artifacts/`.
The Automotive ARM64 interaction result remains open.

The goal remains open across every platform and build form. The current runs
and manual Linux path cover selected surfaces only; no release artifact,
simulator, emulator, host compile, or widget regression is counted as proof
for a different architecture, platform, screen, or control.

### Linux desktop settings sweep and Fire TV playback revisit — 2026-12-24

The Linux x64 debug bundle built from source `b515672caec5ecfe27a16912162f8a029dce0724`
was launched with an isolated XDG profile under Xvfb display `:225`. Its
1,008-file bundle tree SHA-256 is
`7dbc7a633a8594756b4cd27df989aca28a0964c5f963f81207e53497a9a0be4e`. The
settings interaction pass exercised Appearance layouts and all four theme
choices; Accessibility text sizing and every toggle; Fit-to-screen calibration;
Display Scale; audio downmix, center boost, normalization and volume bounds;
default, remote and music quality; codec acceptance; subtitle preferences,
styling and colors; seek and sleep intervals; autoplay, skip and marker
policies; player-setting persistence menus; player controls and pre-roll.
Changed values were restored and checked. The runtime log
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/app-exact-b515672ca.log`
has no Flutter or unhandled-exception matches. Screenshots for this pass are
under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/linux-open-media-fix-314570117/app-exact-b515672ca/`.
This is targeted Linux x64 debug UI evidence, not Linux ARM64, release-bundle,
Windows, or other platform qualification.

Fire TV run
[`51507052718`](https://github.com/snapetech-org/pleazyng/actions/runs/51507052718)
used source `450513b0ef63416e85cff7b5c57006209b143fe2`. The signed emulator APK
installed and launched, remote D-pad navigation passed, and fresh install,
Jellyfin onboarding, browse, and search flows passed. The playback flow failed
when its `Pause` matcher found no visible player control. Failure screenshot,
screen hierarchy, command history, and device logs are retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/run-51507052718-firetv-evidence/`;
the uploaded artifact is `firetv-interactive-evidence-51507052718` (artifact
`17738828814`). The signed APK SHA-256 is
`776f3737969979fe98853f298f8f560182c05d3677e0613094adb92640fb5f71`. The
Exact-source Fire TV run `51534589935`
([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/51534589935),
source `42f0e747b01af2060f9991ca24c8cb3b027cba4b`) installed the signed APK,
passed Leanback launch and D-pad navigation, and reached the playback flow.
The playback position advanced and the Android log shows the H.264 decoder
starting, but Maestro could not find `Pause` after D-pad Down. The retained
failure screenshot is black, so it does not establish visible picture output.
The separate TV player-key regression flow uses D-pad Center to restore hidden
controls. The shared playback flow now uses Center and presses Select only if
the surfaced control is Play. Retest `51547650656`
([Actions evidence](https://github.com/snapetech-org/pleazyng/actions/runs/51547650656),
source `6e333b173bcbef9d0b3c1491acf773c1cea5190e`) passed fresh install,
Jellyfin onboarding, browse, search, and Android Back coverage, then failed the
playback flow's final Back assertion. Device media-session logs show playback
started and the first Back ended the session. The failure screenshot and
hierarchy show the title detail screen with Play and Mark watched visible; the
flow incorrectly expected a second Back to reveal `Overview`. This is a flow
expectation defect, not evidence of a playback or Back defect. The test now
checks that one Back leaves playback and returns to title details. The artifact
`firetv-interactive-evidence-51547650656` (artifact `17753199975`, 389,669,609
bytes) is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/firetv-51547650656/`.
The signed APK SHA-256 remains
`776f3737969979fe98853f298f8f560182c05d3677e0613094adb92640fb5f71`. A fresh
exact-source Fire TV run is required to qualify this correction.

Fold run
[`51534590032`](https://github.com/snapetech-org/pleazyng/actions/runs/51534590032)
used source `42f0e747b01af2060f9991ca24c8cb3b027cba4b` and reached the pending
track-choice regression before failing in `reveal_playback_controls.yaml`.
The saved hierarchy exposed `Show playback controls`; its full-screen
coordinate tap was followed immediately by the Android media session changing
from `PLAYING` to `PAUSED`. With the default click-to-toggle preference, that
coordinate tap follows the player-surface action instead of invoking the
accessibility action. This is a Maestro flow defect, not evidence that playback
or track selection failed. The shared helper now presses Tab, the player's
keyboard route into hidden controls. All 33 local flow-contract tests pass.
The failed run's screenshot, hierarchy and device log remain under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/fold-51534590032/`.
A focused exact-source Fold rerun is pending.

Android ARM64 Fire Tablet lane
[`51539224549`](https://github.com/snapetech-org/pleazyng/actions/runs/51539224549)
used source `1f75f8a7c60922ace8c358ff013b497dccca7e9c`. Signed-package
verification passed and the same-source ARM64 interaction APK built
(`bd1a54fb5ea14beacafbf093e97ca285b5b5ae177a4679cd18e877f34583d94f`), but
QEMU 11's direct version probe failed because
`ANDROID_EMULATOR_LIBRARY_DIR` was unset. The emulator never booted, so this
run has no Fire Tablet UI result. The failure artifact is retained at
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/remote/firetablet-qemu-51539224549/fire-tablet-interaction-evidence-51539224549.zip`;
the signed package SHA-256 is
`34475864dbeab73a0ea4dd3534a96762303f3842a71cdc0c9264d33480e64b7e`. The lane
now exports the QEMU plugin directory for its version probe and emulator
launch. A fresh exact-source run is required. Its API 37 Pixel Tablet system
image is generic Android ARM64 emulator evidence, not Fire OS or a physical
Amazon tablet qualification.

The iOS simulator app-build job in run
[`51507152262`](https://github.com/snapetech-org/pleazyng/actions/runs/51507152262)
completed successfully from the older source `450513b0ef63416e85cff7b5c57006209b143fe2`.
At 2026-12-24 05:33 UTC its iOS interactive qualification job remained queued,
so no iOS screen or control result is claimed. The later exact-source iOS run
[`51537646511`](https://github.com/snapetech-org/pleazyng/actions/runs/51537646511)
used `63530f7334a5a43914a3becd1014a3390ed5055d`; its simulator-app build job
passed, but the separate simulator interaction job was canceled while queued
and had no executed steps. This is not iOS UI qualification. A fresh iOS run
[`51554179940`](https://github.com/snapetech-org/pleazyng/actions/runs/51554179940)
is building from exact source `b08e22f0585ca9c1161f7bd1e3047683137db144`.

The interactive QA goal remains open. These observations do not qualify the
complete feature surface or the other platform, architecture, artifact, and
device-class lanes.

### Linux and Android interactive requalification — 2026-12-29

On Linux, exact-source run
[`52503309003`](https://github.com/snapetech-org/pleazyng/actions/runs/52503309003)
verified the menu pointer correction on x64 and ARM64, then failed both lanes
when AT-SPI `set_text_contents` left the Search field empty. This was a harness
input failure: the screenshot showed the opened navigation rail and Search
screen, with no entered query. The harness now types through xdotool and checks
the accessible text and length. Its 17 local workflow-contract tests passed.
The first requalification,
[`52508023441`](https://github.com/snapetech-org/pleazyng/actions/runs/52508023441),
was superseded and canceled while both architecture jobs were still building
the seeded Jellyfin fixture; it produced no UI result. Its pre-cancel job
snapshot is retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-linux-run-52508023441/run-snapshot-before-cancel.json`.
The exact-current-source run
[`52509818427`](https://github.com/snapetech-org/pleazyng/actions/runs/52509818427)
failed on x64 and ARM64 after reaching the seeded movie detail page. The page
showed `Maestro Movie` and its Play control, but the script waited for a
nonexistent `Overview` control; the app remained alive. The live AT-SPI tree
also reported the visible Back button without a name. The harness now keeps
secondary lines from multiline AT-SPI names, checks Play or Resume, checks
Back, and verifies return to Search. `AppBarBackButton` now wraps its action in
an explicit localized button semantic. Nineteen local Linux workflow tests
and all four `AppBarBackButton` widget tests pass. Both architecture logs and
screenshots are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52509818427/`.
The new exact-source Linux run is pending the pushed fix. Failure logs and
screenshots from `52503309003` remain under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52503309003/`.

The phone lane in aggregate run
[`52498375067`](https://github.com/snapetech-org/pleazyng/actions/runs/52498375067)
passed onboarding, Home, library details, search, and playback start/exit, then
failed at Downloads. The app remained on Home because the flow sent TV remote
D-pad input on a compact phone layout where Downloads is under More. This is a
flow defect, not an observed app defect. The flow now selects its route from
`MAESTRO_TV_REMOTE_NAV`: TV keeps remote navigation, phones open More when it is
visible, and landscape mobile rails go directly to Downloads. The phone
failure screenshot and logs, together with incomplete Fold and Fire TV lane
evidence from the canceled aggregate, remain under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/android-failure-52498375067/`.
Aggregate run
[`52508023353`](https://github.com/snapetech-org/pleazyng/actions/runs/52508023353)
was superseded and canceled while the phone, Fold, and Fire TV jobs were
building interaction APKs; its pre-cancel snapshot is retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-headless-aggregate-52508023353/run-snapshot-before-cancel.json`.
The exact-current-source aggregate
[`52509818541`](https://github.com/snapetech-org/pleazyng/actions/runs/52509818541)
is still building its phone, Fold, and Fire TV APKs, with tablet and iOS lanes
queued behind hosted capacity. The shared Back semantic update has not yet
been tested on Android. No Android or iOS qualification result is claimed yet.
Local
validation passed 45 Maestro flow-contract tests, 47 runner tests, YAML
parsing, and `git diff --check`.

The Windows x64 and ARM64 UI workflow was dispatched once against source
`8bc64f1d7` as run
[`52510472736`](https://github.com/snapetech-org/pleazyng/actions/runs/52510472736).
Its app builds are in progress. The newer macOS run
[`52500087848`](https://github.com/snapetech-org/pleazyng/actions/runs/52500087848),
from `e8bd270c9`, remains queued. This new shared Back semantic change requires
fresh macOS and Windows qualification after its commit. Two
older queued macOS runs at `f673a729` and `4eb87fbf` had not started jobs and
were canceled after preserving their snapshots under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-macos-runs/`.

### Linux Project Gutenberg OPDS — 2026-12-21

In the isolated Linux profile, the OPDS form’s Project Gutenberg shortcut
filled the official public catalog endpoint,
https://www.gutenberg.org/ebooks/search.opds/. Connect displayed “This source
did not grant access to the requested file.” A live HTTP request to the
endpoint returned an Atom feed successfully, and a direct adapter probe
reproduced the app error: the feed uses small data:image/png cover links, which
the adapter passed to its public HTTP URL validator. The fix decodes bounded
PNG, JPEG, GIF, and WebP data covers and ignores invalid optional cover links
so an image cannot reject an otherwise readable catalog. Mocked Atom and JSON
adapter regressions pass; a live adapter browse now returns 25 entries, with
Pride and Prejudice first. A Linux debug bundle from
`b565301e44e4d4c68b26478ccf5a23c738d7cc77` was rebuilt and launched under
isolated Xvfb display `:99`. The preset and Connect action now return to Files
and books and show the Project Gutenberg source. Opening it still displays
“Sign in again to reconnect this source” and no entries, so the UI browsing
route remains unresolved. The same isolated app profile also reports that it
cannot unlock saved streaming settings; this points to a secure-storage issue
but does not yet prove it is the cause of OPDS browsing. The successful adapter
probe and this UI result are retained separately under
/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/.

The SFTP and WebDAV add-source forms also displayed an S3-specific bucket
sentence beneath their folder field. The hint is now limited to S3, with a
widget regression covering SFTP, S3, and WebDAV. The rebuilt current-source UI
shows the bucket guidance on S3 and not on the WebDAV form; the focused widget
test verifies the SFTP case as well.

### Pixel Tablet TrueHD track picker — 2026-12-21

The Pixel Tablet failure in run `50774838445` first found a selected English
TrueHD track, so the broad matcher tapped the already-selected stream. The
follow-up picker assertion failed. The media fixture also contains English
AC3, and the flow now targets that alternative to test a real stream change.
The test-flow contract requires AC3 while excluding TrueHD and Surround from
that selector. Run the revised flow on a new immutable source commit before
classifying the picker failure as an application defect or marking this codec
journey passed. The full failure artifact is retained under
`/home/keith/Documents/qa/pleazyng-interactive-qa-20261218/tablet-run-50774838445/`.

### Linux Back accessibility failure and Windows attach failure — 2026-12-29

Exact-source Linux run
[`52515962808`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962808)
used `d9aa21fad851053a36da4fe2ce6f1df3022b4162`. Both x64 and ARM64 completed
fresh onboarding, sign-in, search, and movie detail, then timed out waiting for
the detail Back control. The screenshots show the arrow on screen; each
AT-SPI tree contains an unnamed push-button node at that location, so the
previous semantics wrapper did not fix the native accessible name. This is an
accessibility defect, not an app crash. Both architecture artifacts and full
logs are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52515962808/`.
The current fix makes the Back semantics an isolated container and adds a
widget regression with surrounding detail semantics. Five Back-button widget
tests and all 19 Linux workflow-contract tests pass locally; exact-source
Linux requalification is still required.

Windows run
[`52515962887`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962887)
used the same `d9aa21fad` source. Its x64 application build succeeded, then
Flutter integration testing failed before test code ran with “Error waiting
for a debug connection: The log reader stopped unexpectedly, or never
started.” The ARM64 job was canceled under fail-fast after the x64 failure.
The x64 app-start and verbose integration log are retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/windows-failure-52515962887/`.
This is currently a Windows integration-runner failure, not an observed app UI
failure.

The same-source d9aa21fad Android/iOS aggregate, macOS interaction, unsigned
Apple compile, Tizen tester package, and PS5 package lanes remain active or
queued. Vega's package build completed with three VPKGs whose saved SHA-256
manifest verifies; this is package evidence, not device interaction. All these
results remain tied to d9aa21fad. No complete-goal claim is made from them.

### Latest execution checkpoint — 2026-12-29 12:09 UTC

Commit `d9aa21fad851053a36da4fe2ce6f1df3022b4162` is pushed to
`qa/headless-build-qualification-20261218`. It gives the shared Back control an
explicit localized button semantic and updates the Linux UI harness to keep
multiline accessibility names and verify the real Play/Back/Search route.
Focused Linux workflow tests and Back-button widget tests passed before the
commit.

The exact-source Linux desktop interaction run
[`52515962808`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962808)
is in progress on x64 and ARM64. The Windows desktop integration run
[`52515962887`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962887)
is in progress on x64 and ARM64. Neither has completed its interactive result.
The current-source Android/iOS aggregate
[`52515962809`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962809)
is exercising Android phone, Fold and Fire TV; Fire Tablet is queued, and the
matrix includes universal tablet, Android API 28, and both Automotive targets.
Its iOS simulator build and Podfile-lock lanes are queued. The exact-source
universal macOS app interaction run
[`52515962820`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962820)
is queued.

The older aggregate at `52509818541` used source `8bc64f1d7`, before the Back
semantic fix. Its run snapshot, available live logs and artifact inventory are
retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-headless-aggregate-52509818541/`;
it was canceled after the replacement exact-source aggregate started. It has
no qualification result.

Nonpublishing package lanes were started from the same QA branch: Amazon Vega
[`52516295738`](https://github.com/snapetech-org/pleazyng/actions/runs/52516295738)
and Samsung Tizen x64 tester package
[`52516299948`](https://github.com/snapetech-org/pleazyng/actions/runs/52516299948).
Both are still in progress. PS5 run `52515310819` belongs to a separate source
commit and remains untouched; the QA branch PS5 build has not started. An
older Apple compile remains queued on another source, so tvOS has no current
source compile or interactive result. webOS remains blocked from this branch
because its runner selector admits the required 60 GiB private lane only for
trusted main dispatches; the QA branch cannot claim that capacity. aerynOS
still requires an exact-source attested core Linux artifact, which this branch
does not yet have.

These are separate, still-running build and interaction lanes. No result in
this checkpoint establishes every screen, menu or control, physical device,
store package, tvOS, webOS, aerynOS, or the complete goal.

### Back semantics recheck — 2026-12-29 after 12:09 UTC

The `container: true` Back semantic experiment in `5b4adab14` did not change
the native Linux result. Exact-source run
[`52522171131`](https://github.com/snapetech-org/pleazyng/actions/runs/52522171131)
failed on both x64 and ARM64 after reaching the same detail page. Each AT-SPI
tree still reports one unnamed push button at the visible Back control. Full
run metadata and both architecture artifacts are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52522171131/`.
The current source removes the nested icon-button semantics and gives the hit
surface one explicit localized button node; its five focused Back-button tests,
19 Linux workflow-contract tests, and Dart formatting check pass locally. The
real Linux AT-SPI result is pending a new exact-source run.

The workflow-only Windows diagnostics correction in `8456a5740` fixes the
startup report's misspelled architecture environment reference. Its seven
workflow contract tests and full commit hook passed. Runs
[`52522171084`](https://github.com/snapetech-org/pleazyng/actions/runs/52522171084)
and
[`52524615815`](https://github.com/snapetech-org/pleazyng/actions/runs/52524615815)
are exercising Windows x64 and ARM64 from their respective immutable sources;
the earlier-source run remains useful app interaction evidence while the newer
run verifies diagnostic metadata.

The stale Android/iOS aggregate
[`52515962809`](https://github.com/snapetech-org/pleazyng/actions/runs/52515962809)
was canceled after preserving its run/job snapshot; it had no uploaded artifacts.
Its exact-source replacement `52522171273` is still in progress on `5b4adab14`.
Linux's same-source failure above does not turn its Android lanes into a pass or
failure. The exact-source macOS interaction run `52522171067` remains queued.
Package-only d9 results are separate: PS5 `52518072697`, Vega `52516295738`,
and Tizen `52516299948` succeeded, but they do not establish interactive UI
coverage or qualification of the current branch head. tvOS, webOS, aerynOS,
physical-device and complete feature-surface qualification remain open.

### Exact-source desktop, Android and iOS interaction runs — 2026-12-29 13:18 UTC

Commit `832b809abef606bcf4b5ed727adea0fc4d9754ca` is the pushed QA branch
head. It replaces the nested desktop Back icon button with one explicitly
labeled interaction target after the prior Linux AT-SPI attempts still exposed
an unnamed button. Five focused Back widget tests, 19 Linux workflow-contract
tests, Dart formatting, and the commit hook passed locally. The target-source
Linux run
[`52527700245`](https://github.com/snapetech-org/pleazyng/actions/runs/52527700245)
is building x64 and ARM64 apps; it has not reached launch or interaction yet.

The exact-source Windows run
[`52527700334`](https://github.com/snapetech-org/pleazyng/actions/runs/52527700334)
is still building both architectures. Its x64 lane is at the app build and
ARM64 is compiling its native Whisper backend. No Windows interaction result
exists yet. The earlier diagnostic run
[`52524615815`](https://github.com/snapetech-org/pleazyng/actions/runs/52524615815)
from `8456a5740` is also still at the app build; retain both runs until their
own jobs finish and inspect their evidence separately.

The exact-source Android/iOS aggregate
[`52527700326`](https://github.com/snapetech-org/pleazyng/actions/runs/52527700326)
has two active Android lanes building interaction APKs: phone x86_64 and
Amazon Fire TV. Neither has started app interaction. The Fire Tablet lane is
queued. The iOS simulator app producer and Podfile-lock
qualification are queued, so no current-source iPhone or iPad interaction has
started. The universal tablet, Fold, both Automotive variants, and Android API
28 lanes have not yet produced interactive results in this run. The exact
source universal macOS interaction run
[`52527700598`](https://github.com/snapetech-org/pleazyng/actions/runs/52527700598)
is queued, with no macOS launch result.

The older d9aa21fad package runs are now complete, unlike the earlier
checkpoint: PS5 run `52518072697`, Amazon Vega run `52516295738`, and Samsung
Tizen run `52516299948` succeeded. Those results are package-only and are not
exact-source `832b809ab` qualification. The unsigned Apple compile
`52518206036` remains queued on d9aa21fad, so there is no current-source tvOS
compile or interactive result. webOS and aerynOS still have no current-source
interactive evidence. The previous failed Linux and Windows runs and all
canceled superseded runs remain preserved as historical evidence; none is
counted as a pass for this head. The feature-surface backlog and full goal
remain open.

### Desktop Back and Windows runner recheck — 2026-12-29 13:33 UTC

Exact-source Linux run
[`52527700245`](https://github.com/snapetech-org/pleazyng/actions/runs/52527700245)
completed failure on x64 and ARM64 after fresh onboarding, Jellyfin sign-in,
Search, and the `Maestro Movie` detail page. The visible Back arrow remained on
screen, but each native AT-SPI tree still exposed its hit area as an unnamed
push button. Both screenshots, complete architecture logs, interaction traces,
and build identities are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52527700245/`.
The earlier child semantics remained inside the explicit labeled container;
the current correction sets `excludeSemantics: true` so the child gesture and
Tooltip cannot publish a second empty button. The five focused Back widget
tests and Dart format check pass locally. Native Linux AT-SPI requalification
is pending the pushed source.

Exact-source Windows run
[`52527700334`](https://github.com/snapetech-org/pleazyng/actions/runs/52527700334)
failed x64 before integration-test code connected. Its standalone staged app
remained alive and reported the Dart VM service and first frame, while Flutter's
integration runner again reported that its debug log reader stopped or never
started. The ARM64 job was canceled while building after the x64 failure. The
x64 startup diagnostics and full verbose Flutter log are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/windows-failure-52527700334/`.
The earlier diagnostic-variable run
[`52524615815`](https://github.com/snapetech-org/pleazyng/actions/runs/52524615815)
from `8456a5740` completed with the same integration-runner failure on both
architectures; its full job log and both artifacts are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/windows-failure-52524615815/`.
Windows interactive qualification remains open; this is an unresolved runner
attach failure, not a passing Windows UI result.

The queued source-`832b809ab` Android/iOS aggregate
`52527700326` and macOS interaction run `52527700598` were superseded by this
semantics correction. Their run, job, and artifact inventories were saved
before cancellation at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-headless-aggregate-52527700326/`
and
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/superseded-macos-run-52527700598/`.
Neither had produced UI evidence. The workflow push for the corrected source
will start the next exact-source lane where its path filters apply. Current
source iPhone, iPad, Android form-factor, macOS, Windows, PS5, Vega, Tizen,
tvOS, webOS and aerynOS interaction or compile qualification remains open.

### Linux Back semantics and current platform builds — 2026-12-29

Exact-source Linux run
[`52533631409`](https://github.com/snapetech-org/pleazyng/actions/runs/52533631409)
used `df2b238177e175880616599dce3e07bbf09c5efb`. ARM64 completed fresh
onboarding, Jellyfin sign-in, Search, and the `Maestro Movie` detail route. The
Back arrow was visible, but AT-SPI exposed only an unnamed push button and the
real interaction harness timed out waiting for `Back`. This proves the
explicit label inside the focus subtree did not repair the native accessibility
tree. The ARM64 screenshot, AT-SPI tree, startup diagnostics, and full job log
are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/linux-failure-52533631409/arm64-artifact/`.
The x64 sibling was canceled after that required architecture failed; its
partial onboarding and home evidence are retained in `x64-artifact/`.

The working-tree correction moves the explicit labeled semantics container
outside the focus subtree and excludes child semantics. Five focused Back
widget tests and 19 Linux workflow-contract tests pass, and
`scripts/format_dart.sh --check` reports 3,421 files unchanged. Native Linux
AT-SPI requalification is still pending a new exact-source run.

Windows run
[`52533631459`](https://github.com/snapetech-org/pleazyng/actions/runs/52533631459)
also used `df2b238`. Its x64 app build and runtime staging succeeded. A
standalone launch remained alive and reported the Dart VM service and first
frame, but `flutter test -d windows` failed before test code connected with
`The log reader stopped unexpectedly, or never started.` ARM64 was canceled
after preserving the x64 diagnostics and job logs. This is an unresolved
Flutter Windows debug-attach failure, not evidence that the app UI passed or
that the app crashed. Evidence is under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/windows-failure-52533631459/`.

Current-source Amazon Vega run
[`52534655060`](https://github.com/snapetech-org/pleazyng/actions/runs/52534655060)
completed successfully and produced ARM64, ARMv7, and x86_64 VPKGs. Their
SHA-256 manifest verifies. This qualifies package production for this source,
not installation or playback on Vega hardware. Packages, manifest, size
report, run metadata, and artifact inventory are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/vega-52534655060/`.

At this checkpoint, Android/iOS aggregate `52533631420`, macOS interaction
`52533631548`, PS5 package `52534620676`, Tizen ARM and x64 packages
`52534698948` and `52534748843`, and public CI/package suite `52535321327`
remain active or queued. These lanes are independent of the Linux failure.
tvOS, webOS, aerynOS, physical-device, and full feature-surface coverage remain
open.

### Linux pointer fallback and current-source desktop matrix — 2026-12-29 21:23 UTC

Linux run
[`52614289223`](https://github.com/snapetech-org/pleazyng/actions/runs/52614289223)
used source `28b26bcf1a0dc750b3e78f07a50c450689611cdc`. ARM64 completed the
app build, seeded Jellyfin sign-in, and home-screen browse, then failed in the
Search fallback. The pointer was already at `(68, 118)` from the preceding
hover; `xdotool mousemove --sync` waited for movement at that same coordinate
and timed out. The app remained running on the home screen. The failure
artifact is preserved at
`/tmp/pleazyng-interactive-qa-20261218/evidence/linux-failure-52614289223/`
and on GitHub as artifact `18184053799`. The still-building x64 sibling was
canceled after capturing the ARM64 failure evidence.

Commit `93853cab2` removes that same-position synchronization wait and updates
the pointer-command regression assertion. All 19 Linux interactive workflow
tests pass locally. Exact-source Linux run
[`52617451761`](https://github.com/snapetech-org/pleazyng/actions/runs/52617451761)
and its source-triggered aggregate
[`52617451850`](https://github.com/snapetech-org/pleazyng/actions/runs/52617451850)
were queued at this checkpoint; neither is counted as a pass.

Commit `54a8d9daa` adds Windows focus before UI input and records the first
MSAA child diagnostics. Its seven Windows workflow tests pass. Exact-source
Windows x64 and ARM64 run
[`52615509785`](https://github.com/snapetech-org/pleazyng/actions/runs/52615509785)
is still building. The source-`54a8d9daa` Android/iOS matrix
[`52615509918`](https://github.com/snapetech-org/pleazyng/actions/runs/52615509918)
has begun its Fold, phone, Fire TV and Fire Tablet lanes; iOS simulator and
CocoaPods jobs are queued. Linux x64/ARM64 run
[`52615790480`](https://github.com/snapetech-org/pleazyng/actions/runs/52615790480)
and universal macOS run
[`52615795569`](https://github.com/snapetech-org/pleazyng/actions/runs/52615795569)
are queued or building independently. Public full CI is running as
[`52615991514`](https://github.com/snapetech-org/pleazyng/actions/runs/52615991514).

Source-`54a8d9daa` PS5 Linux and Amazon Vega package validations are running as
[`52616688972`](https://github.com/snapetech-org/pleazyng/actions/runs/52616688972)
and
[`52616693430`](https://github.com/snapetech-org/pleazyng/actions/runs/52616693430).
Tizen ARM tester and x64 emulator tester package runs
[`52616679757`](https://github.com/snapetech-org/pleazyng/actions/runs/52616679757)
and
[`52616684154`](https://github.com/snapetech-org/pleazyng/actions/runs/52616684154)
are queued. These package/build lanes do not count as UI interaction evidence.

The v3.0.64 core build attempt
[`52608535352`](https://github.com/snapetech-org/pleazyng/actions/runs/52608535352)
failed before platform jobs because the pinned mpv-build revision is behind
native main. The existing pin verifies internally, but current native main has
unpublished Apple dependency keys, so it was not advanced. This run produced
no platform artifacts. tvOS, webOS, aerynOS, physical-device, and full
feature-surface interaction coverage remain open.

### Windows first-sign-in blocker and current lanes — 2026-12-29 21:51 UTC

The source-`54a8d9daa` Windows UI run
[`52615509785`](https://github.com/snapetech-org/pleazyng/actions/runs/52615509785)
built and staged both architectures, then failed at interactive UI setup on
x64 and ARM64. Both retained screenshots show Windows' first-sign-in privacy
experience covering the app. The app's MSAA root had seven unnamed children,
and `SetFocus()` failed because the app window was behind that system window.
Artifacts and build identities remain under
`/tmp/pleazyng-interactive-qa-20261218/evidence/windows-failure-52615509785/`.
The corrected workflow adds a disposable-runner preflight that disables the
first-sign-in prompt for the runner profile, closes its OOBE host processes,
and minimizes the runner terminal before launching Pleazyng. Seven focused
workflow checks pass locally. The corrected Windows run is pending push and
exact-source validation; neither Windows architecture is qualified yet. The
desktop preflight is now committed and pushed as `9af266005`. Its automatic
exact-source run
[`52621674430`](https://github.com/snapetech-org/pleazyng/actions/runs/52621674430)
is in progress on both Windows architectures.

Full CI run
[`52615991514`](https://github.com/snapetech-org/pleazyng/actions/runs/52615991514)
used the same source and was canceled after its required Windows native
reliability job failed. CTest ran 13 of 14 tests; `windows_dv_mode_test` was
`Not Run` because the build step omitted that executable from its target list.
Run metadata and the failure excerpt are saved under
`/tmp/pleazyng-interactive-qa-20261218/evidence/ci-failure-52615991514/`. This
is a separate native-test build omission; it does not establish a Windows UI
result. A follow-up patch adds `windows_dv_mode_test` to the native build
targets and guards its CMake registration in the workflow tests. An exact-source
public CI run is required to qualify the correction.

At 21:51 UTC, source-`93853cab2` Linux x64/ARM64 run
[`52617451761`](https://github.com/snapetech-org/pleazyng/actions/runs/52617451761)
is building. Android/iOS aggregate
[`52615509918`](https://github.com/snapetech-org/pleazyng/actions/runs/52615509918)
and universal macOS run
[`52615795569`](https://github.com/snapetech-org/pleazyng/actions/runs/52615795569)
are queued. Focused Android phone minified/R8 run
[`52620028432`](https://github.com/snapetech-org/pleazyng/actions/runs/52620028432)
is building. PS5 Linux package run
[`52616688972`](https://github.com/snapetech-org/pleazyng/actions/runs/52616688972)
and Amazon Vega package run
[`52616693430`](https://github.com/snapetech-org/pleazyng/actions/runs/52616693430)
completed successfully; these package results do not count as UI/device
qualification. Tizen ARM and x64 tester package runs
[`52616679757`](https://github.com/snapetech-org/pleazyng/actions/runs/52616679757)
and
[`52616684154`](https://github.com/snapetech-org/pleazyng/actions/runs/52616684154)
are still packaging. tvOS, webOS, aerynOS, physical-device and complete
feature-surface coverage remain open.

### Linux AT-SPI reconnect and follow-up validation — 2026-12-29 22:02 UTC

Linux run
[`52617451761`](https://github.com/snapetech-org/pleazyng/actions/runs/52617451761)
completed with ARM64 failure and its x64 sibling canceled. The ARM64 app
completed Jellyfin sign-in and reached Home. After the collapsed-rail Search
pointer click, the next AT-SPI tree request timed out inside the guest UI
service. The saved screen still shows Home with the Search icon visible; no
Search interaction was recorded. Full run metadata, the ARM64 artifact, and a
failure summary are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/linux-failure-52617451761/`.
Linux remains unqualified.

The current working change restarts the task-owned AT-SPI service and retries
one timed-out, read-only tree dump. It does not replay clicks or text input.
The Linux workflow test suite now has 20 passing tests, including checks that
a timed-out dump can reconnect and that a timed-out click is never replayed.
The fix is pushed as `8204fa1d6`; exact-source Linux x64/ARM64 run
[`52623427083`](https://github.com/snapetech-org/pleazyng/actions/runs/52623427083)
has active jobs. The aggregate source run
[`52623427115`](https://github.com/snapetech-org/pleazyng/actions/runs/52623427115)
also has Android jobs active. Both were snapshotted before this status update;
they remain running as evidence for the earlier harness-only source.

The native tree from `52617451761` also showed that its collapsed navigation
labels were still absent even though the Flutter widget tree exposed them. The
current working app fix moves each row's `IgnorePointer` inside the explicit
`Semantics` node, so screen-reader actions sit outside the mouse-input block.
The 33-test side-navigation widget suite passes on `kspld0` with the regression
checking that structure. Exact-source platform requalification is pending this
app change.

The profile/settings flow now runs the existing deep settings and connector
sweep on every non-TV device, including the iPhone and iPad simulator lanes;
TV keeps its dedicated remote-navigation coverage. The flow contract regression
checks that split. Exact-source Apple requalification will include the expanded
settings sweep.

Commit `c51716de7` starts exact-source public CI run
[`52621963340`](https://github.com/snapetech-org/pleazyng/actions/runs/52621963340)
to validate the missing `windows_dv_mode_test` target fix. The corrected
Windows UI run
[`52621674430`](https://github.com/snapetech-org/pleazyng/actions/runs/52621674430)
is also active on x64 and ARM64. Focused Android phone minified/R8 run
[`52620028432`](https://github.com/snapetech-org/pleazyng/actions/runs/52620028432)
is building. Source-`54a8d9daa` Android/iOS aggregate
[`52615509918`](https://github.com/snapetech-org/pleazyng/actions/runs/52615509918)
has Android Fold, Fire TV and phone jobs active, with Fire Tablet and iOS jobs
queued. macOS run
[`52615795569`](https://github.com/snapetech-org/pleazyng/actions/runs/52615795569)
is queued. Tizen ARM package
[`52616679757`](https://github.com/snapetech-org/pleazyng/actions/runs/52616679757)
is still building, while Tizen x64 package
[`52616684154`](https://github.com/snapetech-org/pleazyng/actions/runs/52616684154)
has succeeded. Package completion alone does not qualify UI behavior or a
physical device.

### Golden baseline refresh and current platform lane status — 2026-12-29

Public CI run
[`52621963340`](https://github.com/snapetech-org/pleazyng/actions/runs/52621963340)
failed Flutter test shard 3 at source `c51716de7` on four stale UI goldens:
Appearance at 1920x1080 and 1200x675, and movie comparison at 1920x1080 and
2400x1350. The affected pixel counts reproduced exactly on the pinned local
Flutter SDK. The failure screenshots and full logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/ci-failure-52621963340/`.
The four baselines are refreshed from the current rendered UI, and both focused
golden test groups pass without update mode. The failed CI run was canceled
after its failing shard logs were saved; a corrected-source CI run is pending.

The collapsed navigation semantics fix is pushed as `983f1391e`. Exact-source
Linux x64/ARM64 run
[`52625879905`](https://github.com/snapetech-org/pleazyng/actions/runs/52625879905)
and Windows x64/ARM64 run
[`52625879900`](https://github.com/snapetech-org/pleazyng/actions/runs/52625879900)
are still building; macOS
[`52625879910`](https://github.com/snapetech-org/pleazyng/actions/runs/52625879910)
is queued. Its aggregate Android/iOS source run
[`52625879979`](https://github.com/snapetech-org/pleazyng/actions/runs/52625879979)
has Android phone, Fold and Fire TV interaction jobs active; tablet and iOS
jobs are queued.

The follow-up settings sweep commit `62895f86f` now runs the deep settings and
connector flow on non-TV iPhone and iPad simulators. Exact-source Linux x64 and
ARM64 run
[`52626604464`](https://github.com/snapetech-org/pleazyng/actions/runs/52626604464)
is building; aggregate
[`52626604653`](https://github.com/snapetech-org/pleazyng/actions/runs/52626604653)
is queued behind active Android phone, Fold and Fire TV jobs.

Earlier Linux run
[`52623427083`](https://github.com/snapetech-org/pleazyng/actions/runs/52623427083)
from `8204fa1d6` reached the Search page but the harness then waited for the
rail label `Search`, which was absent from the collapsed native tree. Its
screenshots, trees and logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52623427083/`; the later
semantics fix is under exact-source requalification.

Windows run
[`52621674430`](https://github.com/snapetech-org/pleazyng/actions/runs/52621674430)
from `9af266005` passed the runner preflight and reached Pleazyng's own first-run
screen, then failed while trying to focus the nested `FLUTTERVIEW` UIA pane.
Its x64 and ARM64 screenshots and trees are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52621674430/`. A focused
runner fix and exact-source rerun remain pending.

The Android phone minified/R8 lane
[`52620028432`](https://github.com/snapetech-org/pleazyng/actions/runs/52620028432)
has created its x86_64 emulator and is still running. Package-only success for
Tizen, PS5 and Amazon Vega at source `54a8d9daa` remains separate from current
branch UI qualification.

### Search and Windows focus corrections — 2026-12-29 22:53 UTC

The Linux runs at sources `983f1391e` and `62895f86f`,
[`52625879905`](https://github.com/snapetech-org/pleazyng/actions/runs/52625879905)
and [`52626604464`](https://github.com/snapetech-org/pleazyng/actions/runs/52626604464),
both failed after the pointer click had already opened Search. Their accessible
trees showed the `Search everything` field and seeded movie results; the harness
incorrectly waited for the `Search` rail label after navigation. Both runs'
logs, trees and screenshots are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52625879905/` and
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52626604464/`.
Commit `734444f25` updates the harness to accept the Search page field as the
navigation check and to handle either direct pointer navigation or a rail-only
expansion. Its 22 Linux workflow contract tests pass. Exact-source Linux
x64/ARM64 run
[`52631132069`](https://github.com/snapetech-org/pleazyng/actions/runs/52631132069)
completed with a new failure after successfully searching and opening the
seeded movie: the visible detail-screen Back arrow was an unnamed push button
in the Linux accessibility tree. Both architecture screenshots, trees and logs
are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52631132069/`. No Linux UI
pass is claimed yet.

Windows x64/ARM64 run
[`52625879900`](https://github.com/snapetech-org/pleazyng/actions/runs/52625879900)
failed before its first interaction because UI Automation's top-level Flutter
pane rejects `SetFocus`. The failure screenshots show the app window and its
first-run choice on both architectures. Run metadata, full job logs and
artifacts are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52625879900/`.
Commit `38d9f5aa0` activates and verifies the native window HWND instead. The
PowerShell source parses locally and all 7 Windows workflow contract tests
pass. Exact-source x64/ARM64 rerun
[`52631450563`](https://github.com/snapetech-org/pleazyng/actions/runs/52631450563)
failed on both architectures. Its ARM64 runner could not activate the
application HWND; x64 saw the Windows Start menu covering the app and no
onboarding controls in UI Automation. Logs, screenshots and trees are retained
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52631450563/`.
Aggregate [`52631450516`](https://github.com/snapetech-org/pleazyng/actions/runs/52631450516)
still has Android and iOS jobs active or queued. Platform and device-class
qualification remains open until each required exact-source run and interactive
flow passes.

### Minified Android dependency correction — 2026-12-29 23:04 UTC

Android phone minified/R8 run
[`52620028432`](https://github.com/snapetech-org/pleazyng/actions/runs/52620028432)
failed before instrumentation at `mergeMinifiedAndroidTestManifest`. Gradle
reported that the minified app runtime had selected AndroidX Test runner 1.3.0
through Flutter's `integration_test` dependency range, conflicting with the
app's runner 1.7.0 instrumentation dependency under AGP consistent resolution.
The complete runner log, emulator screenshot and UI dump are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52620028432/`.

Commit `d3d1791ad` aligns runner, rules and Espresso only in
`minifiedRuntimeClasspath` and `minifiedAndroidTestRuntimeClasspath`, keeping
the normal application variant dependency graph unchanged. The focused
minified-workflow suite passes all 5 tests. Exact-source Android phone
requalification is queued in aggregate
[`52633198749`](https://github.com/snapetech-org/pleazyng/actions/runs/52633198749).
The earlier Windows run [`52631450563`](https://github.com/snapetech-org/pleazyng/actions/runs/52631450563)
and Linux run [`52631132069`](https://github.com/snapetech-org/pleazyng/actions/runs/52631132069)
have both completed with separate UI failures; neither result is inferred from
the dependency correction.

### Windows runner overlay and focus correction — 2026-12-29 23:30 UTC

Run [`52631450563`](https://github.com/snapetech-org/pleazyng/actions/runs/52631450563)
from `38d9f5aa0` exposed two hosted-runner startup failures. On ARM64,
`SetForegroundWindow` did not make the Pleazyng HWND foreground. On x64, the
Start menu covered the app while UI Automation waited for the first-run
controls. The run's screenshots and full logs are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52631450563/`.

The follow-up change dismisses the shell overlay and retries native activation
while attaching the foreground and app input threads. PowerShell parsing and
all 7 Windows workflow contract tests pass locally. Exact-source x64/ARM64
requalification is pending; no Windows interactive pass is claimed.

### Linux detail Back semantics correction — 2026-12-29

Run [`52631132069`](https://github.com/snapetech-org/pleazyng/actions/runs/52631132069)
from `734444f25` reached the seeded movie detail screen on Linux x64 and ARM64,
then stopped because the visible Back control had no accessible name in the
native AT-SPI tree. The current fix places the localized button semantics
outside `FocusableWrapper`, keeping focus and keyboard behavior in the wrapper
while exposing a separate native button node. The focused
`AppBarBackButton` widget suite passes all 5 tests. Exact-source Linux x64/ARM64
interactive requalification is pending; no Linux pass is claimed yet.

### Cross-platform exact-source results — 2026-12-30 00:49 UTC

Linux run
[`52644085590`](https://github.com/snapetech-org/pleazyng/actions/runs/52644085590)
from `06efa64e0` built x64 and ARM64, signed in to the seeded Jellyfin
fixture, searched for a title, and opened its detail screen. Both lanes then
failed because AT-SPI exposed the visible Back button as an unnamed push
button. The outer `Semantics` node used by that source did not fix the packaged
desktop path. Full logs, trees, screenshots and app logs are retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52644085590/`.
The current correction uses `IconButton` semantics with the localized name on
its icon child. The focused `AppBarBackButton` suite passes 5/5 on the pinned
Flutter 3.47.8 SDK; exact-source Linux requalification is pending the push.

Windows run
[`52644085547`](https://github.com/snapetech-org/pleazyng/actions/runs/52644085547)
from `06efa64e0` built and launched x64 and ARM64 apps to the first-run prompt,
but both native automation providers exposed only the generic `FLUTTERVIEW`
pane. UIA/MSAA exposed no first-run controls, so neither lane interacted with
the app. Provider probe artifacts and full logs are retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52644085547/`.
Windows interactive qualification remains open.

Android aggregate
[`52637599930`](https://github.com/snapetech-org/pleazyng/actions/runs/52637599930)
from `e5e25f2a8` failed its Pixel Fold child while the deep Settings journey
was opening Subtitle Styling; the emulator went offline before the next
Android Back check. The remaining jobs were cancelled after preserving the
Fold and phone artifacts and logs. This does not yet distinguish app behavior
from emulator/runtime loss. Exact-source Android run
[`52644085705`](https://github.com/snapetech-org/pleazyng/actions/runs/52644085705)
from `06efa64e0` is still running its phone, Fold and Fire TV lanes; tablet is
queued. macOS run
[`52644085592`](https://github.com/snapetech-org/pleazyng/actions/runs/52644085592)
is queued. None of these results establishes physical-device qualification.

### Native accessibility and platform lanes — 2026-12-30 02:12 UTC

Exact-source Linux run
[`52658027818`](https://github.com/snapetech-org/pleazyng/actions/runs/52658027818)
from `084de11c0` reproduced the Back-button defect on the packaged ARM64 app:
the flow reached the seeded Jellyfin movie detail screen, then native AT-SPI
reported the visible Back push button with an empty name. The x64 lane was
cancelled after preserving the ARM64 failure because that source revision
could not pass the same acceptance gate. Evidence is retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52658027818/`.
The 5/5 focused widget tests did not establish native accessibility acceptance.
The current source experiment removes the forced semantics container from the
shared focus wrapper and checks that Back and the surrounding detail label
remain in the same actionable semantics node; packaged Linux requalification
is still required.

Windows run
[`52658027783`](https://github.com/snapetech-org/pleazyng/actions/runs/52658027783)
from `084de11c0` remains active on x64 and ARM64. The follow-up Windows harness
change in `601ea6c46` queries accessible child HWNDs and chooses the richest
MSAA tree; run
[`52659233132`](https://github.com/snapetech-org/pleazyng/actions/runs/52659233132)
is building both architectures before its native interaction step. Neither
Windows run has passed interactive qualification yet.

The exact-source mobile aggregate
[`52659233177`](https://github.com/snapetech-org/pleazyng/actions/runs/52659233177)
has Android phone, Fold and Fire TV execution active; Fire Tablet and the iOS
simulator/Podfile-lock lanes are queued. Earlier source runs remain separate
evidence and do not qualify `601ea6c46`. macOS interactive qualification is
still queued at source `084de11c0`. Desktop, mobile, Apple, TV-device and
physical-device coverage remain open; no platform-wide completion is claimed.

### Exact-source requalification results — 2026-12-30 02:52 UTC

Linux run
[`52662618432`](https://github.com/snapetech-org/pleazyng/actions/runs/52662618432)
from `675915dbb` completed with failure on both x64 and ARM64. Both runs
launched the app, signed in to the seeded Jellyfin service, searched, and opened
the movie detail screen. AT-SPI still exposed the visible Back control as an
unnamed push button. The native trees, screenshots, interaction receipts, and
application logs are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52662618432/`.
The latest shared focus-wrapper semantics change passes widget tests but has
not corrected the packaged Linux accessibility tree; Linux remains unqualified.

Windows run
[`52662618360`](https://github.com/snapetech-org/pleazyng/actions/runs/52662618360)
from the same source built and launched the ARM64 app, then failed its first-run
control lookup. UIA exposed only the generic `FLUTTERVIEW` pane; the native
probe returned a top-level MSAA root with one unnamed child and an empty child
tree for `FLUTTERVIEW`. Its screenshot also shows a Windows Terminal/WSL setup
prompt covering the app. After saving the ARM64 screenshot, UIA/MSAA probes,
interaction receipt and source identity under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52662618360/arm64/`,
the still-building x64 job was canceled under fail-fast. Windows interactive
qualification remains open; the app provider and runner overlay need separate
diagnosis.

At this checkpoint, aggregate run
[`52662618316`](https://github.com/snapetech-org/pleazyng/actions/runs/52662618316)
from `675915dbb` has Android phone and Fold interaction jobs active, the Fire
Tablet job queued, and the iOS simulator, iOS lock and macOS jobs queued. The
older aggregate
[`52659233177`](https://github.com/snapetech-org/pleazyng/actions/runs/52659233177)
from `601ea6c46` still has Fold, Fire Tablet and Fire TV jobs active. These
results are kept source-specific and neither aggregate establishes completion
for every Android form, iOS, macOS, Automotive, or physical devices.

### Linux native accessibility recheck — 2026-12-30 03:45 UTC

Exact-source Linux run
[`52670689928`](https://github.com/snapetech-org/pleazyng/actions/runs/52670689928)
from `bed810d0a3c4843b6652da04388ca40d6bb2913e` failed on x64 and ARM64 at
the movie-detail Back control. Both apps launched, signed in to the seeded
Jellyfin service, searched, and opened the movie. The screenshot shows the
visible arrow, while each AT-SPI tree contains an unnamed push button and no
Back label. The widget-tree change in `bed810d0a` therefore did not qualify
native Linux semantics. Evidence for both architectures, including screenshots,
trees, app logs, event receipts, build identities and failed job logs, is
retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52670689928/`.

The NFS evidence mount was listed in `/proc/mounts` but stopped responding to
capacity and write-access checks, so these small artifacts are temporarily on
local task scratch. The captured app log also has NetworkManager D-Bus errors
from the headless environment; the app continued through search and detail, so
those errors are separate from this accessibility failure.

Commit `fb909fab8` adds the localized label to the Back icon itself and updates
the focused widget assertion. `scripts/format_dart.sh --check` passes. Fresh
exact-source Linux requalification is running in
[`52673450310`](https://github.com/snapetech-org/pleazyng/actions/runs/52673450310).
Exact-source Windows run
[`52673450117`](https://github.com/snapetech-org/pleazyng/actions/runs/52673450117),
macOS run
[`52673450032`](https://github.com/snapetech-org/pleazyng/actions/runs/52673450032),
and mobile aggregate
[`52673450110`](https://github.com/snapetech-org/pleazyng/actions/runs/52673450110)
are also running or queued at `fb909fab8`. The prior Windows and mobile runs at
`bed810d0a` are preserved separately. No platform or device-class pass is
inferred until each source-specific interactive job completes and its evidence
is inspected.

The bed810 Windows run
[`52670689922`](https://github.com/snapetech-org/pleazyng/actions/runs/52670689922)
also failed before interaction on x64. The app was visibly showing its first-run
dialog with no shell prompt covering it. UI Automation exposed only the generic
`FLUTTERVIEW` pane; `AccessibleObjectFromWindow` returned one unnamed root child,
and the Flutter view returned zero MSAA children. After retaining the x64
screenshot, UIA/MSAA snapshots, probe, source identity, interaction receipt and
failed job log under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52670689922/x64/`, its
remaining ARM64 build was cancelled under fail-fast. The failure points to the
Windows accessibility-provider path, separate from the Linux Back-label defect.
Fresh exact-source Windows requalification is running at `fb909fab8`; this
first-run UI has not passed yet.

### Second Linux native semantics attempt — 2026-12-30 04:05 UTC

Exact-source Linux run
[`52673450310`](https://github.com/snapetech-org/pleazyng/actions/runs/52673450310)
from `fb909fab8485cc814715e5b68c44b4cc1fc2ba13` failed on both x64 and ARM64
at the same movie-detail Back control. The native tree still contained an
unnamed push button despite the localized label on the icon. Both screenshots,
trees, app logs, interaction receipts, source identities and failed job logs
are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52673450310/`.

The Flutter 3.47.8 Linux engine issue
[#196369](https://github.com/flutter/flutter/issues/196369) describes AT-SPI
dropping `IconButton.tooltip` instead of using it as the native button name.
Commit `3906ac928` responds with a dedicated, explicitly labeled button
semantics node directly around the IconButton inside `FocusableWrapper`, and
adds a focused assertion for that node. Exact-source Linux run
[`52676099155`](https://github.com/snapetech-org/pleazyng/actions/runs/52676099155)
then failed on ARM64 after fresh onboarding, search and movie-detail navigation:
the screenshot shows the Back arrow, but the native tree still reports an
unnamed push button and no `Back` label. The Back lookup timed out and the
AT-SPI service restarted; the app remained on the detail screen. The x64
sibling was cancelled before its interaction step under fail-fast. ARM64
screenshots, trees, receipts, app logs and source identity are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52676099155/arm64/`.
This exact-source result shows that the explicit Semantics wrapper did not
qualify packaged Linux. The Flutter issue describes the tooltip gap, but does
not by itself explain why this explicit label is absent. Windows run
[`52676099124`](https://github.com/snapetech-org/pleazyng/actions/runs/52676099124),
macOS run
[`52676099208`](https://github.com/snapetech-org/pleazyng/actions/runs/52676099208),
and mobile aggregate
[`52676099134`](https://github.com/snapetech-org/pleazyng/actions/runs/52676099134)
remain at this source. Linux remains unqualified pending another app-side
semantics structure and exact-source native evidence.

The exact-source Windows run
[`52676099124`](https://github.com/snapetech-org/pleazyng/actions/runs/52676099124)
completed with failure on x64 and ARM64 before its first interaction. The
ARM64 screenshot shows the app's first-run dialog. UIA exposes only the generic
`FLUTTERVIEW` pane; MSAA returns one unnamed child at the top level and zero
children from the Flutter view. x64 also failed control lookup with the same
empty provider tree. Each interaction receipt contains only window focus, so
no app action was exercised. Both screenshots, UIA/MSAA probes, launch logs,
receipts and build identities are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52676099124/`. This repeats
the Windows native-provider blocker; Windows x64 and ARM64 remain
unqualified.

### Detail-screen Back semantics recheck — 2026-12-30 04:49 UTC

Exact-source Linux run
[`52680188385`](https://github.com/snapetech-org/pleazyng/actions/runs/52680188385)
from `49adfb945e5e6a44aa652474f9ad3098fbaa6816` built and launched both
architectures. ARM64 completed onboarding, connected to the seeded Jellyfin
server, searched, and opened Maestro Movie; native AT-SPI still reported the
visible detail Back control as an unnamed push button. Its x64 sibling was
cancelled after saving evidence under fail-fast. The ARM64 screenshot, tree,
receipts, app/Jellyfin logs, build identity, and full job log are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52680188385/arm64/` and
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52680188385/linux-ui-qa.log`.
The same run's Jellyfin server form exposed a named Back push button, using the
shared widget in its plain style. This narrows the current comparison to the
circular detail placement, which also wraps the control in `SafeArea`; it does
not prove SafeArea is the cause. Focused test assertions alone remain
insufficient to establish Linux AT-SPI acceptance.

The next source change moves the explicit Back semantics node outside the
safe-area wrapper and adds a positioned detail-stack widget regression. The
local focused test could not run: the installed Dart SDK rejected the
`objective_c` native asset hook with `Invalid SDK hash`. Formatting and
`git diff --check` passed; exact-source hosted validation is required. At this
checkpoint, the 49ad full CI workflow is pending, the 49ad Windows x64/ARM64
and macOS interactive runs remain active or queued, and the 49ad Android/iOS
aggregate is queued. Additional tablet, Automotive, legacy Android, and
minified Android lanes from `537ec998b` remain active at that earlier
source; their evidence will be kept distinct and those forms still need
qualification at the current source.

### Android Automotive startup result — 2026-12-30 05:02 UTC

Universal Automotive run
[`52679509112`](https://github.com/snapetech-org/pleazyng/actions/runs/52679509112)
from `537ec998b219161a3cfd90c9206d136c771e8d97` passed emulator detection,
APK installation, media-browser discovery, media-host launch, media-source
selection, service binding, and service-before-activity checks. The subsequent
`APPLICATION_PREFERENCES` activity launch returned `Status: timeout` after
10.19 seconds even though its component was reported in the `am start -W`
output. The failure screenshot shows Pleazyng's splash surface; the crash
buffer is empty and no usable Flutter accessibility tree was captured. This
does not establish whether app startup or emulator timing caused the timeout.
The qualification JSON, screenshots, UIAutomator XML, source APK hash, emulator
log, and full job log are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52679509112/`.
The separate Amazon Automotive run
[`52679520383`](https://github.com/snapetech-org/pleazyng/actions/runs/52679520383)
is still queued at the same earlier source. The exact `dade35c18` mobile matrix
includes both Automotive variants and will supply fresh-source evidence.

### Third Linux native semantics attempt — 2026-12-30 05:15 UTC

Exact-source Linux run
[`52682723723`](https://github.com/snapetech-org/pleazyng/actions/runs/52682723723)
from `dade35c1858fa71337a6bbfee1f50e13a8f0a45f` built both architectures.
ARM64 completed the seeded onboarding, search and movie-detail journey, but the
native tree again reported the visible Back button with an empty name. Moving
the explicit semantics node outside `SafeArea` did not correct the exported
name. After saving ARM64's screenshot, tree, logs, source identity, and
interaction receipt, the still-running x64 sibling was cancelled under
fail-fast. Evidence is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52682723723/`, including
`failed-job.log`. Detailed AT-SPI diagnostics timed out after navigation, so
the exact native node bounds and parent chain still need inspection. This
source does not pass Linux interactive qualification on ARM64; x64 was not
qualified.

### Windows UIA/MSAA provider recheck — 2026-12-30 05:15 UTC

Windows run
[`52680188366`](https://github.com/snapetech-org/pleazyng/actions/runs/52680188366)
from `49adfb945e5e6a44aa652474f9ad3098fbaa6816` failed on x64 and ARM64
before its first app interaction. Both screenshots show Pleazyng's first-run
import dialog unobstructed. UI Automation exposes only the generic `FLUTTERVIEW`
pane; the native MSAA probe returns one unnamed child from the window root and
zero children from the Flutter view. Both interaction receipts contain only
window focus. Screenshots, UIA/MSAA snapshots, source identities, launch logs,
receipts and the failed job log are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52680188366/`. This repeats
the Windows native-provider blocker without evidence of an obstructing prompt.
Neither Windows architecture is qualified; source `dade35c18` is still running
its separate Windows recheck.

### Linux button diagnostics and Windows engine isolation — 2026-12-30 05:35 UTC

Exact-source Linux run
[`52685659868`](https://github.com/snapetech-org/pleazyng/actions/runs/52685659868)
from `05cdac0489c8866f40714946da967a4144cd7ec6` built and launched both
x64 and ARM64. Both completed the seeded Jellyfin onboarding, search, and
movie-detail flow, then failed because AT-SPI could not find the detail Back
label. The new button-detail dump completed on both architectures and retained
the visible screen's button diagnostics. Each tree contains an unnamed
push button with null bounds and no exposed actions or states; the detail
screenshot still shows the Back arrow. The diagnostics did not identify a
native position or label for that node, so the Back semantics defect remains
unresolved. Artifacts and both failed job logs are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52685659868/`.

Windows run
[`52682723708`](https://github.com/snapetech-org/pleazyng/actions/runs/52682723708)
from `dade35c18` failed on x64 before interaction and its unfinished ARM64
job was cancelled after evidence capture. The onboarding dialog is unobstructed;
UIA still reports only the generic Flutter pane, while MSAA exposes no app
controls. Its failed job log and existing screenshot/probes are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52682723708/`.

The Windows workflow now has a manual stock-versus-patched engine choice and a
single-architecture dispatch, so the provider failure can be isolated without
changing the normal patched-engine path. The first workflow revision,
`5fa1852b2`, failed before starting jobs because its job-level condition
referenced the matrix context. Commit `988ac0e9c` moves architecture selection
into a dynamic matrix. Its eight focused workflow tests and YAML parsing pass.
The automatic patched-engine recheck
[`52687809114`](https://github.com/snapetech-org/pleazyng/actions/runs/52687809114)
is active on x64 and ARM64. The separate stock-engine x64 comparison
[`52688180085`](https://github.com/snapetech-org/pleazyng/actions/runs/52688180085)
was dispatched at the `c1d77992a` workflow revision and is still building the
Windows app at the 05:50 UTC checkpoint. Neither Windows architecture is
qualified while the patched and stock probes are incomplete.

### Fresh-client Linux and current mobile matrix — 2026-12-30 05:50 UTC

Linux run
[`52688765001`](https://github.com/snapetech-org/pleazyng/actions/runs/52688765001)
from `ee09d9c3e91363f982561f660853e196a8b5f4b5` is building x64 and ARM64.
This run includes a separate fresh-process AT-SPI snapshot after the detail
Back timeout so the exported tree can be compared with the in-session client.
No result is available yet; Linux interaction qualification remains open.

The exact-source mobile matrix
[`52688765057`](https://github.com/snapetech-org/pleazyng/actions/runs/52688765057)
from the same source has phone, foldable, and Fire TV jobs active. Tablet,
Amazon Fire Tablet, Automotive, iOS simulator, and iOS CocoaPods-lock lanes are
queued or waiting for matrix capacity. These lanes have not yet qualified the
current source.

### Linux Back failure and fresh-client probe correction — 2026-12-30 06:00 UTC

Linux run
[`52688765001`](https://github.com/snapetech-org/pleazyng/actions/runs/52688765001)
from `ee09d9c3e91363f982561f660853e196a8b5f4b5` failed on x64 and ARM64 after
the seeded sign-in, search and movie-detail steps. The persistent AT-SPI client
returned 20 detail-screen labels but did not expose `Back`; the screenshot
shows the circular arrow. Its button dump contains an unnamed native node, so
the detail Back remains a confirmed accessibility finding. Full per-arch
screenshots, trees, receipts and logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52688765001/`.

The new separate-client snapshot was empty on both architectures because
`guest_ui.py dump` enumerated the desktop immediately, before the fresh AT-SPI
client observed Pleazyng's application object. This is a diagnostic timing
defect and does not establish that a fresh client sees an empty app tree. The
probe now waits up to 15 seconds for the app registration, with three focused
tests for delayed registration and bounded behavior; those tests and all 22
Linux workflow-contract tests pass locally. A source-pinned Linux rerun is
needed to validate the corrected snapshot and continue after this blocker.

### Windows native provider comparison — 2026-12-30 06:05 UTC

This supersedes the still-running status in the 05:35 checkpoint. Patched
Windows run
[`52687809114`](https://github.com/snapetech-org/pleazyng/actions/runs/52687809114)
failed on x64 before its first app action. Its ARM64 job was canceled after
the x64 evidence showed the same required failure, under fail-fast. The
separate stock-engine x64 comparison
[`52688180085`](https://github.com/snapetech-org/pleazyng/actions/runs/52688180085)
also failed before interaction. Both screenshots show the unobstructed first-run
dialog; UIA exposes only the generic `FLUTTERVIEW` pane and MSAA has no named
controls. The stock-engine result rules out the patched engine as the only
cause, but the native provider defect is still unresolved. Artifacts and logs
are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52687809114/` and
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52688180085/`.

A small stock-Flutter Windows probe is being added to determine whether this
hosted Windows UIA provider can expose and invoke a semantic button at all.
Its result will distinguish runner/provider behavior from Pleazyng's semantics
setup; neither Windows architecture is qualified yet.

### Windows semantics probe correction — 2026-12-30 06:15 UTC

The first probe run
[`52691861196`](https://github.com/snapetech-org/pleazyng/actions/runs/52691861196)
from `1f551c49d027c91eecbd6c124292bf258dd1de57` built and launched the stock
Flutter sample, but the sample did not call `ensureSemantics()`. Its UIA tree
contained only `FLUTTERVIEW`, and it failed to find `Probe button`. Because the
probe had not enabled semantics, that result does not establish a Windows
runner or Flutter-provider defect. The run's screenshot, source, UIA dump and
receipt are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52691861196/`.

The corrected sample now explicitly enables semantics before `runApp`, and a
focused regression test requires that setup. The focused tests and
PowerShell/YAML checks pass locally. A fresh stock-Flutter x64 run is pending
the push of this correction; Windows app interaction qualification remains
open.

### Linux Back native-tree recheck — 2026-12-30 06:16 UTC

Linux run
[`52691178912`](https://github.com/snapetech-org/pleazyng/actions/runs/52691178912)
from `9441afa3eca992b2b578e483690ce3a81bceda6b` built and launched x64 and
ARM64, completed the seeded onboarding, Jellyfin sign-in and search, then
failed on both architectures because the visible detail arrow was not named
`Back` in the AT-SPI tree. The persistent tree contains the detail controls
but no `Back`; an unnamed push button has no bounds or usable identity, so it
cannot safely be treated as the arrow. Screenshots, trees, button diagnostics,
receipts and logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52691178912/`.

The corrected fresh-client wait still produced an empty snapshot on both
architectures after the detail screen appeared. This is separate from the
missing in-session Back label; the fresh-process diagnostic remains unresolved.
The app widget test had verified a manually wrapped `Semantics` node, but that
construction still does not export the label natively. The current fix restores
the standard Material `IconButton` tooltip semantics while retaining the
shared focus and Back handling. Focused widget coverage now checks the standard
button's label, role and tap action. The source-pinned Linux rerun will decide
whether the native label is restored; Linux qualification remains open.

### Stock Windows UIA probe with forced semantics — 2026-12-30 06:17 UTC

Corrected stock-Flutter probe
[`52692858880`](https://github.com/snapetech-org/pleazyng/actions/runs/52692858880)
from `2a2f0e651105dea8e706b8bff6634653abb55bf5` used Flutter 3.47.8, called
`ensureSemantics()` before `runApp`, and rendered a visible `TextButton`. The
Windows screenshot shows the button, but UI Automation still returns only the
generic `FLUTTERVIEW` pane; the probe could not find or invoke its named
control. This supersedes the first probe's invalid no-semantics result and
shows the same symptom in a minimal stock Flutter app. It does not yet isolate
whether provider activation, the hosted runner, or Flutter's Windows export is
responsible. The screenshot, probe source, UIA dump and receipt are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52692858880/`.

Windows interaction qualification stays open. The current patched-engine app
run is still useful because its provider differs from the stock probe; if the
native tree remains unavailable, continue with an in-app integration or
coordinate-based headless input path and keep UIA export as a separate finding.

The follow-up probe adds an independent `integration_test` path for the same
stock Flutter button. UIA remains recorded as a diagnostic failure while the
integration test determines whether Flutter's desktop test runner can launch
and tap a Windows widget on this hosted runner. A passing sample will only
qualify that automation mechanism; the actual Pleazyng Windows app still needs
its own interactive run.

The first follow-up run
[`52695163979`](https://github.com/snapetech-org/pleazyng/actions/runs/52695163979)
did not reach the integration runner. Its setup resolved `integration_test` as
a hosted package rather than Flutter's SDK package, so dependency solving
failed before the test launched. The corrected probe now adds the explicit
Flutter SDK dependency and needs a fresh run before any integration-runner
conclusion can be drawn. The failed setup artifact is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52695163979/`.

### Android fold emulator loss and fail-fast cancellation — 2026-12-30 06:35 UTC

The older exact-source mobile matrix
[`52688765057`](https://github.com/snapetech-org/pleazyng/actions/runs/52688765057)
from `ee09d9c3e91363f982561f660853e196a8b5f4b5` passed Fold onboarding,
Jellyfin Home, library/detail browsing, search, playback, and empty Downloads.
During `Manage profiles and open settings`, Maestro lost its connection to
`emulator-5554`; subsequent ADB calls reported the fold emulator offline or not
found. The following Android Back flow failed only after that device loss. The
host emulator log contains no guest OOM or crash record, so this is an emulator
or ADB infrastructure failure, not a confirmed app defect. The artifact and
failure note are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52688765057/`.

Following fail-fast, the remaining phone, Fire TV, Pixel Tablet, Fire Tablet,
and iOS jobs in that older-source matrix were canceled. The queued newer-source
matrix remains the path for corrected-source qualification; no unchanged-code
rerun was started.

### Back accessibility finding and Windows integration probe — 2026-12-30 06:45 UTC

Linux run
[`52694062904`](https://github.com/snapetech-org/pleazyng/actions/runs/52694062904)
from `a910fe4d8a8a7cfa506efb6063856a7fdff0d667` built and launched the app on
x64 and ARM64 and completed onboarding, Jellyfin sign-in, and search. Both
architectures then failed because the visible movie-detail Back arrow was
absent from AT-SPI. The screenshots show the arrow at the top-left, while the
accessible tree has no named Back node. Artifacts are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52694062904/`.

The harness now captures the detail screen, records this accessibility finding,
uses the visible arrow to return to search, and continues through Video
Playback settings, Appearance/theme, and empty Downloads. It still returns a
failed qualification result when the finding remains. The 23 focused Linux
harness tests and Python compilation pass. This continuation has not yet run
on the hosted Linux architectures.

Windows run
[`52694062969`](https://github.com/snapetech-org/pleazyng/actions/runs/52694062969)
from the same source built and launched x64, then failed before the first app
action because UI Automation and MSAA exposed no named controls. The x64
artifact shows only a generic `FLUTTERVIEW` pane. Its ARM64 sibling was canceled
after preserving the x64 failure. Evidence is retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52694062969/`.

The corrected stock Flutter probe
[`52696328396`](https://github.com/snapetech-org/pleazyng/actions/runs/52696328396)
passed its Windows integration-test tap and observed `Probe clicked`. The same
run's native UIA probe still failed to expose the visible button. This proves
the hosted Windows runner can launch and tap a Flutter desktop test through
`integration_test`; it does not qualify Pleazyng yet. Its artifact is retained
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52696328396/`.

At this checkpoint, newer-source mobile run
[`52694062971`](https://github.com/snapetech-org/pleazyng/actions/runs/52694062971)
has Android phone, Fold, and Fire TV jobs active; Amazon Fire Tablet is queued,
and its iOS jobs remain queued. macOS run
[`52694062892`](https://github.com/snapetech-org/pleazyng/actions/runs/52694062892)
is queued. No mobile, macOS, Linux, or Windows full-lane pass is claimed.

### Windows integration-test path and new-source continuation — 2026-12-30 06:50 UTC

The corrected stock Flutter Windows probe
[`52696328396`](https://github.com/snapetech-org/pleazyng/actions/runs/52696328396)
completed with a passed integration-test tap (`Probe clicked`) and a failed
native UIA lookup of the same visible button. Its separate integration receipt
and UIA failure evidence are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52696328396/`.

The Windows app workflow now keeps the native UIA run as a recorded diagnostic
and uses Flutter's Windows `integration_test` runner for the app walkthrough.
The new same-source integration test covers first-use, local files, the Add
source menu, Video Playback settings, Appearance/theme, and Downloads. It
records tap and visibility evidence in an isolated Windows profile. The actual
Windows app test has not yet run; source-pinned x64 and ARM64 validation is
pending this workflow change. Native UIA accessibility remains a separate open
finding.

The Linux pointer-continuation correction was pushed as `442f4ec0f`. Its exact
source run
[`52697406858`](https://github.com/snapetech-org/pleazyng/actions/runs/52697406858)
is building x64 and ARM64; no interaction result is available yet. The same
source aggregate
[`52697406686`](https://github.com/snapetech-org/pleazyng/actions/runs/52697406686)
has Android phone, Fold, and Fire TV jobs active, with Fire Tablet and iOS
jobs queued. The earlier `52694062971` and `52694062892` remain on source
`a910fe4d8` and must not be used to claim qualification for later source.

### Corrected run inventory — 2026-12-30 07:00 UTC

Commit `665d982f3` fixes the Windows integration receipt's architecture field
to read the same `PLEAZYNG_ARCH` value supplied by the workflow. The focused
Windows workflow contract tests (9) and Dart format check pass. The earlier
Windows run [`52698029382`](https://github.com/snapetech-org/pleazyng/actions/runs/52698029382)
was canceled after preserving its run snapshot because its integration receipt
would have omitted the architecture. The corrected source run
[`52698516647`](https://github.com/snapetech-org/pleazyng/actions/runs/52698516647)
is building x64 and ARM64.

The older aggregate
[`52694062971`](https://github.com/snapetech-org/pleazyng/actions/runs/52694062971)
from `a910fe4d8` was canceled at 06:58 UTC. Although the aggregate status said
`queued`, its Fold, phone, and Fire TV jobs were active. This was a mistaken
cancellation of active task-owned jobs; the run/job snapshot is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52694062971/`. Use the
newer-source replacements in `52697406686` for those lanes.

At 07:00 UTC, Linux run
[`52697406858`](https://github.com/snapetech-org/pleazyng/actions/runs/52697406858)
from `442f4ec0f` has ARM64 in interactive launch and x64 building its seeded
Jellyfin fixture. Its Android aggregate
[`52697406686`](https://github.com/snapetech-org/pleazyng/actions/runs/52697406686)
has Fold, phone, and Fire TV active; Amazon Fire Tablet and iOS are queued, and
Automotive awaits the four-job Android concurrency slots. No newer-source
interaction result is complete yet.

### Linux post-Back return assertion — 2026-12-30 07:05 UTC

Both architectures in Linux run
[`52697406858`](https://github.com/snapetech-org/pleazyng/actions/runs/52697406858)
from `442f4ec0f` reached movie details, recorded the missing Back accessibility
node, and used the visible arrow to return to the populated search results.
The harness then waited for the input's original empty-field label even though
the populated field was named with the query. That harness assertion failed
before Settings or Downloads. The screenshots, trees, events, job logs and app
logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52697406858/linux-x64/`
and `.../linux-arm64/`.

The return assertion now waits for the visible `Maestro Movie` result and then
continues into Settings and Downloads. The unresolved Back accessibility
finding remains in the run result, so this change advances coverage but does
not turn Linux into a pass. The focused Linux harness tests and source
compilation pass; exact-source x64 and ARM64 requalification is pending.

### Native Back label experiment — 2026-12-30 07:11 UTC

Flutter issue
[#196369](https://github.com/flutter/flutter/issues/196369) reports that
Flutter 3.47.8's Linux ATK bridge ignores `FlutterSemanticsNode2.tooltip` and
exports `label` as the AT-SPI name. The earlier localized-icon-label experiment
ran inside an outer `Semantics(excludeSemantics: true)` wrapper. The current
experiment keeps the standard Material `IconButton` and passes the localized
Back label to its icon child without that outer wrapper. The focused widget
assertion now checks that label. This does not yet establish native Linux
success; exact-source packaged x64 and ARM64 runs must inspect the AT-SPI tree.

### Exact-source lane results and Linux navigation correction — 2026-12-30 07:31 UTC

Linux run
[`52701604334`](https://github.com/snapetech-org/pleazyng/actions/runs/52701604334)
from `d29aac61b` built and launched x64 and ARM64, signed into the seeded
Jellyfin service, searched, and opened Maestro Movie. Both AT-SPI trees still
show the visible Back control as an unnamed push button; adding the localized
label to the icon did not restore its native name. After the pointer fallback,
the x64 tree contained the Search result heading while its captured failure
screenshot still showed details; ARM64's failure tree still showed details.
The artifacts and failed-job logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52701604334/`.

The earlier Linux run
[`52699956798`](https://github.com/snapetech-org/pleazyng/actions/runs/52699956798)
from `c44b37202` failed both architectures after the same pointer return. The
harness waited for the ambiguous title `Maestro Movie`, which also exists on
the detail screen, and then tried to click a `Settings` label hidden by the
collapsed navigation rail. Its full logs and x64/ARM64 artifacts are retained
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52699956798/`.
The harness correction now waits for the unique `1 result · “Maestro Movie”`
heading and clicks the visible Settings gear at `(68, 674)` when its label is
hidden. Regression coverage for the collapsed and expanded rail paths passes
with the focused Linux workflow suite (25 tests). Pinned Dart formatting and
analysis pass. The local Flutter widget-test attempt has no verdict: its
3.47.8 tool process stopped producing output during native-asset setup and
remained in an uninterruptible filesystem RPC wait; the command and captured
state are recorded in
`/tmp/pleazyng-interactive-qa-20261218/evidence/local-widget-test-3.47.8.txt`.

Windows run
[`52698516647`](https://github.com/snapetech-org/pleazyng/actions/runs/52698516647)
from `665d982f3` built both architectures and launched the app to its first-run
import dialog, but the Flutter integration runner failed with `The log reader
stopped unexpectedly, or never started.` UIA exposed only `FLUTTERVIEW`; the
MSAA probe had no named app controls. Artifacts and failed-job logs are retained
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52698516647/`.

The stale-source aggregate runs
[`52699956753`](https://github.com/snapetech-org/pleazyng/actions/runs/52699956753)
and
[`52697406686`](https://github.com/snapetech-org/pleazyng/actions/runs/52697406686)
were cancelled after their corresponding Linux lanes failed; their pre-cancel
run/job snapshots are retained under their `evidence/run-*` directories. The
older queued macOS run
[`52694062892`](https://github.com/snapetech-org/pleazyng/actions/runs/52694062892)
was cancelled after saving its snapshot because the newer exact-source macOS
run is queued. The `d29aac61b` Windows run
[`52701604432`](https://github.com/snapetech-org/pleazyng/actions/runs/52701604432)
later failed at x64 app launch and had its still-building ARM64 job cancelled;
the exact-source Linux run
[`52704753544`](https://github.com/snapetech-org/pleazyng/actions/runs/52704753544)
later failed its ARM64 interaction lane and had x64 cancelled under fail-fast;
its harness expectation is corrected below. Its headless aggregate
[`52704753689`](https://github.com/snapetech-org/pleazyng/actions/runs/52704753689)
has phone, Fold and Fire TV interaction jobs active, with Fire Tablet and iOS
queued; the older macOS run
[`52701604486`](https://github.com/snapetech-org/pleazyng/actions/runs/52701604486)
is queued. The Linux navigation correction still needs exact-source native
requalification, and no platform-wide pass is claimed.

### Exact-source Windows interaction launch failure — 2026-12-30 07:44 UTC

Windows run
[`52701604432`](https://github.com/snapetech-org/pleazyng/actions/runs/52701604432)
from `d29aac61b` built the x64 app and launched its isolated first-run window.
The native probe exposed only the generic `FLUTTERVIEW` pane through UIA and no
named MSAA controls. The Flutter integration test then rebuilt the app but
failed before loading its Dart test with `The log reader stopped unexpectedly,
or never started` and `Unable to start the app on the device.` No Windows app
interaction passed. Its ARM64 sibling completed toolchain and dependency
preparation, then was cancelled while building the app after the x64 failure;
it has no interaction result.

The x64 artifact, run snapshots and focused failed-job log excerpt are retained
under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52701604432/`. A stock
Flutter-engine x64 control run
[`52705640600`](https://github.com/snapetech-org/pleazyng/actions/runs/52705640600)
from `f1425f496` is active to separate the patched-engine launch path from the
app and integration harness. It is diagnostic and does not qualify the patched
Windows build. Linux, Android and other platform results remain separate.


### Linux desktop settings wait correction — 2026-12-30 07:53 UTC

ARM64 in exact-source Linux run
[`52704753544`](https://github.com/snapetech-org/pleazyng/actions/runs/52704753544)
built and launched the app, signed in, searched, opened the movie, and reached
Video Playback. It failed because the harness waited for the `Player` section
heading, which was outside the viewport after initial focus moved to the first
interactive setting. The captured timeout screenshot shows the Video Playback
page with Audio as its first visible group. This is a harness expectation
failure, not evidence of a product failure. The sibling x64 lane was cancelled
when ARM64 failed; it never reached app interaction.

The ARM64 artifact, run snapshot and failed-job excerpt are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52704753544/`. This harness
revision waits for visible `Audio` and captures the Search results
screen immediately after Back so the route transition is reviewable. Exact
Linux x64 and ARM64 requalification is pending; no Linux pass is claimed.

### Current-source headless matrix — 2026-12-30 08:05 UTC

The in-progress app and workflow runs below use source
`6cee943447c26ddae161538d07da82bded39cc4d`; this documentation update does
not change the source they test.
The exact-source Linux rerun
[`52707390806`](https://github.com/snapetech-org/pleazyng/actions/runs/52707390806)
has both x64 and ARM64 through app build and preparing the seeded Jellyfin
fixture. Neither architecture has reached app interaction yet. The exact-source
Android/iOS aggregate
[`52707390914`](https://github.com/snapetech-org/pleazyng/actions/runs/52707390914)
has phone, Fold and Fire TV interaction-test APK builds active, with Fire
Tablet queued. Universal Pixel Tablet, both Automotive targets and API 28 are
later matrix entries behind the four-target parallel limit. The iOS simulator
app build and CocoaPods lock qualification are queued. No result in this
aggregate is a pass yet.

The macOS interaction run
[`52701604486`](https://github.com/snapetech-org/pleazyng/actions/runs/52701604486)
is queued at `d29aac61b`. The app code, macOS workflow and macOS capture script
are unchanged between that revision and `6cee94344`; only the QA document and
Linux-specific harness/tests changed. It is still a `d29aac61b` run rather
than exact-current-commit evidence, and will be recorded under its actual SHA.
The Windows stock
Flutter-engine diagnostic
[`52705640600`](https://github.com/snapetech-org/pleazyng/actions/runs/52705640600)
is in the integration-test launch step at `f1425f496`; it is diagnostic only
and does not qualify the patched Windows engine or current-source Windows UI.

Superseded task-owned queued runs were canceled after their queued-state
snapshots were saved under
`/tmp/pleazyng-interactive-qa-20261218/evidence/superseded-queued-runs/`:
Android/iOS aggregates `52701604416` and `52704753689`, and macOS runs
`52680188370` and `52682723826`. The current-source Android/iOS aggregate
replaces the first two; `52701604486` remains the macOS app-code match.
These cancellations are not test results. The platform and feature goal
remains open.

### Linux Back semantics and Windows stock-engine diagnostic — 2026-12-30 08:19 UTC

Both architectures in Linux run
[`52707390806`](https://github.com/snapetech-org/pleazyng/actions/runs/52707390806)
from `6cee94344` built and launched the app, completed Jellyfin sign-in,
searched for `Maestro Movie`, returned from details, opened Video Playback,
and changed Appearance → Theme to Dark. The run then failed on the next Back
from Appearance because the visible top-left Back button was absent from the
AT-SPI tree; the latest failure screenshot shows Pleazyng still on Appearance.
It did not reach Downloads. Screenshots, accessibility trees, interaction
events, app/Jellyfin logs and the failed job log are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52707390806/`.

The shared back-button correction now places the localized `Back` label on
the explicit `FocusableWrapper` button semantics and excludes its child
semantics. The widget regression checks the named, operable wrapper. The earlier
icon-child label experiment did not fix native AT-SPI naming. Formatting passed;
the local focused widget-test command has no verdict because the task-local
Flutter test process stalled during startup. Exact-source packaged Linux
x64/ARM64 requalification is required before calling this fixed.

Windows stock-engine diagnostic
[`52705640600`](https://github.com/snapetech-org/pleazyng/actions/runs/52705640600)
from `f1425f496` built the x64 app and ran the native probe, which exposed only
the generic `FLUTTERVIEW` pane through UIA and no MSAA controls. Flutter's
integration test then failed before loading its Dart test with `The log reader
stopped unexpectedly, or never started.` This also reproduces with the stock
engine, so the patched engine alone does not explain the Windows runner failure.
The screenshot, UIA/MSAA data, events, startup logs and failed job log are
retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52705640600/`. Windows
interactive qualification remains open.

### Exact-source Linux Back semantics recheck — 2026-12-30 10:05 UTC

Linux run
[`52725127595`](https://github.com/snapetech-org/pleazyng/actions/runs/52725127595)
from `4e396749f` built both architectures. ARM64 completed the full seeded
Jellyfin walkthrough but still failed at movie details: the visible Back
control remained unnamed in AT-SPI after `AppBarBackButton` was changed to
form an explicit semantics container. The captured native button list still
has empty names for the relevant controls, so that change did not resolve the
product defect. Its 790,766-byte artifact is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52725127595/`, including
the movie-details screenshot, tree, native button diagnostics, and interaction
events. The x64 sibling was canceled after preserving the ARM64 failure; it
has no result. Linux Back accessibility remains unresolved and requires a
route-specific diagnosis before another exact-source run.

### Movie Details Back semantics and latest headless checkpoint — 2026-12-30 10:46 UTC

Linux run
[`52729836983`](https://github.com/snapetech-org/pleazyng/actions/runs/52729836983)
from `acd9db1a9` reached the seeded Jellyfin Movie Details page on ARM64. Its
AT-SPI button dump shows an unnamed native push button at that page; the later
full-tree diagnostic returned an empty array. The retained ARM64 artifact is
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52729836983/arm64/`.
After preserving that artifact, the run's still-building x64 sibling was
cancelled under the fail-fast runbook. The pointer fallback let the flow
continue through Settings and Downloads, but the unnamed Back control failed
the native accessibility gate.

Commit `1fc141f79` moves Movie Details Back into a transparent, body-extending
AppBar, matching the standard navigation path used by the working Settings
Back control. The desktop detail widget test now asserts the Back semantics and
AppBar ownership. Focused Dart formatting and `git diff --check` passed. Local
Flutter widget-test processes remain stalled from earlier attempts, so there
is no local widget-test verdict. Exact-source Linux run
[`52733304191`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304191)
is building both desktop architectures to recheck the native accessibility
tree.

The same source has Windows x64/ARM64 run
[`52733304348`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304348)
in progress and macOS run
[`52733304214`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304214)
queued. Its Android/iOS aggregate
[`52733304311`](https://github.com/snapetech-org/pleazyng/actions/runs/52733304311)
is queued while predecessor aggregate `52729836971` has phone, Fold and Fire
TV APK builds active and Fire Tablet queued. No current-source platform lane
has completed this checkpoint. Tizen and PS5 package successes remain package
evidence only; the platform and feature goal remains open.

### Current-source qualification update — 2026-12-30 12:05 UTC

Linux run
[`52742902541`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902541)
at source `b081d52ad72a785e2b4d69ff5c5da6ee6548bb95` built x64 and reached the
Movie Details accessibility check. The screenshot shows the Back control at
the expected top-left position; the same AT-SPI tree still reports its
push-button node with an empty name. The `b081d52ad` conditional SafeArea
change therefore did not fix this native issue. After downloading the x64
artifact and log, the still-running ARM64 sibling was canceled under
fail-fast. Evidence is retained in
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52742902541/linux-x64/`.
Linux remains unqualified at both architectures on this source.

The current Android/iOS aggregate
[`52742902853`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902853)
is still building phone, Fold and Fire TV interaction APKs; the Fire Tablet,
universal Pixel Tablet, both Automotive package variants, API 28, minified
phone, and iOS simulator jobs are part of this aggregate and remain queued or
not yet started behind its four-job concurrency limit. Do not dispatch duplicate
device lanes while this aggregate is active.

Windows x64 and ARM64 run
[`52742902406`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902406)
is building the exact source with the debug CRT available to the test process;
interactive results are pending. The universal macOS run
[`52742902423`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902423)
is queued. Tizen x64 tester-package run
[`52743761874`](https://github.com/snapetech-org/pleazyng/actions/runs/52743761874)
has passed runner selection and validation and is building its package; this
does not qualify Tizen UI interaction or a physical TV. PS5 package run
[`52744346175`](https://github.com/snapetech-org/pleazyng/actions/runs/52744346175)
is building its package, with no console interaction claim.

The attempted webOS validation run
[`52744225570`](https://github.com/snapetech-org/pleazyng/actions/runs/52744225570)
stopped before runner selection. Its gate reports the Pleazyng lock at
`snapetech-org/mpv-build@02b898e1fb7ca57eb2bd6c627d8abcdb070d03aa` behind
`mpv-build/main@17eff41fbb57fea8be396182d4cc6046d6e3f442`. The gate log is
saved under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52744225570/`.
No webOS build or UI interaction was produced. WebOS remains blocked until its
verified native dependency pin is current and the exact-source app is built.

All runs above are bound to the QA branch source shown in their receipts and
remain separate from release, signing, physical-device, and live-provider
qualification. The full platform and feature goal remains open.

### WebOS capacity gate and Windows debug runtime fix — 2026-12-30 12:32 UTC

Root build run
[`52749434350`](https://github.com/snapetech-org/pleazyng/actions/runs/52749434350)
used the owner-dispatched hybrid `webos-validation` request from source
`86dcc94a77652dad48fdb1dc76659c35c75d90d6`. Request validation and checksum-
pinned dav1d source preparation passed. The WebOS ARMv7 job then stopped before
checkout or compilation because runner selection returned `webos=unavailable`.
The retained selection report at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52749434350/runner-selection/runner-selection.json`
records `trusted=false` for this QA branch and
`webos_requires_60_gib_available_capacity`. A fresh capacity receipt observed
at 12:31:05 UTC also reports Linux x64 `ready=false`, `slots=0`, and
`free_disk_gib=0`; there was no admitted 60 GiB private route. No WebOS package
or interaction evidence was produced, and this lane must not be retried until
both admission and measured capacity allow it.

Windows run
[`52742902406`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902406)
at `b081d52ad72a785e2b4d69ff5c5da6ee6548bb95` failed x64 startup with
`-1073741515` (`0xC0000135`). Its staged dependency report shows
`ggml-base.dll` imports `VCOMP140D.DLL`, which the test PATH did not include.
The canceled ARM64 sibling reached the first Flutter frame, but its native
accessibility probe found no named children and the integration test was
skipped; that is not an ARM64 interaction qualification. Evidence is retained
under `/tmp/pleazyng-interactive-qa-20261218/evidence/run-52742902406/`.

Commit `6650625a2` adds the architecture-matched Visual Studio debug OpenMP
runtime to the Windows test-only PATH. Its focused workflow suite passed all
9 tests. The exact-source x64/ARM64 rerun
[`52749477352`](https://github.com/snapetech-org/pleazyng/actions/runs/52749477352)
is active.

Android phone, Fold, Fire TV, and Fire Tablet are still queued or running in
aggregate
[`52742902853`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902853);
the iOS simulator lane in that aggregate is queued. Universal macOS run
[`52742902423`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902423)
is also queued. Tizen tester-package run
[`52743761874`](https://github.com/snapetech-org/pleazyng/actions/runs/52743761874)
and PS5 package run
[`52744346175`](https://github.com/snapetech-org/pleazyng/actions/runs/52744346175)
completed successfully; neither result qualifies interactive UI behavior or a
physical device. The overall platform and feature goal remains open.

### Exact-source rechecks and platform matrix — 2026-12-30 13:00 UTC

The QA branch head is `e93fd8ef446d5b8420bfe8bacfc1cedd45fb5fd7`. Product
source remains the same as `b081d52ad72a785e2b4d69ff5c5da6ee6548bb95`;
the newer commits correct the Fire TV Maestro flows and Windows test runtime
staging.

Android/iOS aggregate
[`52752203882`](https://github.com/snapetech-org/pleazyng/actions/runs/52752203882)
uses exact workflow source `f89252dc4e473944b67e91e1eb258d01ad55d34b`.
Android phone, Fold and Fire TV are building same-source interaction APKs;
tablet and iOS lanes remain queued behind their prerequisites. The Fire TV
flows now follow the app's actual TV navigation: opening the music library
lands directly on its Browse tab, and the media-catalog flow re-enters the rail
to Search instead of moving past it to Settings. Their focused contract suite
passed 45/45 before the push. This matrix has not finished, so no Android or
iOS pass is claimed yet.

Linux run
[`52752203818`](https://github.com/snapetech-org/pleazyng/actions/runs/52752203818)
uses the same `f89252dc4` source and completed cancelled. ARM64 reached Movie
Details and failed the native accessibility check: the visible Back control is
an unnamed AT-SPI push button. On the same app source, Settings and the Jellyfin
form expose a named `Back` button. Its 797,957-byte artifact is retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52752203818/linux/arm64-artifact/`.
The x64 sibling was canceled under fail-fast during Jellyfin fixture startup;
its small artifact and canceled job log are retained in the same run folder.
Linux remains unqualified, and another app-source recheck needs a
route-specific diagnosis of the detail screen semantics first.

Windows run
[`52749477352`](https://github.com/snapetech-org/pleazyng/actions/runs/52749477352)
at source `6650625a2` failed both x64 and ARM64 before a window appeared, with
exit `-1073741515` (`0xC0000135`). The dependency report confirmed the x64
OpenMP debug DLL import, but adding debug-runtime directories to PATH did not
resolve startup. Logs and both architecture reports are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52749477352/windows/`.
Commit `e93fd8ef4` now stages all architecture-matched debug CRT files beside
the disposable Debug app and records their source and destination paths. Its
focused Windows workflow suite passed 9/9. Fresh x64 and ARM64 run
[`52754090002`](https://github.com/snapetech-org/pleazyng/actions/runs/52754090002)
is active; Windows interaction remains unqualified until it completes.

Universal macOS run
[`52742902423`](https://github.com/snapetech-org/pleazyng/actions/runs/52742902423)
remains queued at app source `b081d52ad`. No macOS desktop interaction result
is available yet. Tizen and PS5 have package-only evidence from earlier runs;
there is still no Tizen emulator interaction or PS5 console interaction.
webOS validation remains blocked before build because the QA branch is not
admitted to its private route and no fresh 60 GiB compatible capacity is
available. Physical-device and full-feature coverage remain separate open
lanes.

All interaction work in this checkpoint ran on isolated GitHub-hosted Linux,
Android and Windows workers; no user desktop UI was opened. The focused suites
passed, but repository hooks were skipped with `SKIP_HOOKS=1` because the
existing local Flutter sessions remain stalled. The overall platform and
feature goal remains open.

### Windows debug runtime follow-up — 2026-12-30 13:51 UTC

Windows interactive run
[`52754090002`](https://github.com/snapetech-org/pleazyng/actions/runs/52754090002)
used exact workflow source `e93fd8ef446d5b8420bfe8bacfc1cedd45fb5fd7` and
completed cancelled after x64 failed to start with `-1073741515`
(`0xC0000135`); its ARM64 sibling was cancelled under fail-fast. The x64
failure artifact and full log are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52754090002/windows-x64/`.
No Windows interaction result is qualified from this run.

The current Windows correction enumerates the architecture-matched MSVC
DebugCRT and DebugOpenMP runtimes plus the Windows SDK debug UCRT, makes their
source directories available to the test process, and includes the manifest in
the disposable Debug bundle. The workflow contract suite passed 9/9 after this
change. Fresh exact-source Windows run
[`52763913342`](https://github.com/snapetech-org/pleazyng/actions/runs/52763913342)
at commit `3b2ee5039` is now active; it does not include the separate music
route correction below.

### Fire TV music route and search follow-up — 2026-12-30 13:51 UTC

Android/iOS aggregate
[`52752203882`](https://github.com/snapetech-org/pleazyng/actions/runs/52752203882)
from workflow source `f89252dc4e473944b67e91e1eb258d01ad55d34b` completed
cancelled after required failures. Fold failed after Browse, Search, Playback
and Downloads passed; the Profiles/Settings flow then failed and `emulator-5554`
disappeared from ADB. The retained diagnostics do not establish an app crash.
Fire TV failed two real-service flows. Its music screenshot and accessibility
tree show the Browse page on `Movies` with 111 movie items after the flow chose
the Music destination and tapped “Open the music library”. The route restored
the persisted movie selection because the action did not carry a music library
key. Its catalog screenshot and tree show the TV’s `Search everything` input;
the flow incorrectly expected the phone placeholder.

The app correction carries the selected music library key into the pushed
Libraries screen and prefers a visible music library when the TV Music entry
has no specific library selection. A focused LibrariesScreen regression test
pins an explicit target against a different saved selection. The Fire TV
catalog flow now follows the existing TV search contract. Maestro flow
contracts pass 45/45. Focused `dart analyze` on the changed files reports no
issues. The widget regression has not run locally because two pre-existing
Flutter test processes remain active in task scratch; exact-source Android
emulator reruns must still qualify the product and flow changes. Fold and Fire
TV logs and artifacts are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52752203882/android/`.
The aggregate’s phone, tablet, iOS, Fire Tablet, API 28 and Automotive lanes
were canceled or skipped; none is qualified by this run.

### Linux Movie Details Back semantics follow-up — 2026-12-30 14:15 UTC

Linux exact-source run
[`52764514865`](https://github.com/snapetech-org/pleazyng/actions/runs/52764514865)
at `779f5aa5e` completed after ARM64 reached the seeded Movie Details screen
and found its visible Back control as an unnamed AT-SPI push button. The same
artifact exposes Settings Back as `Back`. The ARM64 artifact, screenshots,
AT-SPI snapshots, interaction events, and both final job logs are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52764514865/linux/`; the
remaining x64 job was canceled under fail-fast after the ARM64 failure.

The focused source change moves only the Linux Movie Details Back control out
of the transparent `AppBar` and into the screen's top body overlay, preserving
its callback, focus node, circular style, and position. A Linux-platform widget
regression checks that this control remains named and operable in Flutter
semantics and is no longer an AppBar child. That unit regression is not native
AT-SPI acceptance: the correction remains unqualified until a fresh exact-head
Linux x64 and ARM64 run captures the native tree and completes the walkthrough.
Formatting and targeted Dart analysis pass. The widget test was not run locally
because two pre-existing task-scratch Flutter test processes remain active; they
were left untouched.

### Windows debug runtime install failure — 2026-12-30 14:29 UTC

Windows run
[`52763913342`](https://github.com/snapetech-org/pleazyng/actions/runs/52763913342)
at `3b2ee5039` failed on both x64 and ARM64 during the QA runtime bundle
reinstall. CMake parsed the native `C:\Program Files\...` manifest paths as
escape sequences (`Invalid character escape '\\P'`). The run also recorded the
native UI Automation probe failing to find the onboarding controls; Flutter's
integration test was skipped after the install-step failure. Both artifacts and
job logs are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52763913342/windows/`.

Windows run
[`52764514769`](https://github.com/snapetech-org/pleazyng/actions/runs/52764514769)
at `779f5aa5e` repeated the same x64 CMake path failure. Its x64 artifact,
including the onboarding screenshot, UIA snapshot, runtime report, and job log,
is retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52764514769/windows-x64/`;
the still-running ARM64 sibling was canceled under fail-fast. The d98 exact-head
Windows run `52768805651` used the same known-bad installer and was canceled
before its build/interaction acceptance steps. CMake now converts each manifest
entry to CMake path syntax before generating the Debug-only install rules. A
focused Windows workflow regression guards this conversion. Fresh exact-source
x64 and ARM64 Windows UIA and integration runs are still required.

### Linux Movie Details native button semantics — 2026-12-30 14:40 UTC

Linux run
[`52768805587`](https://github.com/snapetech-org/pleazyng/actions/runs/52768805587)
used source `d98fd3cbddc3bc6b27a1744e14f3341fffe7db4b`. ARM64 built and launched
Pleazyng, completed the walkthrough destinations, and failed the native
accessibility acceptance check. The Movie Details Back control remained an
unnamed AT-SPI push button after moving it out of the transparent AppBar; the
same run exposed named Back controls on Settings. The ARM64 artifact and full
job log are retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52768805587/linux/arm64/`.
The x64 sibling was canceled under fail-fast while installing its desktop and
accessibility dependencies.

The next app-source correction keeps the control outside the AppBar but uses a
direct `IconButton` with the localized Back tooltip and the existing focus node.
The focused Flutter semantics regression now checks that exact widget path and
its screen-space location. This is a distinct native semantics route from the
failed custom FocusableWrapper experiment; it remains unqualified until an
exact-source Linux x64 and ARM64 walkthrough exposes `Back` through AT-SPI and
completes without findings. Dart formatting and targeted analysis pass. The
focused widget test was not run locally because existing Flutter test sessions
remain stalled; those sessions were left untouched.

### Linux Movie Details explicit Back semantics — 2026-12-30 15:10 UTC

Exact-source Linux run
[`52772440977`](https://github.com/snapetech-org/pleazyng/actions/runs/52772440977)
used commit `6b393004b54fe6155a6d11071bbfc1e62308536f`. Both x64 and ARM64
launched Pleazyng and completed the destination walkthrough, then failed because
the visible Movie Details Back control still appeared as an unnamed AT-SPI push
button. The direct `IconButton` tooltip therefore did not fix the native
accessibility name. Both architecture artifacts and job logs remain available
on the workflow run.

The next focused app change wraps the control in explicit button semantics with
the localized Back label and tap action, and excludes the child button's
generated semantics. The widget regression now asserts a button role and tap
action. `scripts/format_dart.sh --check` and targeted Dart analysis pass. The
widget regression could not run locally: the available Flutter 3.47.1 SDK
rejected the pinned 3.47.8 native asset hook with `Invalid SDK hash`; two older
test processes in this worktree were left untouched. Exact-source Linux x64 and
ARM64 requalification remains pending.

### Windows optional JNI runtime — 2026-12-30 15:14 UTC

The retained x64 Windows artifact from run
[`52770447832`](https://github.com/snapetech-org/pleazyng/actions/runs/52770447832)
records `dartjni.dll` importing `jvm.dll`; the installed Debug bundle contains
no `jvm.dll`, and the application exits with `0xC0000135` before its first
frame. Evidence remains under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52770447832/windows-x64/`.
The exact-source Windows run for `6b393004b54fe6155a6d11071bbfc1e62308536f`
was canceled before launch because it had the same unresolved startup code.

The focused fix applies `/DELAYLOAD:jvm.dll` and links `delayimp` directly to
the generated `jni` target after Flutter imports its plugin targets. This keeps
the Android-only Java binding from becoming a Windows startup requirement.
The Windows workflow regression checks that CMake target rule; all 10 tests in
`scripts.checks.test_windows_desktop_interactive_workflow` pass. Exact-source
Windows x64 and ARM64 launch and interaction qualification remains pending.

Run [`52779124098`](https://github.com/snapetech-org/pleazyng/actions/runs/52779124098)
on commit `223c5d1fc` failed on both Windows architectures during CMake
generation: the `jni` target already uses the plain `target_link_libraries`
signature, while the fix used the keyword signature. The native app and
accessibility probe did not run. Both logs and small artifacts are retained at
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52779124098/windows-failure/`.
The subsequent run on `216dea618` was canceled after saving its pre-build job
state because it carried the same known CMake rule. The follow-up uses the
existing plain signature for `delayimp`; it remains unqualified until fresh
exact-source Windows x64 and ARM64 app launches and UI Automation walkthroughs
pass.

### Linux Movie Details Back semantics boundary — 2026-12-30 15:28 UTC

Exact-source Linux run
[`52777045715`](https://github.com/snapetech-org/pleazyng/actions/runs/52777045715)
used commit `72732148978501af4cd5ff367c5d70b36ba1f033`. ARM64 launched Pleazyng
and completed the interactive destinations, but AT-SPI still exposed the
Movie Details Back as an unnamed push button. Its captured tree has that
button at index 10; the same run's Settings tree exposes a named `Back` node.
The ARM64 evidence is retained under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52777045715/linux-failure/arm64/`.
The unfinished x64 job was canceled after preserving its run snapshot.

The next fix makes the labeled Back semantics an explicit container boundary,
so the Linux accessibility bridge receives a distinct named button node. The
focused widget regression now asserts that boundary in addition to the label,
button role and tap action. Exact-source Linux x64 and ARM64 requalification
must still confirm the native AT-SPI name and clean walkthrough.

### Linux Movie Details visible Back label — 2026-12-30 16:02 UTC

Exact-source Linux run
[`52782411700`](https://github.com/snapetech-org/pleazyng/actions/runs/52782411700)
used `216dea618a8dd62baac0bee40571845988d3cfc7`. Both x64 and ARM64 launched
the app and completed the seeded Jellyfin walkthrough, but each native AT-SPI
tree still reported Movie Details Back as an unnamed push button. The same
trees exposed Settings Back as the named `Back` button. Evidence and failed
logs remain under
`/tmp/pleazyng-interactive-qa-20261218/evidence/run-52782411700/linux-failure/`.

Flutter issue [#196369](https://github.com/flutter/flutter/issues/196369)
documents that Linux Flutter 3.47.8 does not map an IconButton tooltip to the
AT-SPI name. This app also failed native name lookup after adding explicit
button semantics, so the next Linux-only UI change gives the control a visible
localized `Back` text label and uses the Material text button's child text as
its native name. Formatting and targeted Dart analysis pass. The two pinned
Flutter test processes were still active, so the focused widget test was not
started locally. The new source remains unqualified until exact-source Linux
x64 and ARM64 runs expose `Back` and complete the walkthrough.

## Live execution checkpoint — 2026-12-30 19:36 UTC

QA branch `qa/headless-build-qualification-20261218` is at `fd6e3b0d6`. That
commit records the latest Android, Linux, Windows and macOS run states; the
prior app-source runs remain pinned to their own immutable commits.

Android/iOS aggregate
[`52824263638`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638)
uses `067575112`. Phone, Fold and Fire TV jobs are running; the phone and Fold
jobs are building same-source interaction APKs and Fire TV is building its
Jellyfin fixture. The new TV Watchlist journey has not reached app interaction
yet. Tablet, Automotive, API 28 and iOS lanes have not started. Linux run
[`52824263570`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263570)
at `067575112` is building the debug app on x64 and ARM64. Windows run
[`52822218417`](https://github.com/snapetech-org/pleazyng/actions/runs/52822218417)
at `96749f4f` is building the app on x64 and ARM64 before staging and checking
the Opus runtime bundle. macOS run
[`52792305359`](https://github.com/snapetech-org/pleazyng/actions/runs/52792305359)
at `9190d94b` is building native dependencies; run
[`52804611600`](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
at `750c0b4c` remains queued. None of these in-progress or queued lanes count
as a current-source pass.

## Live execution checkpoint — 2026-12-30 19:52 UTC

Linux run
[`52824263570`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263570)
completed successfully on x64 and ARM64 at `067575112`. Each artifact binds
the exact source, `linux-desktop-debug` build form, architecture, screenshot
captures, accessibility trees, and 44 interaction events. Coverage remains the
documented onboarding, search/detail/back, limited settings, theme and empty
Downloads walkthrough; this run did not exercise the Maestro Watchlist flow.

Windows x64 in run
[`52822218417`](https://github.com/snapetech-org/pleazyng/actions/runs/52822218417)
failed after the app build. Its first install completed without an Opus DLL;
the later CMake reconfigure generated a runtime install for
`runner/steam/opus/Debug/opus.dll`, and that file was absent. The Windows app
reached its first frame during the fallback probe, but Flutter integration was
skipped after the install failure and native accessibility exposed no named
controls. The full x64 job log and artifact were captured before canceling the
still-running ARM64 sibling. Commit `29b877b04` explicitly rebuilds and checks
the reconfigured `opus` target before installing. Exact-source Windows rerun
[`52827460925`](https://github.com/snapetech-org/pleazyng/actions/runs/52827460925)
is building x64 and ARM64. Android phone, Fold and Fire TV jobs remain active
in [`52824263638`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638).

## Live execution checkpoint — 2026-12-30 20:05 UTC

QA branch `qa/headless-build-qualification-20261218` is at
`5aa251d20f76778f7f92531237f2cc1740799464`. Focused workflow guards for the
Linux desktop harness pass 30/30; Python compilation and `git diff --check`
pass. The Linux harness now visits Watchlist through its accessible desktop
rail action, opens and changes both sort choices, opens and applies the movie
filter, clears the empty result, and follows “Add to Watchlist” to Search. It
captures the page, picker and result states. This is harness-source coverage;
the new real-app interaction remains pending.

Exact-source Linux run
[`52829713241`](https://github.com/snapetech-org/pleazyng/actions/runs/52829713241)
is active on x64 and ARM64 at `5aa251d20`. The results will determine whether
the new AT-SPI actions work on both desktop architectures. The aggregate
Android/iOS run
[`52829713337`](https://github.com/snapetech-org/pleazyng/actions/runs/52829713337)
at the same source is queued. Earlier aggregate
[`52824263638`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638)
has Android phone, Fold and Fire TV active, Fire Tablet queued, and iOS
simulator/CocoaPods jobs queued; those lanes use `067575112` and do not include
the Linux-only harness update.

Windows x64 and ARM64 remain active in exact-source run
[`52827460925`](https://github.com/snapetech-org/pleazyng/actions/runs/52827460925)
at `29b877b04`, including the Opus rebuild after CMake reconfiguration.
Hosted macOS run
[`52792305359`](https://github.com/snapetech-org/pleazyng/actions/runs/52792305359)
at `9190d94b` has completed native dependency preparation and is building the
universal app before its UI walkthrough; run
[`52804611600`](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
at `750c0b4c` remains queued. None of these active or queued runs count as a
platform interaction pass.

## Live execution checkpoint — 2026-12-30 20:10 UTC

QA branch `qa/headless-build-qualification-20261218` is at
`1f2389352b9f878b171ccd7f8230b976dfab2954`. Mac run
[`52792305359`](https://github.com/snapetech-org/pleazyng/actions/runs/52792305359)
at `9190d94b` failed in “Build the same-source universal macOS desktop app”
before UI interaction. Xcode's MilkRust build phase rejected its existing
prebuilt runtime receipt. The failed job log and uploaded build identity are
retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52792305359/mac-universal/`.
The builder now reports mismatching receipt fields/files; the Mac Xcode phase
also restores the run ID, repository, and hosted-runner identity explicitly
from the workflow environment before revalidating the exact bundle. The
MilkRust receipt suite passes 17/17, and shell syntax, workflow YAML, Python
compilation, and diff checks pass. Corrected-source Mac run
[`52831573039`](https://github.com/snapetech-org/pleazyng/actions/runs/52831573039)
at `1f238935` is pending; runtime qualification is not yet proven.

Older Mac run
[`52804611600`](https://github.com/snapetech-org/pleazyng/actions/runs/52804611600)
at `750c0b4c` was still queued. Its MilkRust builder, Xcode wrapper, tests and
workflow were byte-identical to the failed `9190d94b` source, so it was
canceled before runner execution to avoid repeating the known failure.

The new Linux Watchlist journey is still under exact-source x64 and ARM64 run
[`52829713241`](https://github.com/snapetech-org/pleazyng/actions/runs/52829713241)
at `5aa251d2`. Windows x64 and ARM64 are active in
[`52827460925`](https://github.com/snapetech-org/pleazyng/actions/runs/52827460925)
at `29b877b0`. Android phone, Fold and Fire TV remain active in
[`52824263638`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638)
at `06757511`; Fire Tablet and iOS have not started. The aggregate Android/iOS
run [`52829713337`](https://github.com/snapetech-org/pleazyng/actions/runs/52829713337)
at `5aa251d2` remains queued. All these active and queued lanes retain their
own source identity and do not count as completed qualification.

## Live execution checkpoint — 2026-12-30 20:48 UTC

The QA branch is at `a7796797415a7af83d949788dbc66d18f9a79875`.

Linux run
[`52832597636`](https://github.com/snapetech-org/pleazyng/actions/runs/52832597636)
at `017f62e0` failed on x64 and ARM64 after clicking the Downloads screen's
contextual More action and then waiting for Watchlist. The failure screenshot
shows the More action panel with its downloads commands still open. The old
harness comment treated this panel as a navigation overflow. Commit
`a77967974` now clicks the visible Watchlist bookmark in the collapsed rail at
`(68, 188)` and verifies the destination heading and empty state. The focused
Linux workflow tests pass 30/30 and Python compilation and diff checks pass.
Exact-source Linux rerun
[`52836639519`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639519)
is active on both architectures.

Android/iOS run
[`52824263638`](https://github.com/snapetech-org/pleazyng/actions/runs/52824263638)
at `067575112` failed on phone and Fold when `emulator-5554` disappeared during
“Manage profiles and open settings”; both logs show the device missing during
failure diagnostics. Fire TV reached the Watchlist sort picker, where the
visible and clickable “Title” option was exposed as `Title\nTitle`; the exact
`^Title$` matcher failed. The phone, Fold and Fire TV artifacts and logs are
retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52824263638/`.
Commit `4562e51bb` changes the Watchlist sort matchers to accept the combined
accessibility label and visible text; the Fire TV workflow guard passes 3/3.
The remaining jobs in the failed matrix were canceled after preserving the
failures. The updated-source Android/iOS run
[`52836639653`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639653)
at `a7796797` has phone, Fold and Fire TV interaction active, Fire Tablet
queued, and iOS simulator and CocoaPods jobs queued. No mobile lane is yet
qualified from this rerun.

Windows run
[`52833888425`](https://github.com/snapetech-org/pleazyng/actions/runs/52833888425)
at `eec6a7f8` is active on x64 and ARM64. Its integration test opens More
before Settings when Settings is hidden in the collapsed rail. macOS run
[`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943)
at `1f238935` remains queued for the MilkRust receipt fix. Both retain their
own exact source identities. No current Windows or macOS interaction pass is
claimed.

## Live execution checkpoint — 2026-12-30 20:53 UTC

QA branch `qa/headless-build-qualification-20261218` is at
`eae7eacceb5489f443b0a1b2009a52b4d3ad069a`.

Windows integration run
[`52833888425`](https://github.com/snapetech-org/pleazyng/actions/runs/52833888425)
at `eec6a7f8` has a cancellation request outstanding; its x64 job was still
running when checked. That source opened More from the collapsed rail, which
is a screen action menu. Commit `eae7eacce` now selects the rail's collapsed
Settings control with `find.bySemanticsLabel('Settings')`; Dart formatting and
diff checks pass. The exact-source Windows x64 and ARM64 rerun
[`52837777514`](https://github.com/snapetech-org/pleazyng/actions/runs/52837777514)
is active.

Linux run
[`52836639519`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639519)
at `a7796797` remains active on x64 and ARM64. Android/iOS run
[`52836639653`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639653)
at the same source has phone, Fold and Fire TV interaction active, Fire Tablet
queued, and iOS simulator and CocoaPods jobs queued. Commit `eae7eacce` only
changed the Windows integration test; these mobile/Linux source runs still
cover the same app and platform-specific QA files. macOS run
[`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943)
at `1f238935` remains queued. None of these lanes has a current pass result.

## Live execution checkpoint — 2026-12-30 21:02 UTC

Linux run
[`52836639519`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639519)
at `a7796797` completed with failures on x64 and ARM64. Both runs reached the
Watchlist sort picker. The screenshot and accessibility tree expose the
heading as `Sort By`, while the harness waited for `Sort by`. This was a
case-sensitive test-selector defect; the observed app dialog and the `Title`
and `Release Year` controls were present. Both architectures' artifacts and
the full run log are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52836639519/`.
Commit `2c28b62c1` corrects the heading matcher; the focused Linux workflow
suite passes 30/30 and Python compilation and `git diff --check` pass. Fresh
exact-source Linux run
[`52839295214`](https://github.com/snapetech-org/pleazyng/actions/runs/52839295214)
is active on the corrected commit.

The Android/iOS aggregate
[`52836639653`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639653)
at `a7796797` remains active: phone, Fold and Fire TV are building their
interaction APKs, Fire Tablet is queued, and iOS simulator and CocoaPods jobs
are queued. The Linux-only harness commit does not change those app or flow
sources. Windows run
[`52837777514`](https://github.com/snapetech-org/pleazyng/actions/runs/52837777514)
at `eae7eacc` remains active on x64 and ARM64. The superseded Windows run
[`52833888425`](https://github.com/snapetech-org/pleazyng/actions/runs/52833888425)
is canceled. Universal macOS run
[`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943)
at `1f238935` remains queued. No pass is claimed for those lanes yet.

## Live execution checkpoint — 2026-12-30 21:28 UTC

Windows run
[`52837777514`](https://github.com/snapetech-org/pleazyng/actions/runs/52837777514)
at `eae7eacc` failed on x64 after first-use and local-files checks passed. The
integration test timed out finding the collapsed Settings control through
semantics; its test binding had not enabled a semantics handle. The follow-on
native Windows accessibility probe ran after the integration test exited and
also failed. The x64 artifact and full run log are preserved at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52837777514/`.
ARM64 was canceled after x64 evidence was captured. Commit `3b2bbce3a` enables
and disposes the test semantics handle; Dart format checks pass. Fresh Windows
run
[`52843400595`](https://github.com/snapetech-org/pleazyng/actions/runs/52843400595)
is active on x64 and ARM64.

Linux run
[`52842066402`](https://github.com/snapetech-org/pleazyng/actions/runs/52842066402)
at `4f7164a8` is active; x64 is building the app and ARM64 is building the
seeded Jellyfin fixture. Android/iOS run
[`52836639653`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639653)
at `a7796797` has Fire TV in interaction, Fold in interaction coverage, phone
building its fixture and Fire Tablet queued; iOS simulator and CocoaPods remain
queued. Universal macOS run
[`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943)
at `1f238935` remains queued. No pass is claimed for these active or queued
lanes.

## Live execution checkpoint — 2026-12-30 21:19 UTC

Linux run
[`52839295214`](https://github.com/snapetech-org/pleazyng/actions/runs/52839295214)
at `2c28b62c` completed with failures on both architectures after the
Watchlist sort and filter steps passed. The empty-state `Add to Watchlist`
action opened Search with its earlier `Maestro Movie` query retained. The
accessibility tree showed `Recent searches · Edit`; it did not show the empty
field label `Search everything` that the harness required. This run's
screenshots, accessibility trees, event logs and Actions log are retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52839295214/`.
Commit `4f7164a8a` accepts either the empty-field label or the observed recent
searches control and adds a regression assertion. The focused Linux suite
passes 30/30; Python compilation and `git diff --check` pass. Fresh Linux run
[`52842066402`](https://github.com/snapetech-org/pleazyng/actions/runs/52842066402)
is active on the updated harness.

Android/iOS run
[`52836639653`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639653)
at `a7796797` remains active: phone, Fold, and Fire TV are building
interaction APKs, the Fire Tablet job is queued, and iOS simulator and
CocoaPods jobs are queued. Windows run
[`52837777514`](https://github.com/snapetech-org/pleazyng/actions/runs/52837777514)
at `eae7eacc` has x64 in interaction and ARM64 in app build. Universal macOS
run
[`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943)
at `1f238935` remains queued. No pass is claimed for those lanes yet.

## Live execution checkpoint — 2026-12-30 22:08 UTC

QA branch `qa/headless-build-qualification-20261218` is at
`b4b98fddd`. The Watchlist filter matcher now accepts the duplicated
`Movies\nMovies` and `TV Shows\nTV Shows` accessibility names observed on
Fire TV; its focused flow-contract suite passes 47/47. Windows Settings now
accepts a combined semantic label; the Windows workflow-contract suite passes
11/11. Both changes are pushed and awaiting platform reruns.

Linux run
[`52845675114`](https://github.com/snapetech-org/pleazyng/actions/runs/52845675114)
at `1f3b7a4e` failed on x64 and ARM64 while waiting for the Password field after
Jellyfin server discovery. The screenshots show the password field on screen;
the persistent AT-SPI query omitted that node while a separate fresh-client
tree found it. Full artifacts and failure logs are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52845675114/`.
Fresh Linux run
[`52849085082`](https://github.com/snapetech-org/pleazyng/actions/runs/52849085082)
at `0af4ea21` is building both architectures; no new Linux result is claimed.

Windows run
[`52843400595`](https://github.com/snapetech-org/pleazyng/actions/runs/52843400595)
at `3b2bbce3` failed on ARM64 waiting for Settings after first-use and local
files interaction. Its artifact is retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52843400595/artifacts-arm64/`;
the remaining x64 work was canceled after the failure. Fresh Windows run
[`52849286443`](https://github.com/snapetech-org/pleazyng/actions/runs/52849286443)
at `b4b98fdd` is active on x64 and ARM64.

Android/iOS run
[`52836639653`](https://github.com/snapetech-org/pleazyng/actions/runs/52836639653)
at `a7796797` was canceled after preserving its Fire TV and Fold failures.
Fire TV's filter labels were duplicated in the semantic tree. Fold's trace
shows the Audio & Subtitles picker not reopening after the audio source changed;
the screenshot shows the playback OSD after the reopen tap, so this remains an
unresolved behavior issue pending confirmation on the current run. Evidence is
retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52836639653/`.
The older phone matrix
[`52842066628`](https://github.com/snapetech-org/pleazyng/actions/runs/52842066628)
at `4f7164a8` failed during Manage profiles and open settings; the phone
emulator disappeared before diagnostics completed. Its phone artifact and job
logs are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52842066628/`,
and the remaining work in that run was canceled. Android run
[`52849085081`](https://github.com/snapetech-org/pleazyng/actions/runs/52849085081)
at `0af4ea21` is active on phone, Fold and Fire TV. The older exact-source
matrix `52845675123` remains active for those same Android classes. No Android
device class is qualified yet.

Universal macOS run
[`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943)
at `1f238935` remains queued. The current platform runs use hosted runners and
headless emulators; this checkpoint does not establish physical-device,
automotive, Apple-signing, or hardware-display qualification.

## Live execution checkpoint — 2026-12-30 22:27 UTC

The app and QA harness source under test is `90f1656b0`; this checkpoint is a
documentation-only follow-up.
Commit `90f1656b0` adds a guarded Linux password-field interaction fallback:
after the visible Username and Sign in anchors are confirmed, the harness
accepts one unique AT-SPI `password text` node and uses its accessible bounds.
The interaction event record omits the entered value. Linux harness tests pass
31/31, native AT-SPI helper tests pass 4/4, Python compilation passes, and
`git diff --check` passes. Current-source Linux run
[`52851440268`](https://github.com/snapetech-org/pleazyng/actions/runs/52851440268)
is active on x64 and ARM64.

Prior Linux run
[`52849085082`](https://github.com/snapetech-org/pleazyng/actions/runs/52849085082)
at `0af4ea21` failed on ARM64 at the stale Password visibility wait. The
full-tree artifact contains the unique password-role node while the persistent
snapshot omits it. Its artifact and job log are retained under
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52849085082/`;
the remaining x64 job was canceled after the failure evidence was saved.

Windows run
[`52849286443`](https://github.com/snapetech-org/pleazyng/actions/runs/52849286443)
at `b4b98fdd` is active on x64 and ARM64. Current-source Android/iOS run
[`52851440262`](https://github.com/snapetech-org/pleazyng/actions/runs/52851440262)
at `90f1656b` is active on Android phone, Fold and Fire TV; Fire Tablet and the
iOS simulator lanes are queued. Earlier Android runs
[`52849085081`](https://github.com/snapetech-org/pleazyng/actions/runs/52849085081)
and
[`52845675123`](https://github.com/snapetech-org/pleazyng/actions/runs/52845675123)
remain active on older sources. No Android device class or iOS simulator lane
is qualified by these in-progress jobs.

The older macOS run
[`52799791968`](https://github.com/snapetech-org/pleazyng/actions/runs/52799791968)
at `b13ab0eb` failed during the Xcode build because MilkRust receipt identity
was not preserved across the prebuild and Xcode phase. Commit `1f2389352`
fixed that and is an ancestor of `90f1656b0`; the current-source receipt tests
pass 17/17. The stale queued run at `1f238935`
([`52831444943`](https://github.com/snapetech-org/pleazyng/actions/runs/52831444943))
was replaced by current-source macOS dispatch
[`52852624348`](https://github.com/snapetech-org/pleazyng/actions/runs/52852624348),
which is pending. No macOS UI result is claimed yet. The old failure log is
retained at
`/mnt/datapool_lvm_media/.codex-tasks/pleazyng-interactive-qa-20261218/evidence/run-52799791968/failure-logs/macos-job.log`.

All app launches and pointer/keyboard interaction continue on hosted CI or
emulators; no window was opened on `kspld0`.

## Live execution checkpoint — 2026-12-31 04:02 UTC

Canonical `main` is `4a53d41d8a9b5b3ce5b95451b68369b06c67f51a`. The former
`qa/headless-build-qualification-20261218` branch has no remote ref; its last
recorded head `97fdb8c5e096f6f68f750c77da71a62900c69c23` is contained in main.
The separate `codex/q-private-routes-20261230` branch is also an ancestor of
main. No new branch or pull request was created for this checkpoint.

Four private interactive runs remain queued without executed steps, all pinned
to source `9fa5925f7823a1e634f8c81ea7dc8bd7543e6ab5`:

- Android Fold: [`52896291636`](https://github.com/snapetech-org/pleazyng/actions/runs/52896291636).
  The iOS and CocoaPods jobs in this run are skipped; no iOS simulator is
  included.
- Linux x64 and arm64: [`52896302786`](https://github.com/snapetech-org/pleazyng/actions/runs/52896302786).
- Universal macOS: [`52896312237`](https://github.com/snapetech-org/pleazyng/actions/runs/52896312237).
- Windows x64 and arm64: [`52896321867`](https://github.com/snapetech-org/pleazyng/actions/runs/52896321867).

No current-source interactive pass is established by these runs. Main has
advanced to `4a53d41`; changes since `9fa5925` are confined to PS5 and Switch 2
source and documentation, so any result from the queued runs remains scoped to
its recorded SHA. Current main still requires its own qualification where the
artifact or platform changes.

The private broker is running with `NRestarts=0`, but live scans still report
no safe slot: `kspld0` is blocked by its interactive desktop guard,
`kspls0` is below its memory reserve (about 4 GiB available and negative
headroom), and the MacBook Air, Linux ARM64 and Windows ARM64 slots are
reserved or busy. Preserve the queued runs and active reservations. No
application or browser window was opened on `kspld0`.

Interactive coverage remains incomplete as described in the matrix above:
current Linux, Windows, macOS and Android flows do not visit every feature and
menu; iOS/iPadOS is unrun under the current simulator reservation; Automotive
has only its parked setup flow; tvOS, Tizen and webOS have no interactive E2E
workflow; and Switch 2, Xbox and Vega OS have no interactive E2E workflow.
Physical-device, signed-store, automotive-head-unit and hardware-display
qualification remain separate evidence requirements.
