# Private Connections: separate-client status

This status supplements [Private Connections implementation and release checks](private-connections.md). The Flutter integration does not automatically cover native PS5, Roku, Vega OS or HarmonyOS clients. Tizen shares the Flutter client and route, but its embedder, native library and package path need their own checks. The repository's browser capability is a web streaming gateway, not a standalone Pleazyng media client, so it has no Private Connections UI or route adapter.

## Current scope

| Client | Current path | Private route status | Remaining work |
| --- | --- | --- | --- |
| Samsung Tizen | Flutter client and Samsung Flutter embedder; separately built Tizen native library and TPK | Shared Flutter Private Connections screen and route. ARM tester package run `51527895589` built source `2d916889654949455056440f01cd11c417c2ec28`; inspection verified package identity, ARM architecture, bundled `lib/libpleazyng_network.so` and matching TPK checksum. The 2026-12-28 x86_64 emulator attempt built and staged the native library and a debug TPK, but the emulator rejected the TPK certificate chain before launch. | Resolve emulator signing/trust with an accepted Samsung development profile, then exercise install, profile restore, route and playback in the emulator. Retail signing and TV playback remain separate qualification. |
| Vega OS | React Native screen with a local WebView | WireGuard, Tailscale/Headscale and Tailcat use the shared Go engine through a loopback-only fixed-origin proxy. The user can paste/import WireGuard, pair Tailcat from a phone QR, open HTTPS Tailscale approval, and save a profile encrypted with a nonexportable key from Vega's app-private keystore. The 41-test Vega host suite passed on `b49ebf3`, including private-route playback and encrypted-profile behavior. | The headless virtual device rejected app installation because its image lacked the required WebView module. UI, app keystore, restored authentication and playback were not qualified on that device. |
| HarmonyOS | ArkTS `http` requests and native AVPlayer, with a separate N-API module linked to the shared Go engine | Implemented for media-server connections. WireGuard paste and QR import, Tailscale/Headscale approval, and Tailcat one-time phone pairing start the Go route. NetworkKit API calls use an app-local proxy restricted to the configured HTTP or HTTPS origin; AVPlayer receives a loopback-only media URL that preserves range requests. Profiles and tailnet state are sealed with a nonexportable AES-GCM key from HUKS; account passwords remain session-only. | Build with the Harmony SDK and qualify HUKS, profile restore, HTTP/CONNECT routing, all media request types, reconnect and native playback on supported hardware. No Harmony SDK is installed in the current build environment. |
| PS5 | [`evo_net.c`](../../ps5/integrate.py), the Pleazyng controller UI and MPV's shared request path | Implemented as a paired phone route. Scan the PS5 QR from Private Connections on a phone, compare the short code on both screens, and select an active WireGuard, Tailscale/Headscale or Tailcat route. The console encrypts the exact-server gateway profile with AES-GCM in title-private data. The shared HTTP/media hook applies the paired CA and bearer, rejects redirects, and blocks a damaged saved profile. `bash ps5/test.sh` passed 33 tests locally; exact-current-main workflow run `52535005073` passed on `614c68e12fe7adac5eaf639ba3e45322268e2256`, including PS5 and PS5 Pro app, image and corresponding-source verification. The earlier c3cda run `52530157211` failed because the build's diagnostics branch was shell-quoted incorrectly and masked the package failure; it produced no reusable package. | No PS5 emulator is available in this environment. The exact-current-main package is qualified at `614c68e`; console pairing, saved-profile restore and playback remain unqualified. The phone must stay online with Pleazyng and the private route active. |
| Roku | BrightScript `roUrlTransfer`, SceneGraph `Video`, and a one-use `PrivatePairTask` listener | Implemented as a paired phone route. The Roku shows a QR and short confirmation code; scan it in Private Connections, compare the code, and select a saved active route. Roku stores the gateway record with device-scoped `roDeviceCrypto`. API requests and native video map the exact saved server origin to the authenticated HTTPS gateway, including its CA file. The package-content test passed 1/1 on `b49ebf3`; the BrighterScript package build with zero diagnostics remains recorded at the earlier source below. | No Roku emulator is available in this environment. Store-channel, pairing, playback and route-loss behavior remain unqualified. The phone must stay online with Pleazyng and that private route active. |
| Web browser | No standalone Pleazyng media client exists in this repository. The product catalog's browser entry refers to the web streaming gateway. | No Private Connections UI or route adapter is claimed. The gateway is not a web client and does not inherit the Flutter or phone-paired integrations. |

## Verified separate-client boundaries

These findings distinguish the implemented companion route from a device-wide
VPN. PS5 and Roku do not run WireGuard or tailnet protocols themselves;
Pleazyng on the phone keeps the selected tunnel active and exposes one
authenticated media-server origin to the paired client.

### PlayStation 5

The pinned PS5 build environment uses EVO-PLAYER-PS5 revision
`3d7804bf9cd7b08857f9b75057950193ef70df48` and its PS5 SDK v0.42 toolchain.
The existing app's `evo_net_request_async` is source-patched and its native MPV
path is source-controlled, so those request and playback points can be adapted.
The missing part is a PS5-compatible userspace WireGuard and tailnet engine.

A minimal Go C-archive probe using the repository's Go 1.27.5 and the pinned
PS5 toolchain compiled into an archive. The archive's `go.o` has a `.tbss`
section marked with the TLS flag, but linking the archive into a minimal PS5
program failed in `ld.lld` with `go.o has an STT_TLS symbol but doesn't have an
SHF_TLS section`. The same error occurred with linker section garbage
collection disabled. This confirms a Go/PS5 TLS ABI link problem under the
tested toolchain, so the shared Go engine is not a drop-in PS5 archive today.
It does not prove that a separately written native engine is impossible. The
PS5 adapter now uses the source-patched shared `execute_http` path for connector
requests, artwork, byte ranges and native MPV requests. Pairing is one-use,
uses the phone gateway's authenticated encrypted envelope, and stores only the
gateway profile. This does not provide an independent console VPN. Host tests
cover pairing, encrypted persistence, exact-origin mapping and fail-closed
damaged profiles. Exact-current-main PS5 package run `52535005073` completed
successfully at source `614c68e12fe7adac5eaf639ba3e45322268e2256`. Its native
PS5/PS5 Pro app, image, corresponding source and staged-release verification all
passed. The `ps5-native` artifact is ID `18151551561`; its 341-entry application
ZIP SHA-256 is
`69abd670fea9196ee99d50b1f5004014fb0e7b851dbd645096516acf31dc193b`. The
package metadata identifies title ID `PPSA98637` and content version
`03.000.064`. Provenance is cross-build only with `console_tested=false`. This
qualifies the pinned SDK build and staged package only. Actual console pairing
and playback remain open.

### Samsung Tizen

Tizen uses the Flutter Private Connections UI and shared Go tunnel through a
separately cross-built `libpleazyng_network.so`. The package lane has its own
Samsung embedder, toolchain, native staging and TPK inspection. Public runner
run `51527895589` completed the ARM tester build from source
`2d916889654949455056440f01cd11c417c2ec28`. The downloaded TPK checksum
matched its manifest, and `package.py inspect` confirmed the app identity,
ARM architecture and bundled network library. The Tizen workflow, networking
source and package adapter are unchanged through this docs head. This is a
development-signed, non-hardware-qualified package; Samsung retail signing,
installation, secure profile restoration and private playback on a TV remain
to be tested.

### Roku

Roku's public interfaces provide Task-scoped TCP sockets, device-scoped crypto,
and SceneGraph fields for request headers and certificate files. The
implementation uses those documented pieces for a short-lived pairing listener
and routes exact-origin API and video requests through the phone gateway. Raw
sockets do not implement WireGuard or Tailscale on Roku. BrighterScript 0.73.10
parsed, validated and transpiled all 16 files; the package-content unit test is
wired into the repository guard suite and passed. Roku store behavior, native
playback and physical route-loss behavior remain unqualified.

Vega saves only the selected server, provider config and Tailscale state as an authenticated encrypted record. AsyncStorage receives only ciphertext; account passwords and media-server tokens remain session-only. Selecting a media provider loads the saved private profile into the sign-in form. The SDK's virtual device cannot install this WebView app, so the current host run does not exercise the UI, keystore or playback route.

## Required common behavior

1. Make the private route visible in the separate client. Clients with a compatible tunnel engine can manage their own route; Roku and PS5 pair one media-server origin to an active phone route. Ordinary servers keep their existing transport.
2. Import a standard WireGuard configuration by paste, file or QR where the platform supports an embedded engine. Roku and PS5 scan their one-time receiver QR in the phone app and never copy the phone's VPN private key. Treat all pairing QR contents as secrets.
3. Support Tailscale and self-hosted Headscale through the compatible client engine. Support Tailcat only through its explicit pairing and approval flow; never request an administrator credential or accept a reusable invitation.
4. Store tunnel keys and tailnet state using each OS's secure storage. Roku stores only the paired gateway record using device-scoped crypto. PS5 stores only an AES-GCM encrypted gateway record and a per-install key in title-private data; this is app-data encryption, not a hardware keystore claim.
5. Bind every route to the configured peer/server. Reject off-origin redirects and requests to any other host. Never retry a failed private request over the public connection.
6. Stop active tunnel/gateway listeners on removal or app shutdown. Roku and PS5 retain the encrypted pairing record, but the phone gateway disappears when the phone app or route stops; the client then fails closed. Preserve ordinary server behavior and keep other sessions independent.
7. Qualify API, image, HLS/DASH manifest, subtitle, range, WebSocket where used, and native-player requests. A working login alone is not acceptance.
8. Qualify the packaged app on each target architecture and supported device class. Keep host unit tests, native builds, emulator runs and physical-device results clearly distinguished.

## Historical headless verification (2026-12-28)

On Pleazyng source `2f78a2247492e67202272bc1c82ceaeeeeb2eb0f` (2026-12-28),
the shared route and the independent clients passed these headless checks:

| Coverage | Result | What it exercises |
| --- | --- | --- |
| Shared Go engine | `go vet -tags=ts_omit_logtail ./...` and `go test -count=1 -tags=ts_omit_logtail ./...` passed | WireGuard parsing and routing, Tailcat pairing, tailnet state, proxy origin policy, paired-client gateways, storage and lifecycle tests. |
| Real private playback | `PLEAZYNG_TEST_PRIVATE_PLAYBACK=1 go test -count=1 -timeout=150s -tags=ts_omit_logtail -run TestFlutterPrivatePlayback .` passed | Two in-process WireGuard peers, an HTTP server reachable only through the peer, authenticated server discovery, HLS rewriting and an authenticated byte-range segment request. |
| Flutter clients | 94 tests passed on source `2f78a224`; the focused route/playback suite passed 92 tests on source `9a94b63a` across `test/private_network_test.dart`, `test/sources/source_playback_test.dart`, `test/utils/failover_http_client_test.dart`, `test/utils/media_server_http_client_redirects_test.dart` and `test/mpv/webos_media_proxy_test.dart` | Encrypted profile restore, fail-closed route selection, redirects, transport cancellation, failover behavior and native-player playlist/range handling. |
| Vega OS client | `npm test --prefix vega`: 39 tests passed | Private profile validation, encrypted-profile restore, API/library/playback requests without direct fallback, compatibility playback kept on the private route, and a single local retry after decoder rejection. |
| Roku client | BrighterScript 0.73.10 produced the Roku package with zero diagnostics; `roku/tests/test_private_connection_package.py`: 1 test passed | Required pairing adapter, QR generator, crypto support and notices are present in the package. No Roku emulator was available. |
| PS5 host suite | `bash ps5/test.sh`: passed, including 16 Python tests and C++ host fixtures | Controller, package contracts, reader path, and host rendering fixtures. Console pairing and playback remain unqualified. |
| Separate-client package gates | `python3 -m unittest scripts.packaging.test_platform_package_gates -v`: 8 tests passed | Validates HarmonyOS, Vega and Roku package wrapper behavior with test fixtures; it does not replace a real HarmonyOS SDK build or device qualification. |

The Go, Vega, Roku, PS5 and package-gate checks ran on Linux x64 at source `2f78a2247492e67202272bc1c82ceaeeeeb2eb0f`. The focused 92-test Flutter route/playback suite ran at `9a94b63a8ae1aa887b8ce2fcb3ed69938ccdfad3`. At that time, `origin/main` was `33d6c73eb980ea866372c4feb6b06b18f0216aed`; later commits changed HDR/media behavior, including separate PS5 Dolby Vision code, while the private-network engine and focused Flutter suite remained unchanged. A broader supplemental run including `test/mpv/tizen_hdr_surface_test.dart` stopped progressing at its surface-replacement widget teardown and was terminated; that unrelated test is not counted as a pass. The HarmonyOS SDK and virtual device were absent in that build environment, so its app and native adapter could not be compiled there. Roku and PS5 emulators were unavailable. The historical emulator coverage and failures from that task are recorded below.

## Historical emulated UI verification (2026-12-28)

No physical device was used. The interactive Android, Linux and Tizen attempts
used task-created emulators or a task Xvfb display at source
`238c47791193b344f49c482d8606ed50ebaac862`. The shared Private Connections
directories `lib/private_network` and `native/private_network` are byte-for-byte
unchanged between that source and current main `33d6c73eb980ea866372c4feb6b06b18f0216aed`.
The later host suites verified the route logic, but the older full application
binaries are not exact-current-main builds.

| Client or surface | Emulated check | Result and limit |
| --- | --- | --- |
| Android phone, API 36 x86_64 | Ran the product app in a task-created Android emulator. Imported a synthetic WireGuard QR image using the Android document/image picker, saved and activated the route, used the in-app Test action against the local WireGuard peer, force-stopped and relaunched the app, and tested the automatically restored route again. | Import, save, active route and relaunch restore passed on this artifact. The camera scanner opened, but camera-based QR decoding was not demonstrated. This used a local synthetic peer, not a live Tailnet, Headscale control server or Tailcat service. |
| Android TV, API 36 x86_64 | Attempted the product app, then exercised the real `PrivateConnections` widget in a TV harness with D-pad focus and activation and the local peer Test action. | The product app stalled at startup with a black/loading screen and Dart VM startup errors. The widget harness rendered and its Test action passed. The TV document-picker flow did not complete, so QR file import is not qualified for this emulator. |
| Linux desktop, X11/Xvfb | Rendered the real `PrivateConnections` widget and activated Test against the local WireGuard peer. | UI and tunnel reachability passed. The harness supplied the route in memory; Linux profile save/restore did not complete, so persistence is not qualified by this run. |
| Samsung Tizen 10 x86_64 emulator | Rebuilt the x64 native library, staged the private-network package inputs and created a debug TPK with a task-local development profile. | The emulator rejected installation before launch with `Invalid certificate chain with certificate in signature`. No trust check was bypassed. Tizen UI, route, secure profile restore and playback were not exercised. |
| Vega virtual device | Attempted to install the WebView-based Vega app in its SDK virtual device. | The image did not contain the required WebView module and rejected installation before launch. The current-main host tests and package gate passed, but no Vega UI, app keystore or playback route was exercised. |
| iOS, tvOS, macOS, Windows, Fire OS and webOS | The Flutter Private Connections, redirect, failover and player-proxy suites ran on Linux; the webOS proxy suite is included. | No Private Connections-specific native simulator run completed for these targets in this task. Their platform secure storage, file/camera integration and package behavior remain unqualified by the shared Flutter tests. |
| HarmonyOS | Ran the fixture-based separate-client package gates. | The 8 package-gate tests passed, but there is no local Harmony SDK or virtual device; no ArkTS/N-API build or route UI was exercised. |
| Roku and PS5 | Ran host package and application suites. | No Roku or PS5 emulator is available here. These results qualify host code and package contracts only, not QR pairing or device playback. |

The Android and Linux emulator tests used only synthetic local WireGuard
fixtures. They do not establish live-provider authentication or service
availability for WireGuard peers, Tailscale, Headscale or Tailcat. QR payloads,
test keys and temporary packages were task-only fixtures; they are not release
credentials or artifacts.

## Current headless verification (2026-12-29)

Shared-client host suites and Android/Linux emulation used source `b49ebf3786cef1964eee80b4a67a3bd728778166`; current main at this record update is `614c68e12fe7adac5eaf639ba3e45322268e2256`. Commits after b49 change PS5 profile and build code, not the shared private-network engine, Flutter route or Android client, so the shared route suites and Android observations still apply. The c3cda exact-source PS5 run `52530157211` failed in the package diagnostics wrapper and masked the underlying package error. Its wrapper fix is in `614c68e`; exact-current-main PS5 workflow run `52535005073` passed, including native app, image, corresponding source and staged-release verification. The Android UI artifact was built from `8f239c38ae245d2cba2a390b40511a4f398af839`; source changes through 614c68e did not change Android or shared private-network code.

| Coverage | Result | What it exercises |
| --- | --- | --- |
| Shared Go engine | `go vet -tags=ts_omit_logtail ./...` and `go test -count=1 -tags=ts_omit_logtail ./...` passed | WireGuard parsing/routing, Tailcat pairing, tailnet state, proxy origin policy, paired-client gateways, storage and lifecycle. |
| Private playback | `PLEAZYNG_TEST_PRIVATE_PLAYBACK=1 go test -count=1 -timeout=150s -tags=ts_omit_logtail -run TestFlutterPrivatePlayback .` passed | Two in-process WireGuard peers, an HTTP server reachable only through the peer, authenticated discovery, HLS rewriting and authenticated byte-range playback. |
| Flutter shared clients | 94/94 passed at b49: `test/private_network_test.dart`, `test/utils/happy_eyeballs_test.dart`, `test/utils/failover_http_client_test.dart`, `test/utils/media_server_http_client_redirects_test.dart` and `test/mpv/webos_media_proxy_test.dart` | Encrypted profile restore, no public fallback, same-origin redirect rules, request cancellation/failover and webOS native-player proxy requests. Applies to shared Flutter clients; target-specific storage and packaging remain separate. |
| Vega OS | `npm test --prefix vega`: 41/41 passed | Private profile validation, encrypted restore, route-bound sign-in/library/playback and no direct fallback. |
| Roku | Package-content test: 1/1 passed with `PYTHONPATH=.` | Confirms pairing adapter, QR generator, device crypto and notices are present in the package. |
| Separate-client package gates | `python3 -m unittest scripts.packaging.test_platform_package_gates -v`: 8/8 passed | HarmonyOS, Vega and Roku package wrapper checks; not a HarmonyOS SDK build or device qualification. |
| PS5 | `bash ps5/test.sh`: 33/33 passed locally; exact-current-main workflow `52535005073` passed at `614c68e12fe7adac5eaf639ba3e45322268e2256` | The run built and verified the native PS5 and PS5 Pro app, image and corresponding-source package, then passed staged-release checks. This qualifies the package, not console pairing or playback. |

These host results do not prove a live Tailnet, Headscale or Tailcat service connection. No real VPN keys or user service credentials were used. The exact-source PS5 package passed; the complete v3.0.64 root release remains a separate gate.

## Emulated UI verification (2026-12-29)

No physical device was used. The task-created Android API 36 x86_64 phone and Android TV emulators ran a debug application built from source `8f239c38ae245d2cba2a390b40511a4f398af839`, version `3.0.64+225`, APK SHA-256 `3c71b0a055b97880e8d7db527bde7e5bde73c3175bd03019ff0c11520ed40ac9`. b49 changed only PS5 implementation/docs and the changelog after that build. Evidence is retained under `/mnt/datapool_lvm_media/.codex-tasks/pleazyng-v3.0.64-release-20261229/android-vpn-emulator/evidence/`.

| Client or surface | Emulated check | Result and limit |
| --- | --- | --- |
| Android phone, API 36 x86_64 | Opened Private Connections before login; imported a generated `.conf` and QR image; opened the camera scanner, Tailscale/Headscale and Tailcat forms; tested and saved the WireGuard route against an in-process peer and HTTP server; force-stopped and relaunched the app. | File and QR-image import, the scanner screen, provider forms, successful tunnel reachability, profile save and automatic restore passed. Camera-based QR decoding was not demonstrated. The test server existed only inside the host's WireGuard userspace network; no live provider or user endpoint was contacted. |
| Android TV, API 36 x86_64 | Started the app, opened Private Connections before login, selected WireGuard and started Set up using my phone. | App startup and TV layout passed. The one-use phone-pairing QR page appeared and was cancelled without saving or capturing the QR. The emulator document provider resolves to `com.android.tv.frameworkpackagestubs.Stubs$DocumentsStub`, so file/QR picker selection cannot be exercised on this TV image. |
| Linux desktop, X11/Xvfb | Built the full Linux app from `b49ebf3` with the pinned MilkRust x64 runtime. Ran the real app under Xvfb with isolated XDG profile directories. Opened Private Connections before login, pasted a synthetic WireGuard config, tested and saved against a local userspace peer, then relaunched the app. | First Test and save passed and the saved `WireGuard · Automatic` profile appeared after relaunch. A second Test after relaunch returned the generic connection/secure-storage error. The native file picker stayed on its loading/cancelling screen under Xvfb. Linux secure-storage unlock and file import therefore remain unqualified in this headless session. Detailed evidence: `linux-private-qa.txt` and screenshots in the task evidence directory. |
| Samsung Tizen 10 x86_64 emulator | Earlier task built and staged the x64 native library and debug TPK. | Install was rejected by the emulator with `Invalid certificate chain with certificate in signature`. No trust check was bypassed. Tizen UI, secure restore and playback remain unqualified. |
| Vega virtual device | Earlier task attempted to install the WebView-based app. | The virtual image lacks the required WebView module and rejected installation. The b49 host suite and package gate passed; UI, keystore and playback remain unqualified on that image. |
| iOS, tvOS, macOS, Windows, Fire OS and webOS | Shared Flutter tests ran on Linux, including redirect, failover and webOS player-proxy tests. | These tests do not qualify platform-specific secure storage, camera/file UI or full app startup in each native simulator. Retain each target's build/test evidence in release qualification. |
| HarmonyOS | Separate-client package gates ran on Linux. | No local Harmony SDK or virtual device was available; ArkTS/N-API app build and route UI remain unqualified here. |
| Roku and PS5 | Roku package-content test and PS5 exact-source workflow ran on Linux. | No Roku or PS5 emulator was available; pairing, saved-profile restore and native playback remain unqualified. PS5's native app/image/source package is qualified by current-main run `52535005073`. |

The task used only synthetic WireGuard fixtures. It did not enroll a real Tailscale or Headscale account, contact a Tailcat listener, use a live VPN endpoint or test external-provider availability. The TV pairing QR was treated as a secret and was neither captured nor retained. Physical-device QA was not performed.

## Platform references

- HarmonyOS documents the VPN vNIC and route model, user authorization prompt, and `trustedApplications` package allowlist in the [VPN Extension guide](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/net-vpnextension/). It requires Pleazyng to implement the tunnel protocol and internal connection itself.
- Roku documents [`roUrlTransfer`](https://developer.roku.com/dev/docs/ifurltransfer), [`roStreamSocket`](https://developer.roku.com/dev/docs/rostreamsocket), and [SceneGraph restrictions](https://developer.roku.com/dev/docs/brightscript-support). `roStreamSocket` accepts the short-lived pairing connection in the Task node; the app routes HTTP and native playback through the phone gateway.
- Roku documents [device-scoped crypto](https://developer.roku.com/dev/docs/ifdevicecrypto), [SceneGraph content metadata](https://developer.roku.com/dev/docs/content-metadata) including `HttpHeaders` and `HttpCertificatesFile`, [UDP datagram sockets](https://developer.roku.com/dev/docs/rodatagramsocket), and [AES-GCM support in `roEVPCipher`](https://developer.roku.com/dev/docs/roevpcipher). The adapter uses crypto and content metadata for paired gateway storage and playback; it does not claim the socket or cipher APIs provide WireGuard or tailnet tunnels.
- The pinned PS5 build route is recorded in [`ps5/lock.json`](../../ps5/lock.json). The C-archive link probe was run with the built `pleazyng-ps5` toolchain image; it is a toolchain result, not a PS5 device qualification.
- Vega native module setup follows the SDK's [TurboModule guide](https://developer.amazon.com/docs/vega/2.0/create-turbo-module) and local WebView behavior follows its [WebView overview](https://www.developer.amazon.com/docs/vega/2.0/overview-of-webview).

## Upstream sources

The shared Private Connections design was requested in [Pleazyng issue 376](https://github.com/snapetech-org/pleazyng/issues/376), which belongs to this downstream repository. The PS5 adapter uses the source-patched networking surface from upstream [EVO Player v0.14.5](https://github.com/sainsaji/EVO-PLAYER-PS5/commit/3d7804bf9cd7b08857f9b75057950193ef70df48), authored by [@enigmaticrex](https://github.com/enigmaticrex); Pleazyng independently adapted its gateway route. Roku's QR component comes from [Paramount Engineering](https://github.com/paramount-engineering/QR-Code-generator-brightscript) and derives from [Project Nayuki](https://github.com/nayuki/QR-Code-generator); Pleazyng independently removed logging and uses it for one-use pairing. See [the user setup guide](../plezyng/private-connections.md), [Roku third-party notices](../../roku/THIRD_PARTY_NOTICES.md) and [UPSTREAM_ATTRIBUTION.md](../../UPSTREAM_ATTRIBUTION.md). No one is claimed to have contributed directly to or endorsed Pleazyng.
