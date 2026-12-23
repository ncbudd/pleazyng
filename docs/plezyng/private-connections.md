# Private connections

Use **Private connections** when the person who runs your media server gives you a network file, a QR code, a tailnet invitation or a Tailcat address. If the server already works, you can leave this feature alone.

This guide describes the source implementation for [Pleazyng #376](https://github.com/snapetech-org/pleazyng/issues/376). Check the [platform and testing notes](../maintainers/private-connections.md) before planning a rollout. A source change does not update an installed app.

## Where it works

Private Connections is integrated into the Flutter app on Android (including Android TV and Fire OS), Linux, Windows, macOS, iPhone/iPad, Apple TV, Samsung Tizen and LG webOS. The exact onboarding tools depend on the device: camera scanning is for supported phones and tablets; a TV can import a configuration or image, or receive setup from a phone. Build and device qualification is tracked separately for each platform in the [maintainer evidence table](../maintainers/private-connections.md).

The independent Vega and HarmonyOS clients support WireGuard, Tailscale/Headscale and Tailcat routes. Both accept pasted WireGuard config or a QR image and can pair Tailcat from a one-time phone QR. Vega stores the profile with its app-private keystore; HarmonyOS seals it using HUKS AES-GCM. On a later launch, each client loads its saved server and route details into its sign-in form. Media account credentials are not saved. HarmonyOS still needs SDK and device qualification. PlayStation 5 and Roku still need supported request and native-player route integrations; their setup and networking remain separate from Flutter, Vega and HarmonyOS.

## What you need

Ask for the full **server address** including the port and any path. For example, `http://10.44.0.1:8096` points at Jellyfin on a private network. Ask separately for your normal media sign-in. The private connection gets you to the server. Your media account determines what you can watch.

| What you received | Choose |
| --- | --- |
| A WireGuard QR printed or displayed on another screen | **Scan a QR code** on a phone or tablet |
| A .conf file, PNG or JPEG on this device | **Open a file or QR image** |
| WireGuard text | **WireGuard**, then paste the whole file |
| An invitation to join a Tailscale network | Accept that invitation, then choose **Tailscale or Headscale** |
| A Headscale server URL | **Tailscale or Headscale**, then fill in the Headscale URL |
| A private Tailcat listener address beginning with tc | **Tailcat** |
| A TV with no camera or file browser | **Set up using my phone** on the TV |

A WireGuard QR contains a private key. Scan it inside Pleazyng. Avoid online QR readers, shared photo albums and public issue reports. Only use setup details from someone you trust.

## Save once and sign in

1. On the sign-in screen, open **Private connections**. Already signed in? Open **Settings → Add connection → Private connections**.
2. Pick a method from the table. Enter the server address. Give it a short name such as Home or Mum’s server.
3. Select **Test and save**. Keep the screen open while the check runs. If the server cannot be reached, the new setup is discarded and any existing saved connection stays in place.
4. From the pre-login screen select **Jellyfin**, **Emby** or **Plex** on the saved card. Pleazyng fills in the address. Sign in normally. When adding a server from settings, use the same address in the server form.
5. Reopen Pleazyng. The saved connection starts automatically. **Automatic** describes the setting. Choose **Test** to check the server now.

Each saved hostname or IP gets one route across the app on this device. Use different hostnames for different private servers. A second configuration for the same host replaces the first after confirmation. A different port or a switch between HTTP and HTTPS on that host will be blocked by the routed client. Other spellings, DNS aliases, discovered LAN addresses and public endpoints are different hosts. Do not add them as alternate addresses for a private-only server.

This is a device setting shared across local profiles. Only configure it on a trusted device. Anyone with access to connection editing can reveal the imported configuration. A children's profile is not a separate device security boundary.

## Set up a television with a phone

Both devices need a Pleazyng build with Private connections. This flow sends one WireGuard configuration. It works without giving the phone the TV’s media password.

1. Ask the administrator for a **fresh WireGuard file for the television**. Reusing the phone's own key can make the two devices interrupt one another.
2. On the television choose **Set up using my phone**. Leave the code on screen. It expires after three minutes. Treat it like a password.
3. On the phone choose **Private connections → Scan a QR code** and aim at the TV. The phone should now say **Set up another device**. You can also open an image of the TV code. If you already copied its text, **Send to another device** reads it from the clipboard.
4. On the phone choose the TV’s file or scan the separate WireGuard QR. Enter the media address and a friendly name. Double-check that the pairing code came from your TV. Confirm **Send**.
5. Check the proposed setup on the TV. **Show and edit details** reveals the key as well as the network settings. Select **Test and save** only if you trust the sender. Finish media sign-in on the TV.
6. If you scanned the wrong display, cancel and start a new session. If you already sent the file to the wrong person, ask the administrator to revoke that peer and issue a new one.

The TV pairing code identifies a temporary Tailcat receiver. It does not contain the TV's saved WireGuard key. The configuration travels through the encrypted connection to the receiver. A successful send acknowledges receipt only. The TV owner still decides whether to use it. This flow requires network access for Tailcat bootstrap and may use a relay. There is no browser upload page.

## WireGuard for administrators

Create one peer per device on your existing WireGuard gateway. Give it access to the media server and any required private DNS service. Check both the gateway's forwarding rules and the return route. A gateway must be reachable from outside your network. Importing a file alone cannot make a gateway behind carrier-grade NAT reachable.

The following example uses documentation addresses and deliberately invalid key placeholders. Replace them with values from your own gateway. Never commit a real file.

```ini
[Interface]
PrivateKey = <device private key>
Address = 10.44.0.2/32
DNS = 10.44.0.53

[Peer]
PublicKey = <gateway public key>
Endpoint = vpn.example.org:51820
AllowedIPs = 10.44.0.1/32, 10.44.0.53/32
PersistentKeepalive = 25
```

Enter `http://10.44.0.1:8096` in Pleazyng if that is the actual private Jellyfin address. The endpoint is the WireGuard gateway. It may be a completely different machine.

- Use one Interface section, at least one address and one or more Peer sections. Each peer needs a public key, endpoint and allowed IPs. Optional fields include interface DNS IPs, MTU, ListenPort, peer PresharedKey and PersistentKeepalive. Use brackets around an IPv6 endpoint with a port.
- Use the editor to change the standard fields. System routing directives, scripts, DNS search domains and vendor-specific extensions are rejected. Export a plain client configuration instead. OpenVPN, proprietary obfuscation extensions and server configuration files are outside this importer.
- A numeric media address must be covered by AllowedIPs. For a hostname, include a reachable private DNS server in the file and its IP in AllowedIPs. Endpoint bootstrap uses the device resolver. Media hostname lookup uses the private stack.
- A default route in AllowedIPs does not make this a device VPN. The app bridge only dials the assigned media host and port. Other apps keep their existing routes. Keep access narrow at the gateway too.
- Treat keepalive as a network-specific choice. The example sends periodic traffic to preserve an idle NAT mapping. Omit it when unnecessary.

## Tailscale and Headscale

1. Put the server on the tailnet. Allow this new device to reach its media port. Use the peer's tailnet IP or full MagicDNS name, including the media port.
2. Choose **Tailscale or Headscale**. Leave the optional control URL blank for Tailscale. For Headscale, enter your administrator's HTTPS control URL. This is separate from the media server URL.
3. Choose **Test and save**. Scan the displayed sign-in QR with your normal browser or choose **Open sign-in**. Verify the identity provider and approve the new Pleazyng device. An administrator may also need to approve it. Return to Pleazyng.
4. Keep the server online for the test. If approval takes longer than the sign-in screen allows, try again.

The integration matches a peer IP or full peer DNS name before dialing. Subnet routers, exit nodes, short names and arbitrary public destinations are outside this mode. Each saved connection creates its own embedded client. On removal, also remove the device in the network administrator console when you want to revoke access. If a device expires, reauthorize it. Forget and enroll again if its saved identity is no longer valid.

## Tailcat for a media server

Tailcat is an alternative when the administrator can run a listener alongside the media service. A Tailcat address cannot connect to a plain Jellyfin, Emby or Plex installation by itself.

For a Jellyfin instance listening locally on port 8096, an administrator with the [Tailcat CLI](https://github.com/tailscale/tailcat/tree/v0.8.0) installed can serve just that port.

```sh
tailcat serve 8096
```

Keep the listener running. Share its complete pre-shared-key-enabled address privately. In Pleazyng select **Tailcat**, paste that address, and enter a media URL with the served port. For example, use `http://jellyfin.invalid:8096` if the server accepts that Host header. The client uses the Tailcat listener for the TCP destination. The URL still controls the request Host header, TLS identity and port. For HTTPS use a hostname covered by a trusted certificate. Avoid an address shared with any unrelated local service.

The client uses a fresh Tailcat client identity. A server requiring a specific pre-enrolled client key will need a different setup. The listener address must remain stable for automatic reconnection. See the project's instructions for saved server keys and region selection. Rotate the listener key when retiring access. A fresh ephemeral listener may produce a different address each launch.

Tailcat removes the Tailscale account and coordination-server requirement for this path. It still exchanges traffic with relay infrastructure, which can observe network metadata. Direct UDP is preferable for video. A rate-limited relay can cause buffering even when setup succeeds. Use infrastructure sized for your stream. Keep media authentication enabled.

## Pause, change or remove

- **Pause** stops the saved private connection and blocks new routed requests to that host. It does not switch the host to public access. **Resume** re-enables automatic use.
- **Test** requests the configured server URL without your media credentials. A sign-in challenge or redirect demonstrates that a server responded. The check does not verify a user's permissions, the product identity or streaming performance.
- Select the connection card to change its name or configuration. Test the replacement before relying on it. To change the server address, add the new address separately, then retire the old one.
- **Forget** removes the saved route. Requests may then go directly to that address. Remove the media account first if direct access would be inappropriate. Forgetting a connection does not revoke the administrator's keys, delete a file received by email or remove screenshots.
- Saved private connections are excluded from normal settings export. Set them up separately on a new device.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No camera or camera access denied | Open a PNG or JPEG, import a .conf file or use phone-assisted setup. Camera permission is optional. |
| QR isn't recognized | Include the entire square and white border. Reduce glare. Use the original image. Keep images under 12 MB, 16 megapixels and 8192 pixels per side. |
| Configuration rejected | Check for a client file under 64 KiB with all required fields. Remove unsupported directives at the source. Never send a private key in a support report. |
| Server outside allowed networks | Ask the administrator to include the server address and required DNS routes in the correct peer. |
| No response | Check HTTP versus HTTPS, port, private address, network permissions, gateway availability, certificate and device clock. A server returning a 5xx response also fails the check. |
| Tailscale approval succeeds but the test fails | Verify the device was approved, the media host is a visible peer and its port is allowed. |
| TV pairing times out | Start a new code. Check internet access on both devices. Confirm the phone is sending a file for the TV. |
| Works until the network changes | Pause and resume to recreate the tunnel and refresh endpoint lookup. Test again before restarting playback. |
| Secure storage is locked | Unlock the device or OS key store and reopen Pleazyng. Do not clear app data as a first step. |
| Playback fails after login | Test Direct Play, then transcoding. Check whether the playlist redirects to another origin. Private playback rejects such redirects. |

For support, share the platform, app version, connection type, failing step and the displayed error. Omit QR codes, URLs with tokens, Tailcat addresses, configurations, account details and private network identifiers.
