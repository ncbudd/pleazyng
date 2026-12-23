# Private Connections: separate-client status

This status supplements [Private Connections implementation and release checks](private-connections.md). The Flutter integration does not automatically cover the native PS5, Roku, Vega OS or HarmonyOS clients. Each has a separate network stack and must be implemented and qualified in that client before the feature can be called complete across clients.

## Current scope

| Client | Current path | Private route status | Remaining work |
| --- | --- | --- | --- |
| Vega OS | React Native screen with a local WebView | WireGuard, Tailscale/Headscale and Tailcat use the shared Go engine through a loopback-only fixed-origin proxy. The user can paste/import WireGuard, pair Tailcat from a phone QR, open HTTPS Tailscale approval, and save a profile encrypted with a nonexportable key from Vega's app-private keystore. Tailscale state is included in that encrypted profile. The three architecture packages build and pass checksum/content inspection. | Qualify the keystore and restored authentication on retail hardware; cover all media request types and device behavior. The headless virtual device boots, but its system image lacks the required WebView module and rejects app installation before launch. |
| HarmonyOS | ArkTS `http` requests and native AVPlayer, with a separate N-API module linked to the shared Go engine | Implemented for media-server connections. WireGuard paste and QR import, Tailscale/Headscale approval, and Tailcat one-time phone pairing start the Go route. NetworkKit API calls use an app-local CONNECT proxy restricted to the configured HTTPS origin; AVPlayer receives a loopback-only media URL that preserves range requests. Profiles and tailnet state are sealed with a nonexportable AES-GCM key from HUKS; account passwords remain session-only. | Build with the Harmony SDK and qualify HUKS, profile restore, HTTP/CONNECT routing, all media request types, reconnect and native playback on supported hardware. No Harmony SDK is installed in the current build environment. |
| PS5 | [`evo_net_request_async`](../../ps5/native/hub.hpp), `evo_net_http_get_sync`, and native MPV networking | Not integrated. Current calls use the direct network path and there is no per-server userspace WireGuard, tailnet or Tailcat engine in the client. | Build and qualify a PS5-compatible userspace engine and secure profile store; route sign-in, artwork, manifests, ranges and native playback through it; test fail-closed redirects and route loss. The request helper is part of the source-patched client, so a dedicated adapter can be added there. |
| Roku | BrightScript `roUrlTransfer` and SceneGraph `Video` | Not integrated. Roku exposes TCP stream sockets to Task nodes, but the app has no private-network engine, and its current HTTP/media clients are not wired to a per-server route. | Establish a store-compatible userspace tunnel and bind both `roUrlTransfer` and SceneGraph playback to it, including secure config storage and fail-closed behavior. Raw sockets alone do not provide WireGuard, Tailscale or Tailcat. |

## Verified separate-client boundaries

These build and API findings were recorded on December 23, 2026. They explain
why the PS5 and Roku rows remain unavailable; they do not count as qualification.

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
It does not prove that a separately written native engine is impossible. A
qualifying implementation still needs
the WireGuard, Tailscale/Headscale and Tailcat data paths, protected profile
storage, URL and redirect confinement, and coverage of API, artwork, manifests,
byte ranges and native MPV playback before it can be advertised.

### Roku

Roku's public interfaces provide `roUrlTransfer`, SceneGraph `Video`, TCP and
UDP sockets, and symmetric encryption. The documented HTTP-transfer and Video
interfaces do not expose a custom dialer, HTTP proxy setting or app-controlled
network interface. A Roku implementation would therefore need its own
store-compatible userspace tunnel and must bind both the HTTP and native-player
paths to it. Raw sockets and symmetric encryption do not provide WireGuard,
Tailscale/Headscale or Tailcat by themselves.

No client tunnel engine, request adapter, protected saved profile, or Roku
route-loss test is present. The required work is implementation, not merely a
missing device test. Do not label Roku support as implemented until requests
and native video have been shown to fail closed through the private route.

Vega saves only the selected server, provider config and Tailscale state as an authenticated encrypted record. AsyncStorage receives only ciphertext; account passwords and media-server tokens remain session-only. Selecting a media provider loads the saved private profile into the sign-in form. The SDK's virtual device cannot install this WebView app, so the current host run does not exercise the UI, keystore or playback route.

## Required common behavior

1. Make the private route an explicit per-server setting, with status visible in the separate client. Ordinary servers keep their existing transport.
2. Import a standard WireGuard configuration by paste, file or QR where the platform permits. Treat QR contents as secrets and never put them in logs, analytics, crash text or share URLs.
3. Support Tailscale and self-hosted Headscale through the compatible client engine. Support Tailcat only through its explicit pairing and approval flow; never request an administrator credential or accept a reusable invitation.
4. Store WireGuard keys and tailnet state using each OS's secure storage. Persist only the selected server and provider metadata outside that secure store.
5. Bind every route to the configured peer/server. Reject off-origin redirects and requests to any other host. Never retry a failed private request over the public connection.
6. Stop and remove routes on pause, removal, account logout and app shutdown. Preserve ordinary server behavior and keep other sessions independent.
7. Qualify API, image, HLS/DASH manifest, subtitle, range, WebSocket where used, and native-player requests. A working login alone is not acceptance.
8. Qualify the packaged app on each target architecture and supported device class. Keep host unit tests, native builds, emulator runs and physical-device results clearly distinguished.

## Platform references

- HarmonyOS documents the VPN vNIC and route model, user authorization prompt, and `trustedApplications` package allowlist in the [VPN Extension guide](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/net-vpnextension/). It requires Pleazyng to implement the tunnel protocol and internal connection itself.
- Roku documents [`roUrlTransfer`](https://developer.roku.com/dev/docs/ifurltransfer), [`roStreamSocket`](https://developer.roku.com/dev/docs/rostreamsocket), and [SceneGraph restrictions](https://developer.roku.com/dev/docs/brightscript-support). `roStreamSocket` can accept and connect TCP streams from Task nodes, but the current app has no tunnel engine or transport adapter for its HTTP and native player clients.
- Roku also documents [UDP datagram sockets](https://developer.roku.com/dev/docs/rodatagramsocket) and [AES-GCM support in `roEVPCipher`](https://developer.roku.com/dev/docs/roevpcipher). Those primitives do not provide the userspace tunnel, request binding or playback routing described above.
- The pinned PS5 build route is recorded in [`ps5/lock.json`](../../ps5/lock.json). The C-archive link probe was run with the built `pleazyng-ps5` toolchain image; it is a toolchain result, not a PS5 device qualification.
- Vega native module setup follows the SDK's [TurboModule guide](https://developer.amazon.com/docs/vega/2.0/create-turbo-module) and local WebView behavior follows its [WebView overview](https://www.developer.amazon.com/docs/vega/2.0/overview-of-webview).

## Upstream sources

The shared Private Connections design was requested in [Pleazyng issue 376](https://github.com/snapetech-org/pleazyng/issues/376), which belongs to this downstream repository. The separate-client implementation uses the project's Go WireGuard, Tailscale and Tailcat integrations; see [the user setup guide](../plezyng/private-connections.md) and [UPSTREAM_ATTRIBUTION.md](../../UPSTREAM_ATTRIBUTION.md) for upstream source attribution. No external client-platform source is represented as a Pleazyng implementation contribution.
