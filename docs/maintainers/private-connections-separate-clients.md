# Private Connections: separate-client status

This status supplements [Private Connections implementation and release checks](private-connections.md). The Flutter integration does not automatically cover the native PS5, Roku, Vega OS or HarmonyOS clients. Each has a separate network stack and must be implemented and qualified in that client before the feature can be called complete across clients.

## Current scope

| Client | Current path | Private route status | Remaining work |
| --- | --- | --- | --- |
| Vega OS | React Native screen with a local WebView | Session routes for WireGuard, Tailscale/Headscale and Tailcat use the shared Go engine through a loopback-only fixed-origin proxy. WireGuard paste/QR image import and HTTPS Tailscale approval are exposed. | Persist configuration with Vega's private keystore; restore route state; support Tailcat phone pairing QR; qualify all media paths and device behavior. |
| HarmonyOS | ArkTS `http` requests and N-API native playback | Not integrated. HarmonyOS exposes `VpnExtension` with route filters and a `trustedApplications` allowlist, which can scope a route to Pleazyng. | Add the extension ability and user-consent flow, implement a tunnel that attaches to the vNIC, use the app allowlist and exact peer routes, persist keys securely, and verify reconnect and native playback. |
| PS5 | [`evo_net_request_async`](../../ps5/native/hub.hpp), `evo_net_http_get_sync`, and native MPV networking | Not integrated. The app's current network calls do not accept an app-owned dialer or proxy. | Establish a supported local transport/loopback mechanism in the PS5 SDK, then route media-server API, images, manifests and native playback through it; verify supported WireGuard/Tailscale behavior and fail-closed redirects. |
| Roku | BrightScript `roUrlTransfer` | Not integrated. The client currently delegates HTTPS requests to the Roku transfer object; no Pleazyng-owned socket or tunnel adapter exists. | Establish a Roku-supported app-local networking extension or proxy capability and its package/store approval path. Without this, do not claim VPN support for Roku. |

Vega currently supports all three providers for an app session but does not save the connection across launches. WireGuard QR image import and Tailscale approval are wired to the shared engine; Tailcat QR phone pairing, protected persistent storage, full playback coverage and device qualification remain. These boundaries are explicit so a native package build cannot be mistaken for end-to-end client qualification.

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
- Roku's current implementation uses [`roUrlTransfer`](https://developer.roku.com/dev/docs/ifurltransfer); the project still needs a supported app-local route before private connections can be claimed.
- Vega native module setup follows the SDK's [TurboModule guide](https://developer.amazon.com/docs/vega/2.0/create-turbo-module) and local WebView behavior follows its [WebView overview](https://www.developer.amazon.com/docs/vega/2.0/overview-of-webview).

## Upstream sources

The shared Private Connections design was requested in [Pleazyng issue 376](https://github.com/snapetech-org/pleazyng/issues/376), which belongs to this downstream repository. The separate-client implementation uses the project's Go WireGuard, Tailscale and Tailcat integrations; see [the user setup guide](../plezyng/private-connections.md) and [UPSTREAM_ATTRIBUTION.md](../../UPSTREAM_ATTRIBUTION.md) for upstream source attribution. No external client-platform source is represented as a Pleazyng implementation contribution.
