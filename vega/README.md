# Pleazyng for Vega OS

This experimental Fire TV client opens an HTTPS media URL. A direct-play link from a media server works when the server permits byte-range requests and cross-origin access. The preview has its own package ID. Select **Connect to Jellyfin** or **Connect to Emby** and enter the HTTPS server URL, username and optional password. **Connect to a Plex server** uses a server URL and Plex access token. Select a title in **Videos** and press **Play video**. The client lists videos in pages and plays the original media directly. Server APIs must allow cross-origin requests from the WebView unless a Private Connection is selected. A Private Connection can also route an HTTP server origin through the embedded WireGuard, Tailscale/Headscale or Tailcat route; it never falls back to direct access. Transcoding, DRM and NPU inference are outside this preview.

For public sample media choose **Connect to Jellyfin** → **Use public demo** → **Sign in** → **Play video**. This fills the server and username and clears the password. Sign out when finished. The WebView keeps the session in memory and supplies the access token in the direct stream URL. Avoid logging playback URLs.

Choose **Listen to audio** to open a native Vega screen for an HTTPS MP3, M4A, M4B or AAC link. The Vega audio player offers pause, 15-second rewind, 30-second skip and an in-memory listening position for the current app session.

The video element owns audio and playback time. For clear on-demand video, a second decoder supplies frame pairs to a WebGL 2 temporal mixer. When WebGL fails the player tries a CPU pixel mixer. Decoder availability, color transfer and read access are checked for each stream. An unavailable or stalled mixer returns presentation to the original video. Performance and Quality change the blend weights during playback.

## Saved sources and downloads

Open **Saved media, playlists and podcasts** to save named public HTTPS sources.
Use **Open once** for links with query parameters. Search and favorite up to
50 sources. M3U, RSS and Atom results are limited to 500 entries and 2 MiB per list.
The source server must permit the WebView to read the response directly.
Only the saved sources list goes through the device keystore. Where IndexedDB
is available, **Download selected file** keeps public audio and video blobs
in WebView storage, up to 64 MiB apiece, 256 MiB total and 32 files. Delete
the copy separately from the source. Clearing app data removes both.

For a saved public RSS or Atom feed choose **Automatically save the latest episode**
on devices with IndexedDB and Web Crypto. While the player is open it checks
up to five opted-in shows every 30 minutes. The first item must have an
audio file on the same HTTPS origin with a matching declared length. Each show
gets one transfer attempt per UTC day on the current connection. Disabling
checks keeps downloaded copies. The WebView stores a digest for the feed,
while its address stays in the saved source list. Vega has no closed-app worker.

## Private media connections

The Vega client bundles the shared native network engine and an app-owned Kepler TurboModule for ARM64, ARMv7 and x86_64. In the expanded **Private connection** section, choose WireGuard, Tailscale/Headscale or Tailcat. WireGuard accepts pasted text or a QR image; Tailscale can open its HTTPS device-approval link; Tailcat accepts a listener address or a one-time QR setup from your phone. Jellyfin, Emby or Plex API and direct media requests use a random, loopback-only capability URL. If that route fails, those requests fail; the WebView does not fall back to the server's public address. The tunnel is stopped when the account session ends or fails. Source and all three app-store-candidate packages build; retail-device storage, restore and playback qualification remain open.

**Remember this connection securely on this device** is checked by default. Vega encrypts the private profile with an app-private, nonexportable keystore key before writing it to app storage. For Tailscale/Headscale, the saved encrypted record also holds the client state needed to restore the device identity. When you choose a media provider again, Vega loads the saved route details into the sign-in form; your Jellyfin, Emby or Plex password/token stays in memory only. Uncheck the option to remove the saved profile. The Vega SDK simulator does not implement the crypto service, so a real supported device is still required to qualify saving and restore.

Smoothing releases its decoder, input canvases and CPU/GPU buffers when playback pauses, the page hides or freezes, or the native video enters picture-in-picture. The original video and audio remain under the platform's playback control. Returning to visible playback recreates smoothing at the current position and keeps the selected strength. The optional decoder uses an 8 MiB source cache and a two-canvas pool. Run its resource-lifetime and mixer tests with `npm test --prefix vega`.

Open **Play a game** and select **Steam Remote Play** or **Moonlight**. Enter an HTTPS invitation from the Pleazyng Steam gateway or from MoonlightWeb. An optional name adds the game to a searchable, 48-game list with favorites and recents. The native host keeps the invitation in memory so **Play** works again during this session. Choose **Connect** after restarting. Back closes the embedded player and returns to Pleazyng. The player needs WebRTC or WebCodecs availability and a reachable host or relay. Controller input and playback on physical Vega devices still need qualification. [Steam gateway setup](../docs/games/ARCHITECTURE.md#steam-web-player-gateway)

With the Vega 2 SDK active, Node 20 or later and npm available, run the following from the repository root.

```sh
vega/build.sh /path/to/new/output-directory
```

The build generates the WebView shell using Amazon's SDK and packages local assets for armv7, aarch64 and x86_64. For an Apple Silicon virtual device, choose the package matching its architecture. On Linux x86_64 the official virtual device rejects the required WebView module at install. Our Android WebView engine test played a 320×180 H.264 clip through both mixers and restored the original video while playback advanced. Physical Vega rendering and throughput remain unverified. [Amazon WebView device requirements](https://developer.amazon.com/docs/vega/2.0/develop-your-app-with-webview)

Before publishing that output directory, the build applies the shared package
size policy to all three actual `.vpkg` files. Each has a 512 MiB initial archive
ceiling until a qualified device build supplies a tighter measured baseline.
This is a regression guard, not a predicted package size. `package-size.json`
records archive bytes and inspected payload bytes when the SDK container is
readable as a ZIP; otherwise payload size remains unknown. The report stays
beside the packages and `SHA256SUMS`, outside the installed application.

## GitHub releases and Amazon submission

The normal release build runs the Vega SDK on Ubuntu and publishes the three
preview VPKGs with their SHA-256 checksums, size report, and build attestations.
The **Build Amazon Vega OS packages** workflow can also build and test Vega on
its own. The x86_64 package is for virtual-device testing.

Fire OS updates automatically submit through the Amazon App Submission API.
That API documents Android APK uploads. Amazon documents VPKG submission through
the Developer Console's separate Vega OS release track. To use the existing
Pleazyng listing, Amazon requires the package name `org.snapetech.pleazyng`
and integration with Vega's IAP libraries. The GitHub preview uses its preview package ID.

Dispatch **Build Amazon Vega OS packages** with **appstore_candidate** enabled,
or run `vega/build.sh --appstore-candidate /path/to/new/output-directory`.
This produces `pleazyng-amazon-vega-*.vpkg` with the production package ID and
the Vega IAP library. The candidate lets a tester check whether the current
Amazon account has a valid lifetime receipt. It does not initiate payments,
grant app features, or link receipts to a Pleazyng account. Use the retail
architecture for Live App Testing, including a purchase already owned on Fire
OS and an account without the entitlement. The same server and direct-URL playback controls ship in both variants.

Use the [Vega OS testing instructions](../docs/maintainers/store-review-access.md#vega-os-vpkg)
for the VPKG. The Fire OS APK's Jellyfin login steps do not apply here.

[Amazon App Submission API](https://developer.amazon.com/docs/app-submission-api/overview)
and [Vega submission requirements](https://developer.amazon.com/docs/vega/2.0/app-submission).

## Server DVR

Connect to Jellyfin or Emby, then open **TV guide**. Select a program and
review the channel and airtime before confirming. The server applies its
own recording defaults and continues after the player closes. Open
**Scheduled recordings** to check the result or cancel a timer. The
server needs a configured guide, tuner and recording permission.

## Watch Together and short recordings

Start a seekable copy on each device. Open **Watch Together**, enter a display
name and the same shared title. Leave the code blank to host or enter the
host's six-character code. Both copies must be within 1.5 seconds of each
other in length. The host controls play, pause and seeking. Rejoin manually
after a disconnect. The public relay receives the name and playback status.
Hosting also sends the shared title and duration.

Save a public HTTPS .ts or .m3u8 link as **Audio or video**. Choose the duration
and **Start in minutes** (0 for now, up to 1,440), then **Record selected stream**.
Keep the screen open and awake. **Cancel timer** prevents a pending capture.
**Stop and save** finishes early and **Discard recording** drops the clip.
Clips stop at 32 MiB or the time limit and share the offline library quota.

Use AVC video with optional AAC audio and allow cross-origin access. For HLS,
choose a clear media playlist with whole, same-origin TS segments up to 16 MiB
each. Live capture begins with the last three available segments. Only complete
segments are saved. Master playlists, keys, gaps and discontinuities are unsupported.

## Multiview

Play a main video, then open **Multiview**. Add up to three additional
direct HTTPS videos. The browser edition can also open local videos.
Select a pane and choose **Listen to this video** to switch the audio.
Choose **Main video only** to release the extra decoders. The main video
owns Watch Together and video processing. Test simultaneous decoder capacity
on each device.

## Books and external subtitles

Open **Read on this device** and enter a direct HTTPS address for a UTF-8
text file, text EPUB or CBZ. Select Previous or Next to navigate. Open the
same file to resume when local storage is available. For subtitles start a
video, open **Subtitles**, enter an HTTPS SRT, WebVTT, SSA or ASS link, then adjust
the delay in seconds. ASS and SSA display as plain dialogue.

The file server must allow direct cross-origin reads without cookies or
redirects. The address must end in the file extension. Limits are 8 MiB for
plain text, 64 MiB for books and 2 MiB for subtitles. Test compressed
archives and caption rendering in the target WebView.

## Offline reading and listening

To keep a book, enter a name before opening it. Choose **Read offline**
to return to a copy, or **Delete book** to remove it. A blank name opens
the book without saving a copy. Books and media share the same allowance
of 32 files, 64 MiB per file and 256 MiB total where IndexedDB is available.

Open an RSS or Atom feed, or an M3U playlist and filter the titles. **Play from here**
continues through the filtered list. **Download this track** saves one
direct public audio or video file without query parameters. The player
remembers the last position of offline media on pause and resets it when
playback ends. Removing a source leaves offline copies in place.
