# Private Connections implementation and release checks

Read the [setup guide](../plezyng/private-connections.md) for the user flow, sample client file, Tailcat listener, access revocation and troubleshooting. The design comes from [Pleazyng issue 376](https://github.com/snapetech-org/pleazyng/issues/376).

## Contract and limits

The opt-in unit is one server hostname or IP on one device. The table is shared across local profiles. Pausing a saved host must not switch requests using the routed transport to the device network. Forgetting a host explicitly removes that policy. Ordinary hosts retain their usual transport. This code does not claim to isolate every process, every URL alias or all device traffic.

- One configuration owns each host. The private connection enforces the configured port and HTTP or HTTPS scheme. Multiple distinct hosts may be active simultaneously. Saving two distinct WireGuard configurations with the same client key can cause peer roaming. Provision individual keys.
- The principal entry points are the shared sign-in screen, the settings add-connection screen and the Ng TV connection list. The sign-in result includes the chosen backend and saved URL. Existing database recovery and authentication flows retain control of accounts and credentials.
- The server test is a GET without user credentials or redirect following. It checks reachability and TLS validation where applicable. A response below 500 is sufficient, including a login challenge. Only save after a successful test. An unavailable server should leave an earlier working configuration intact.
- Route selection does not depend on SSIDs. Automatic LAN bypass, device-wide traffic routing, all-app default routing, arbitrary remote subnet access and receiving a reusable administrator credential are outside this implementation.
- The transport applies to requests through the shared platform HTTP client and Happy Eyeballs connection factory, including WebSocket clients using that factory. The media server failover client suppresses endpoint failover for configured hosts. Cross-origin hops from a private HTTP request are rejected. Explicitly supplied clients, standalone native libraries, other isolates that do not restore the registry, Cast receivers, external apps, independent plugins and alternate server addresses need separate audits. Avoid promising private coverage for these paths.
- A private route is active while its app process is alive. The OS can suspend it. A later process restores the route before normal server startup. A live socket or in-progress download is not guaranteed to survive sleep, IP changes or app termination. There is no new player-level resume policy.

## Architecture

| Source | Responsibility |
| --- | --- |
| `lib/private_network/screen.dart` | Pre-login and settings UI, consent, file import, Tailcat pairing, browser approval, test, pause and removal |
| `lib/private_network/scan.dart` | Optional camera preview and sampled in-memory frame decoding on Android and iOS phones and tablets |
| `lib/private_network/network.dart` | FFI dispatch outside the UI isolate, route ownership, credential vault, TLS upgrade and socket cancellation |
| `native/private_network/main.go` | Session registry, authenticated loopback sockets, tsnet, bounded QR decoding and native allocation ownership |
| `native/private_network/wireguard.go` | Restricted client configuration reader, WireGuard device, UDP endpoint and userspace TCP/IP stack |
| `native/private_network/vault.go` | tsnet state snapshots with copy-on-read and copy-on-write |
| `native/private_network/pairing.go` | Tailcat listener, one-use setup payload, timeout and Tailcat media client |
| `lib/utils/platform_http_client_io.dart` | Per-request choice of ordinary or private pool, including for preexisting Windows clients |
| `lib/mpv/player/platform/webos_media_proxy.dart` | Per-player loopback resources, origin checks, HLS and DASH rewriting, authentication and ranges |

A routed request opens a local TCP connection to an ephemeral IPv4 loopback port. The first bytes are a random per-session capability passed in memory. The native bridge validates it before opening the fixed remote target. The requester cannot supply a new destination. HTTPS upgrades the tunnel socket using the original host and the app's trust context. The application-level player bridge is separate. It gives the native player opaque local resource URLs and sends the original headers upstream. The registered resource origin constrains redirects and playlist children.

The native code uses [wireguard-go](https://git.zx2c4.com/wireguard-go/), [tsnet](https://tailscale.com/docs/features/tsnet), [Tailcat](https://github.com/tailscale/tailcat/tree/v0.8.0) and [gozxing](https://github.com/makiuchi-d/gozxing). Versions and module integrity records live in `native/private_network/go.mod` and `go.sum`. Shipping builds use `ts_omit_logtail` to omit Tailscale's log upload feature. Review dependency licenses and redistribute required notices with packages.

## Data handling

The credential vault encrypts the serialized route list under `private_connections_v1`. The preference is marked sensitive and excluded by the existing settings exporter. Never put real fixtures, auth URLs, WireGuard material, node state, receiver QR codes or Tailcat addresses in logs or support attachments. Vault failure on a present record locks the registry instead of interpreting it as an empty list. Recover the key store before attempting login.

The Tailscale control URL is optional and requires HTTPS in the UI. Membership is checked against the peer list before dialing. The initial successful probe captures node state. A one-minute checkpoint saves changes while a node is running. Termination before a checkpoint can lose a recent rotation. Login and coordination services see the data needed to enroll and connect. The application does not configure an operating-system VPN or install a default route.

Tailcat pairing uses an ephemeral address with a pre-shared key. The receiver accepts one WireGuard proposal on its virtual port 3760, for up to three minutes. Pairing never serves arbitrary TCP ports. The proposal contains the new device's configuration, media address and display name. The recipient reviews it before testing and saving. Physical access to the QR grants the ability to submit a proposal. An attacker replacing a QR could direct a sender to the wrong receiver. Confirm the display before sending. Pairing is independent of Tailcat streaming, which dials the specific port on a separately provisioned Tailcat listener.

## Building

Install the repository Flutter SDK, Go 1.27.5 or compatible newer toolchain, and a C compiler for the target ABI. Fetch Go dependencies before offline builds. The normal Flutter native asset hook requires Go even during host Flutter tests. Apple mobile builds also require Python 3 and Xcode. The asset ID is `package:plezy/private_network`. Its two exported functions are `PleazyngNetwork` and `PleazyngFree`. Missing symbols or the wrong architecture are packaging defects.

```sh
flutter pub get --enforce-lockfile --no-example
(cd native/private_network && go mod download && go mod verify)
(cd native/private_network && go vet -tags=ts_omit_logtail ./...)
(cd native/private_network && go test -tags=ts_omit_logtail ./...)
(cd native/private_network && PLEAZYNG_TEST_PRIVATE_PLAYBACK=1 go test -count=1 -timeout=150s -tags=ts_omit_logtail -run TestFlutterPrivatePlayback .)
flutter test --no-pub test/private_network_test.dart test/utils/happy_eyeballs_test.dart test/utils/failover_http_client_test.dart test/utils/media_server_http_client_redirects_test.dart test/mpv/webos_media_proxy_test.dart
```

The optional integration test creates two temporary userspace WireGuard peers. Its HTTP fixture lives inside one peer only. The test starts the Flutter transport against that fixture, reads server metadata, fetches an HLS playlist and checks an authenticated segment range. The fixture is generated for the run. Do not substitute production keys. Run this test separately from widget tests because Flutter's widget binding intercepts HTTP.

## Platform evidence

The table records development checks through December 23, 2026. None of the entries certify store delivery or playback on hardware. The current UI/native transport is integrated with the Flutter app targets listed below; entries marked not integrated do not advertise Private Connections as available.

| Target | Build route | Evidence and remaining work |
| --- | --- | --- |
| Linux x64 | Dart native asset hook and host C compiler | Go vet and native tests passed; the two-peer transport/playback test passed; the focused Flutter suite passed (92 tests). Real player and network-change testing remain. |
| Linux ARM64 | Native ARM64 compiler or matching cross compiler | Library cross-built with Zig targeting aarch64-linux-gnu. Verify distribution ABI and installed package. |
| Android, Android TV, Fire OS | Flutter hook and NDK Clang | ARMv7, ARM64 and x86-64 libraries cross-built with NDK 29 and API 25. A debug APK was built, inspected for all three libraries and exported symbols, installed in an isolated Android 36 x86-64 emulator, and launched. The pre-login Private connections, provider choice and WireGuard form were inspected headlessly. Physical camera, store, TV remote and playback qualification remain. |
| Windows x64 and ARM64 | MinGW-compatible compiler for the selected architecture | DLLs cross-built using MinGW x64 and Zig ARM64. Verify actual Windows build host tools, bundling and loading. |
| macOS | Hook invokes Xcode Clang per architecture | Build and inspect both slices and the signed universal bundle on a Mac. |
| iOS | Go c-archive linked with the selected iPhone SDK by `apple.py` | Requires Apple build, plugin resolution, Keychain, camera and playback validation. |
| tvOS | `tvos/scripts/stage_native_assets.py` rebuilds the Apple archive against the TV SDK | The staging test suite passed. Actual Go runtime support, tvOS SDK compilation, symbols, signing and pairing remain unverified. An iOS binary cannot substitute. |
| Samsung Tizen | CMake uses the Samsung toolchain. The staged hook consumes the hashed library. | ARM and x86-64 native libraries built with local Tizen 10 compiler/rootstrap installations. The pinned release rootstrap, Flutter TPK contents, signed package and device remain unverified. |
| LG webOS | `tools/webos/build_ipk.sh` builds the ARM library with the LG NDK before the Flutter hook | Cross-linked with the pinned LG 11.2.0 NDK. Cortex-A9 QEMU decoded pairing and WireGuard QR images and rejected malformed input. IPK verification requires the ARM library. Physical TV validation remains open. |
| PlayStation 5 | Separate native C++ client | No integration with the Private Connections registry or transport. The Flutter native hook cannot route this client; feasibility and packaging have not been assessed. |
| HarmonyOS NEXT, Roku and Vega OS | Separate ArkTS, BrightScript and Vega clients | No integration in these independent clients. The Flutter native hook cannot install a route into their network or media stacks. Native feasibility and packaging still need assessment. |

## Before declaring a platform ready

1. Inspect the installed application's native library architecture and both exports. Verify startup without a saved route and with inaccessible storage. Check default public playback remains unchanged.
2. On an isolated test network, use a dedicated peer and block direct access to the media endpoint. Test sign-in, artwork, WebSockets, Direct Play, transcode, HLS, DASH, seeks, external subtitles and downloads. Verify which paths reach the private interface. Include TLS host validation, IPv6, DNS and a server with alternate endpoints.
3. Drop the tunnel mid-stream and check the server and device logs for direct connections. Pause and resume. Change networks, sleep and wake, expire a tailnet identity, rotate a peer, restart the app and remove the route. Inspect exported settings for sensitive data.
4. Exercise Tailscale and an independently administered Headscale deployment. Test a real Tailcat listener on direct and relayed paths with throughput appropriate for the stream. Verify a TV invitation is single-use, expires, cannot transfer existing media credentials and requires review.
5. Check phone camera denial, QR rotation and glare, import size limits, TV remote focus, screen-reader prompts, small screens, cancellation and multiple simultaneous players. Capture only redacted results. Track unsupported paths explicitly.
