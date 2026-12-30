[Pleazyng](../README.md) / [Guides](README.md) / Feature comparison and history

# Feature comparison and history

- [Feature comparison](#feature-comparison)
  - [Capabilities outside these clients](#capabilities-outside-these-clients)
  - [Plezy features inherited by Pleazyng that differ from Plex](#plezy-features-inherited-by-pleazyng-that-differ-from-plex)
  - [Pleazyng additions without an equivalent in either inventory](#pleazyng-additions-without-an-equivalent-in-either-inventory)
  - [Other Pleazyng extensions to existing features](#other-pleazyng-extensions-to-existing-features)
- [What Pleazyng has built](#what-pleazyng-has-built)

## Feature comparison

[Read the full-width feature comparison on the website](https://pleazyng.app/features.html).

Pleazyng inherits Plezy's feature baseline. The tables focus on what differs:
what the official Plex ecosystem offers that these clients do not replace,
what both forks offer beyond Plex, and what Pleazyng adds to Plezy.

**Reviewed 2026-11-09.** **Yes** means a documented built-in capability, subject
to the noted platform/server requirements. **—** means no equivalent was found
in the audited feature inventory; third-party plugins and external workarounds
are not counted. **Experimental** and **Partial** describe implemented paths
with remaining qualification or functionality limits. Plex includes its
official apps, Plex Media Server, Plexamp and Plex Photos where named.
Each cell puts its status first, with scope notes in italic parentheses below it.
See the [comparison notes, sources and remaining gaps](../docs/FEATURE_COMPARISON.md)
and [what Plezy would need before this fork could retire](../docs/FORK_RETIREMENT.md).

### Capabilities outside these clients

| Feature | Plex | Plezy | Pleazyng |
| --- | --- | --- | --- |
| [Full browser player and server-management UI](../docs/FEATURE_COMPARISON.md#browser-client) | **Yes** | **—** | **—**<br>*(browser-based book reading is a separate feature)* |
| [Roku, PlayStation and Xbox apps](../docs/FEATURE_COMPARISON.md#device-coverage) | **Yes** | **—** | **—** |
| [Free movies/shows and FAST channels](../docs/FEATURE_COMPARISON.md#plex-hosted-content) | **Yes** | **—** | **—**<br>*(personal-server TV and independent IPTV are different sources)* |
| [Movie rentals and purchases](../docs/FEATURE_COMPARISON.md#rentals-and-purchases) | **Yes** | **—** | **Storefront links only**<br>*(no rental-library playback)* |
| [Photo libraries, albums and slideshows](../docs/FEATURE_COMPARISON.md#photo-libraries) | **Yes** | **—** | **—**<br>*(artwork screensavers and comic images are not photo-library support)* |
| [Social profiles and shareable lists](../docs/FEATURE_COMPARISON.md#social-and-lists) | **Yes** | **Watchlist/catalog integration only** | **Watchlist/catalog integration and local shortlists**<br>*(no equivalent social network)* |
| [Interactive music journeys and AI DJ controls](../docs/FEATURE_COMPARISON.md#plexamp-specialized-features) | **Yes** | **—**<br>*(ordinary Instant Mix is available)* | **—**<br>*(ordinary Instant Mix is available)* |
| [CarPlay / Android Auto projection, Siri music integration](../docs/FEATURE_COMPARISON.md#car-and-voice-integrations) | **Yes** | **—** | **—**<br>*(Android Automotive layout detection is not a projection integration)* |
| [Headless Raspberry Pi music endpoint](../docs/FEATURE_COMPARISON.md#headless-music) | **Yes** | **—** | **—** |
| [Companion remote protocol / Alexa / Sonos integrations](../docs/FEATURE_COMPARISON.md#companion-protocol) | **Limited**<br>*(platform restrictions apply)* | **Own Plezy Remote protocol** | **Own remote and automation links**<br>*(different protocol)* |
| [Server-assisted external-SRT Auto-Sync](../docs/FEATURE_COMPARISON.md#server-subtitle-auto-sync) | **Yes** | **—** | **Local subtitle tools**<br>*(no equivalent server auto-sync request workflow)* |
| [Server hosting, analysis and sharing administration](../docs/FEATURE_COMPARISON.md#server-owned-capabilities) | **Yes** | **Uses an existing server** | **Uses an existing server**<br>*(does not replace its administration or analysis)* |

### Plezy features inherited by Pleazyng that differ from Plex

These are shared fork features, not Pleazyng-only additions. Their
[in-repo baseline notes](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline)
link the audited upstream inventory.

| Feature | Plex | Plezy | Pleazyng |
| --- | --- | --- | --- |
| [Plex, Jellyfin and Emby together in one client](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **Plex servers only** | **Yes** | **Yes**<br>*(inherited)* |
| [Combined cross-backend search and duplicate-copy selection](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **Plex ecosystem** | **Yes** | **Yes**<br>*(inherited, extended with Files/books/catalogs)* |
| [Trakt, MyAnimeList, AniList and Simkl catalogs, watchlists and scrobbling](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **No equivalent built-in multi-tracker workflow** | **Yes** | **Yes**<br>*(inherited)* |
| [Seerr requests with season, 4K and destination choices](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **External tools needed** | **Yes** | **Yes**<br>*(inherited)* |
| [Open Watch Party across users' own Plex/Jellyfin/Emby copies](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **Plex Watch Together remains in Web**<br>*(being retired from new native apps)* | **Yes** | **Yes**<br>*(inherited; additional recovery/room controls)* |
| [MPV shader controls and configurable ASS/SSA rendering](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **Client-dependent subtitle/rendering controls** | **Yes**<br>*(supported player paths)* | **Yes**<br>*(inherited, with additional tools below)* |
| [External Android player handoff with progress returned to the app](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **No equivalent documented workflow** | **Yes** | **Yes**<br>*(inherited)* |
| [Open-source application that can be built and modified](../docs/FEATURE_COMPARISON.md#inherited-plezy-baseline) | **Official apps/server are proprietary** | **Yes**<br>*(GPL-3.0)* | **Yes**<br>*(GPL-3.0; dependencies retain their own licenses)* |

### Pleazyng additions without an equivalent in either inventory

Each feature name links to its in-repo operating guide or implementation record.
These rows describe the specific workflow named, rather than claiming that Plex
lacks music, subtitles, recommendations or file playback in general.

| Feature | Plex | Plezy | Pleazyng |
| --- | --- | --- | --- |
| [Serverless Files and books profiles](../docs/FILES_AND_BOOKS.md) | **—** | **—** | **Yes**<br>*(no media-server account needed)* |
| [Direct SMB, NFS, FTP/FTPS, SFTP, DLNA, WebDAV and S3 source browsing](../docs/FILES_AND_BOOKS.md) | **Server can mount storage**<br>*(not this direct-client workflow)* | **—** | **Yes**<br>*(provider/platform limits apply)* |
| [Google Drive, OneDrive and Dropbox source libraries](../docs/FILES_AND_BOOKS.md) | **—** | **—** | **Yes**<br>*(configured account/provider required)* |
| [Local/NAS video libraries with NFO/poster sidecars and metadata matching](../docs/FILES_AND_BOOKS.md) | **Server-managed libraries instead** | **—** | **Yes**<br>*(direct-source indexing, offline sidecars and confidence-gated lookups)* |
| [OPDS catalogs and EPUB/PDF reading with notes, highlights and read-along](../docs/FILES_AND_BOOKS.md) | **—** | **—** | **Yes**<br>*(native EPUB, comics and raster PDF pages on tvOS; remote controls supported; Linux uses a browser surface)* |
| [Komga / CBZ comic reading with spreads, RTL and page controls](../docs/plezyng/comics/DELIVERY.md) | **—** | **—** | **Yes**<br>*(reader/platform qualification limits documented)* |
| [Audiobookshelf and dedicated multipart audiobook workflows](../docs/FILES_AND_BOOKS.md) | **Music-library workarounds, not a dedicated book client** | **—** | **Yes**<br>*(ordering, chapters, bookmarks, speed and resume)* |
| [Hardcover shelves and edition-aware reading-progress updates](../docs/plezyng/service-integrations/README.md) | **—** | **—** | **Yes**<br>*(preview/undo; exact edition matching)* |
| [Open Library / Google Books discovery and book/comic storefront handoffs](../docs/plezyng/service-integrations/README.md) | **Video discovery, not these book workflows** | **—** | **Yes**<br>*(catalog/link access does not imply ownership or playback)* |
| [Encrypted reading/listening progress and annotation sync](../docs/FILES_AND_BOOKS.md) | **—** | **—** | **Yes**<br>*(supported storage targets; explicit conflict resolution)* |
| [Find your next mixed-media discovery deck](../docs/plezyng/swipe/README.md) | **Video discovery, not a mixed book/comic/audio/video deck** | **—** | **Yes**<br>*(source, genre, mood, familiarity and offline filters)* |
| [Saved picks, undo/history, pick comparison and co-present voting](../docs/plezyng/swipe/DELIVERY.md) | **Watchlists/Lists, not this local decision workflow** | **—** | **Yes**<br>*(optional encrypted sync)* |
| [User-configured AI reranking of mixed-media picks](../docs/plezyng/swipe/README.md) | **—** | **—** | **Opt-in**<br>*(ordinary ranking remains available)* |
| [Debrid cloud-file libraries and durable preparation jobs](../docs/plezyng/remote-streams/README.md) | **—** | **—** | **Implemented**<br>*(Real-Debrid, AllDebrid, Premiumize and TorBox; live-provider qualification remains open)* |
| [Stremio add-on catalogs and stream selection](../docs/plezyng/remote-streams/README.md) | **—** | **—** | **Implemented**<br>*(HTTPS add-ons, account import and source-local resume)* |
| [Native libtorrent source streaming](../docs/plezyng/remote-streams/IMPLEMENTATION.md) | **—** | **—** | **Requires the compatible packaged runtime**<br>*(provider/device limits apply)* |
| [OpenSubsonic/Subsonic music-server browsing and playback](../docs/FILES_AND_BOOKS.md) | **Plex music servers only** | **—** | **Yes**<br>*(configured server; local resume, no provider-side scrobbling)* |
| [RSS/Atom podcasts, directory discovery, OPML and podcast chapters](../docs/plezyng/podcasts/IMPLEMENTATION.md) | **Native podcast service retired** | **—** | **Yes**<br>*(Apple Podcasts / optional Podcast Index / Audiobookshelf)* |
| [Podcast auto-download/retention and optional gpodder sync](../docs/plezyng/podcasts/CLIENT_CONTRACT.md) | **—** | **—** | **Implemented**<br>*(protocol/device qualification limits apply)* |
| [Karaoke songbook, singer rotation and CD+G/timed-lyric workflows](../docs/plezyng/karaoke/PLAN.md) | **—** | **—** | **Partial**<br>*(licensed catalogs, OS kiosk hardening, room reservations and native microphone monitoring remain open)* |
| [Profile-owned M3U/XMLTV, Xtream, Tunerr, Dispatcharr and Stalker IPTV](../docs/plezyng/iptv/PLAN.md) | **Tuner/DVR support is a different workflow** | **—** | **Partial**<br>*(source adapters exist; plan reconciliation, provider and device acceptance remain open)* |
| [Universal network inputs, radio playlists, ISO/disc inputs and source queues](../docs/UNIVERSAL_MEDIA.md) | **Some apps open local video**<br>*(no equivalent universal input workflow)* | **—** | **Yes**<br>*(HTTP(S), HLS, RTSP/RTMP, UDP/RTP and supported file/disc paths)* |
| [Desktop folder queues and sibling-relative M3U export](../docs/UNIVERSAL_MEDIA.md) | **—** | **—** | **Yes**<br>*(explicit local inputs and bounded scans)* |
| [Foreground Wi-Fi file transfer into profile-owned storage](../docs/UNIVERSAL_MEDIA.md#transfer-files-over-wi-fi) | **—** | **—** | **Yes**<br>*(desktop/handheld Android; active session required)* |
| [Desktop screen/camera capture and live preview](../docs/UNIVERSAL_MEDIA.md) | **—** | **—** | **Yes**<br>*(compatible devices/FFmpeg/MPV required)* |
| [Temporary private-LAN HLS sharing](../docs/UNIVERSAL_MEDIA.md) | **Media Server sharing is a different service** | **—** | **Yes**<br>*(session-owned sharing from desktop)* |
| [Local conversion/remux and live-stream recording](../docs/UNIVERSAL_MEDIA.md) | **Server optimization is a different workflow** | **—** | **Yes**<br>*(supported desktop tools/encoders required)* |
| [Data-only search extensions and bundled `plezyctl` media tools](../docs/UNIVERSAL_MEDIA.md) | **Public API, not this bundled tool workflow** | **—** | **Yes**<br>*(HTTPS search providers and existing Open media UI)* |
| [Named local playback bookmarks and A/B segment looping](../docs/VLC_FEATURE_PARITY.md) | **—** | **—** | **Yes**<br>*(supported seekable player paths)* |
| [Local speech-to-subtitle, translation and bilingual revision review](../docs/plezyng/subtitles/PLAN.md) | **Subtitle search/auto-sync, not a local transcription/translation editor** | **—** | **Implemented**<br>*(local models/audio inputs and export/attachment limits apply)* |
| [Live caption/transcript capture and search](../docs/plezyng/subtitles/LIVE_CAPTURE.md) | **—** | **—** | **Partial**<br>*(native capture/backend support required; webOS needs supplied audio)* |
| [Motion & clarity presets, blending and motion-compensated frame generation](../docs/plezyng/motion-clarity/guide.md) | **—**<br>*(TV/driver processing is external)* | **—** | **Yes on compatible MPV paths**<br>*(platform limits apply)* |
| [Neural / NPU motion processing](../docs/plezyng/motion-processing.md) | **—** | **—** | **Experimental**<br>*(included on compatible platforms; Settings opt-in, off by default)* |
| [Dolby Vision Profile 7 FEL reconstruction experiments](../docs/maintainers/dv-platform-buildout.md) | **Native DV playback is not a general FEL reconstruction control** | **—** | **Experimental**<br>*(normal compatible builds; automatic by default with compatibility fallback)* |
| [Offline FEL-to-HDR/SDR processing tools](../docs/maintainers/dv-platform-buildout.md) | **—** | **—** | **Experimental**<br>*(packaged compatible tools; output qualification remains separate)* |
| [Importable projectM/MilkRust visualizer preset packs](../docs/plezyng/visualizations/USER_GUIDE.md) | **Built-in Plexamp visuals, not this preset-pack workflow** | **—** | **Experimental**<br>*(native engine/PCM/runtime requirements apply)* |
| [Embedded GameStream/Moonlight game receiver](../docs/games/ARCHITECTURE.md) | **Plex Arcade retired**<br>*(not a GameStream client)* | **—** | **Experimental**<br>*(Android and compatible hosts)* |
| [Embedded Steam receivers and game-session controls](../docs/games/ARCHITECTURE.md) | **—** | **—** | **Experimental**<br>*(host, SDK and network qualification varies)* |
| [RomM catalogs, play routes, offline games and save sync](../docs/games/ROMM_INTEGRATION.md) | **—** | **—** | **Partial**<br>*(core/signing/device limits documented)* |
| [App-owned floating / side-by-side Multiview workspace](../docs/plezyng/multiview/DELIVERY.md) | **—** | **—** | **Partial**<br>*(two video slots and detached desktop windows are implemented in source; concurrent decoding/composition remain unverified)* |
| [Local PIN gates for Settings, download deletion and Explore](../docs/plezyng/HANDOFF.md#implemented-in-this-work-branch) | **Plex Home PIN is a different account control** | **—** | **Yes**<br>*(profile-local gates and Explore visibility)* |
| [Portable settings backup/restore through HTTPS WebDAV](../docs/plezyng/HANDOFF.md#remaining-work-and-platform-limits) | **—** | **Local settings import/export only** | **Yes**<br>*(excludes credentials, media and history)* |

### Other Pleazyng extensions to existing features

Plex already offers versions of these capabilities. The difference is the
specific controls, backend coverage or platform route, not exclusive ownership
of the whole feature category.

| Feature | Plex | Plezy | Pleazyng |
| --- | --- | --- | --- |
| [Converted downloads, per-rule quality and Continue Watching cleanup](../docs/plezyng/HANDOFF.md#implemented-in-this-work-branch) | **Downloads, quality and keep/unplayed rules**<br>*(Plex requirements apply)* | **Downloads and automatic sync rules** | **Adds per-rule quality, shelf-driven cleanup and cross-server conversion**<br>*(live-server limits documented)* |
| [Pre-play track selection, per-show memory and subtitle automation](../docs/plezyng/HANDOFF.md#implemented-in-this-work-branch) | **Account/player track preferences and subtitle search** | **Per-title/server track choices** | **Adds per-show and pre-play workflows, preferred-language fetching and scoped offsets** |
| [Dual subtitles, cue alignment and drift/cut correction](../docs/plezyng/subtitles/PLAN.md) | **Server-assisted external-SRT Auto-Sync with Plex Pass** | **Track, styling and timing controls** | **Adds local cue/two-anchor/review tools on compatible paths**<br>*(not identical to Plex Auto-Sync)* |
| [Ten-band EQ and video/audio effects](../docs/VLC_FEATURE_PARITY.md) | **Plexamp music EQ** | **Passthrough/channel/loudness controls** | **Adds MPV EQ, stereo widening, ambience and pitch controls**<br>*(effects disable passthrough)* |
| [Loudness-aware Sweet Fades and recorded-commercial marker skipping](../docs/FEATURE_COMPARISON.md#client-playback-extensions) | **Yes**<br>*(Plexamp / compatible Plex players)* | **Not listed in audited upstream features** | **Adds opt-in music fades and commercial-marker controls using server-provided data** |
| [Merged/custom Home rows and presentation controls](../docs/plezyng/HANDOFF.md#implemented-in-this-work-branch) | **Customizable Plex sources/recommendations** | **TV layout and spotlight controls** | **Adds cross-server row composition, row sizing and separate Continue Watching / Next Up** |
| [Google Cast handoff](../docs/plezyng/HANDOFF.md#implemented-in-this-work-branch) | **Yes**<br>*(supported controller apps)* | **Not listed in audited upstream features** | **Android/iOS handoff and progress reporting**<br>*(receiver/network limits apply)* |
| [LG webOS and Samsung Tizen packages](../docs/FEATURE_COMPARISON.md#native-tv-ports) | **Official apps** | **Not in audited upstream targets** | **Published native packages**<br>*(model/firmware and device qualification remain limited)* |
| [Media/profile/control automation links](../docs/plezyng/android-automation.md) | **Plex-specific integrations** | **Upstream app links and Plezy Remote** | **Canonical `pleazyng://` links, profile selection and active-video controls** |
| [LG native audio/subtitle paths and playback diagnostics](../docs/maintainers/webos-tv.md) | **Device-dependent codecs/subtitle rendering** | **No upstream LG port** | **Native LG route**<br>*(SUP-sidecar overlay and source-aware diagnostics have documented limits)* |

<details>
<summary>Shared feature baseline — already present in Plezy and retained by Pleazyng</summary>

| Feature family | Plex | Plezy | Pleazyng |
| --- | --- | --- | --- |
| Movie/TV libraries, collections, playlists, search, filters and extras | **Yes** | **Yes** | **Yes**<br>*(inherited)* |
| Continue Watching, resume, queues, shuffle, autoplay, chapters and thumbnails | **Yes** | **Yes** | **Yes**<br>*(inherited)* |
| Direct play, server transcodes, track selection, HDR/DV and passthrough | **Client/server/device dependent** | **Yes**<br>*(compatible paths)* | **Yes**<br>*(inherited; platform limits apply)* |
| Subtitles, styling, online search, speed, zoom, PiP and refresh matching | **App/device dependent**<br>*(some Plex Pass features)* | **Yes**<br>*(compatible paths)* | **Yes**<br>*(inherited and extended)* |
| Music browsing, Instant Mix, gapless queues, lyrics and background controls | **Yes**<br>*(Plexamp / supported apps)* | **Yes** | **Yes**<br>*(inherited)* |
| Personal-server Live TV, EPG and DVR controls | **Yes**<br>*(tuner/server/Plex Pass requirements)* | **Yes**<br>*(backend dependent)* | **Yes**<br>*(inherited and extended)* |
| Offline downloads, queue management and automatic sync | **Plex Pass / supported clients** | **Yes**<br>*(no tvOS downloads)* | **Yes**<br>*(inherited and extended)* |
| Profiles, Plex Home PIN switching, watch-state sync and metadata/art editing | **Yes**<br>*(appropriate permissions)* | **Yes** | **Yes**<br>*(inherited)* |
| Remote-friendly navigation, desktop/mobile/TV layouts and platform integrations | **App dependent** | **Yes** | **Yes**<br>*(inherited)* |
| Windows, macOS, Linux, Android/Fire TV, iOS and tvOS clients | **Yes** | **Yes** | **Yes**<br>*(inherited)* |

</details>

Plex server/account entitlements still apply where Plex enforces them, including
remote streaming, Downloads, DVR and server analysis. Neither client grants
Plex Pass or replaces server hardware transcoding. Provider-gated
[Watchmode/MusicKit pilots](../docs/plezyng/service-integrations/README.md)
and the [deferred full Discord client](../docs/plezyng/discord/DELIVERY.md) are not
counted as generally available features. Dolby Vision/FEL routing is automatic by default with compatibility fallback; neural motion processing remains opt-in;
see the linked qualification records before assuming a particular device works.

## What Pleazyng has built

Pleazyng builds on upstream Plezy with a broad set of features for Plex, Jellyfin, and Emby, wherever each server's APIs allow. The table below highlights delivered code, links related upstream work for context, and notes platform or server limitations. An implementation entry describes code presence; it does not imply live-server or device qualification unless that evidence is stated.

| Area | Related upstream work | Pleazyng status |
| --- | --- | --- |
| Downloads | Converted download quality; per-rule quality; auto-download Continue Watching items and remove them when they leave the shelf ([#1145](https://github.com/edde746/plezy/issues/1145), [#1413](https://github.com/edde746/plezy/issues/1413), [#1847](https://github.com/edde746/plezy/pull/1847), [#1978](https://github.com/edde746/plezy/issues/1978), [#2181](https://github.com/edde746/plezy/issues/2181), [#2206](https://github.com/edde746/plezy/issues/2206)) | Code is implemented for Plex, Jellyfin, and Emby; validation against real servers remains pending. Jellyfin and Emby use progressive transcodes that restart after an interrupted transfer. |
| Downloads | Local Plex connections ([#1447](https://github.com/edde746/plezy/issues/1447)/[#2248](https://github.com/edde746/plezy/pull/2248)); download size and storage usage ([#2376](https://github.com/edde746/plezy/pull/2376)); manual sync and random episode selection ([#1197](https://github.com/edde746/plezy/pull/1197), [#1199](https://github.com/edde746/plezy/pull/1199)) | Implemented in Pleazyng |
| Downloads | Playlist downloads and watched-item cleanup ([#1721](https://github.com/edde746/plezy/issues/1721), [#2600](https://github.com/edde746/plezy/issues/2600), [#1413](https://github.com/edde746/plezy/issues/1413), [#2181](https://github.com/edde746/plezy/issues/2181)); orphan cleanup | Playlist downloads and watched-item cleanup are implemented. The Downloads screen can review and remove orphaned tagged files in the default app-managed folders; custom/SAF roots, legacy files, shared artwork, and iOS Documents are left untouched. |
| Profiles and privacy | PIN-gate download deletion, settings, and Explore; hide Explore per profile ([#1924](https://github.com/edde746/plezy/issues/1924), [#2514](https://github.com/edde746/plezy/issues/2514)) | Local profile PIN gates Settings, download deletion, and entry to Explore; Explore can also be hidden per profile. Plex Home PINs remain server-owned. |
| Audio and subtitles | Remember choices per show; choose tracks before playback; always-on subtitles and preferred-language fetching; per-item sync offsets ([#84](https://github.com/edde746/plezy/issues/84), [#1758](https://github.com/edde746/plezy/issues/1758), [#1956](https://github.com/edde746/plezy/pull/1956), [#2116](https://github.com/edde746/plezy/issues/2116), [#2182](https://github.com/edde746/plezy/issues/2182), [#2346](https://github.com/edde746/plezy/pull/2346), [#2382](https://github.com/edde746/plezy/issues/2382), [#2792](https://github.com/edde746/plezy/issues/2792)) | Code implements per-show memory, optional pre-play selection, device-local preferred-language selection and opt-in provider downloads, and scoped sync offsets across Plex, Jellyfin, and Emby. Per-show choices are app-profile local; real-server validation remains pending. Explicit server-selected tracks, account Off, and local picks remain authoritative. |
| Files and books | Standalone file sources, metadata, subtitles, ebooks and audiobooks | SMB2/3, optional encrypted NFSv3 RPC-with-TLS, FTP-family, SFTP, DLNA, Komga, WebDAV, S3, OPDS, cloud drives and Audiobookshelf; local Kodi/Jellyfin NFO/posters, confidence-gated Trakt metadata/cast/artwork/trailers, and OpenSubtitles search (including SMB; file-hash matching when an exact local or cached copy is available); EPUB/PDF and CBZ/CBR/CB7 comic archives, multipart audiobook playback and progress sync through app-owned state files. Cloud sync never uploads or edits playback media. Availability varies by platform; see the [setup guide](../docs/FILES_AND_BOOKS.md) for limits and security. |
| Universal media tools | Direct media URLs, radio playlists, local files, capture, sharing, extensions, Wi-Fi transfer, conversion, recording and picture controls | **Open media** handles session-only HTTP(S)/MPV streams, M3U/PLS/HLS playlists, temporary file and desktop folder queues, and supported ISO/disc inputs; the active source player offers queue browsing, upcoming-file shuffle, repeat, and item selection in one adaptive sheet. Eligible desktop queues can be saved as sibling-relative M3U files in current playback order. MPV exposes direct-input File Info and edition/disc-title choices when available. Safe stream favorites are profile-local. Desktop tools add screen/camera recording and live preview, temporary private-LAN HLS sharing, declarative HTTPS search extensions, `plezyctl` (Python 3.10+), FFmpeg conversion and MPV live-stream recording. See the [Open media guide](../docs/UNIVERSAL_MEDIA.md) and [VLC feature comparison](../docs/VLC_FEATURE_PARITY.md) for privacy and platform limits. |
| Cloud and add-on streaming | — | Real-Debrid/AllDebrid QR or PIN connection, Premiumize/TorBox API-key validation, on-demand cloud-file browsing through Files and books, cached cloud-video Search and Home posters, Stremio QR account linking with a selectable add-on import preview and configurable local stream priority, and manual HTTPS add-on setup. Reimport preserves local add-on order and enabled state. Enabled add-ons get daily manifest checks while the profile is active; settings show pending changes for explicit review. Supported add-on catalogs appear in Explore; stream options open from existing title details. Matched server items use the shared video player and queue, with resume updates reconciled through the local watch queue. Credentials are encrypted and profile-scoped. Native peer-to-peer playback and canonical cloud/server library-card merging are implemented; live provider and packaged-device qualification remain open. Matched external playback reports active sessions through its owning server; live server acceptance remains pending. See the [connected streaming guide](../docs/plezyng/remote-streams/README.md). |
| Subtitle controls | Live styling preview ([#2347](https://github.com/edde746/plezy/pull/2347)); in-player size and position controls ([#95](https://github.com/edde746/plezy/issues/95), [#689](https://github.com/edde746/plezy/issues/689), [#2174](https://github.com/edde746/plezy/issues/2174)); load a local subtitle file ([#1431](https://github.com/edde746/plezy/issues/1431)) | Local/archive import, dual-track controls, exact and cue-based sync, drift preview/undo, cue navigation/replay, and corrected export are implemented. Local AI workflows add WAV-based speech recognition, translation, automatic timing/cut repair, bilingual review, revision history and server attachment. Live capture, model availability and acceleration depend on the player and packaged runtime; device qualification remains open. See [Subtitles and local AI](playback-and-library-features.md#subtitles-and-local-ai). |
| Playback | Swipe-to-seek ([#2601](https://github.com/edde746/plezy/pull/2601)), frame stepping ([#1584](https://github.com/edde746/plezy/pull/1584)), subtitle-delay hotkeys ([#2824](https://github.com/edde746/plezy/pull/2824)), remembered version across episodes ([#2563](https://github.com/edde746/plezy/pull/2563)), video playlist repeat ([#1757](https://github.com/edde746/plezy/pull/1757)/[#1985](https://github.com/edde746/plezy/issues/1985)) | Implemented in Pleazyng |
| Playback | Plex cinema pre-rolls ([#970](https://github.com/edde746/plezy/issues/970)/[#2483](https://github.com/edde746/plezy/pull/2483)); random local pre-rolls ([#2271](https://github.com/edde746/plezy/pull/2271)); theme music ([#791](https://github.com/edde746/plezy/issues/791)/[#2170](https://github.com/edde746/plezy/pull/2170)/[#2596](https://github.com/edde746/plezy/pull/2596)) | Server-configured cinema intro code is present for Plex, Jellyfin, and Emby; real-server validation remains pending. Local pre-rolls, detail-page theme songs, and home spotlight music are implemented in the app. |
| Playback | Background video/audio-only mode ([#367](https://github.com/edde746/plezy/issues/367)), mpv equalizer ([#2292](https://github.com/edde746/plezy/pull/2292)), local/remote quality presets ([#2064](https://github.com/edde746/plezy/issues/2064)), opt-in TheIntroDB fallback ([#389](https://github.com/edde746/plezy/issues/389), [#1110](https://github.com/edde746/plezy/issues/1110), [#1886](https://github.com/edde746/plezy/pull/1886)) | Optional audio-only background playback is implemented on handheld Android and iOS; Android uses the OS media playback service. A ten-band device-local equalizer plus MPV stereo widening, room ambience, and pitch shift are available where the build and track support them; opt-in intro fallback is implemented. |
| Browsing | Director links ([#2762](https://github.com/edde746/plezy/pull/2762)), library item counts ([#1516](https://github.com/edde746/plezy/pull/1516)), Watchlist filters ([#2725](https://github.com/edde746/plezy/pull/2725)), MDBList Explore lists ([#2740](https://github.com/edde746/plezy/pull/2740)), Seerr search results ([#2811](https://github.com/edde746/plezy/pull/2811)) | Implemented in Pleazyng |
| Browsing | Search by actor or director ([#1517](https://github.com/edde746/plezy/issues/1517), [#2368](https://github.com/edde746/plezy/issues/2368)); random movie or library shuffle ([#1561](https://github.com/edde746/plezy/issues/1561), [#2741](https://github.com/edde746/plezy/issues/2741), [#2757](https://github.com/edde746/plezy/issues/2757)); show end time on detail pages ([#2671](https://github.com/edde746/plezy/issues/2671)) | People search, random movie selection, and shuffled playback of movie and TV libraries are implemented across connected servers; detail-page finish time is shown on media details |
| Home screen | Configurable rows, merged library and collection rows, organizer controls, and Plex account layout sync ([#1652](https://github.com/edde746/plezy/issues/1652)/[#2203](https://github.com/edde746/plezy/pull/2203)) | Implemented; Plex account sync applies to Plex profiles. Custom rows can combine selected libraries across connected servers |
| Home screen | Separate Next Up; hide empty libraries or backdrop art; Continue Watching row sizing ([#2498](https://github.com/edde746/plezy/pull/2498), [#2690](https://github.com/edde746/plezy/issues/2690), [#2701](https://github.com/edde746/plezy/issues/2701), [#2723](https://github.com/edde746/plezy/pull/2723), [#2784](https://github.com/edde746/plezy/issues/2784)) | Continue Watching and Next Up have separate Home rows and independent visibility/order. Empty-library filtering hides a library only when its server reports an explicit count of zero; unknown counts remain visible. Backdrop visibility and row sizing are implemented. The legacy hero banner visibility setting and TV clock already exist. |
| Servers and links | Preferred server ([#591](https://github.com/edde746/plezy/issues/591), [#1529](https://github.com/edde746/plezy/pull/1529), [#2720](https://github.com/edde746/plezy/issues/2720)); media watch links ([#2681](https://github.com/edde746/plezy/pull/2681)); return from external players with synced progress ([#2738](https://github.com/edde746/plezy/pull/2738)) | Preferred server is stored per profile and moves first in aggregate queries across Plex, Jellyfin, and Emby; watch links and external-player return sync are implemented |
| Live TV | Timeshift timeline ([#2300](https://github.com/edde746/plezy/pull/2300)) | Plex implementation is in the fork; Jellyfin/Emby DVR-window support remains under investigation because their public playback APIs do not expose the tuner's seekable capture window |
| Integrations | Google Cast ([#126](https://github.com/edde746/plezy/issues/126)); new-episode notifications ([#1146](https://github.com/edde746/plezy/issues/1146)); content screensaver ([#401](https://github.com/edde746/plezy/issues/401)) | Google Cast handoff code is implemented on Android and iOS through the default media receiver; receiver codec/container support and server reachability are required, and physical-receiver validation remains pending. Profile-scoped episode alerts poll connected Plex, Jellyfin, and Emby libraries while the app is foregrounded; Android/iOS device validation remains pending, and alerts do not have a background push source. The screensaver rotates artwork from selected connected libraries after an idle timeout. |
| Automation | Home Assistant control and Android automation intents ([#823](https://github.com/edde746/plezy/issues/823), [#1996](https://github.com/edde746/plezy/issues/1996)) | Android `ACTION_VIEW` links can open cross-server `pleazyng://watch` media, select an existing profile with `pleazyng://profile?id=…`, and control the active video session with `pleazyng://control` commands `play`, `pause`, `toggle`, or `stop`. Home Assistant can invoke these through an Android intent bridge; this does not expose Pleazyng as a native Plex Companion player in Home Assistant. See the [Android automation guide](../docs/plezyng/android-automation.md). |
| Settings and diagnostics | Save logs to a file ([#2496](https://github.com/edde746/plezy/pull/2496)); cloud settings backup ([#1795](https://github.com/edde746/plezy/issues/1795)) | Log export is implemented; cloud settings backup uploads and restores only the portable settings JSON through an HTTPS WebDAV file endpoint. Server credentials, playback history and media files stay on their existing paths. |
| Cross-media discovery | — | Find your next combines media from configured sources with Saved picks, history/undo, comparison, local taste controls and co-present shortlist voting. Optional AI reranking and encrypted Saved-pick sync are opt-in; see the [delivery record](../docs/plezyng/swipe/DELIVERY.md). |
| Listening and reading | — | Dedicated podcast discovery/subscriptions, OpenSubsonic music, EPUB/PDF and CBZ/CBR/CB7 readers, Komga comics, Audiobookshelf and Hardcover shelf/progress integration extend the server libraries. See [Files, books and listening](../docs/FILES_AND_BOOKS.md). |
| Games and media workspace | — | Experimental embedded GameStream/Steam receivers and an app-owned Multiview workspace are present in source. Native composition, simultaneous decoding, host sessions and device qualification remain platform-specific gates; see [Games](../docs/games/ARCHITECTURE.md) and [Multiview](../docs/plezyng/multiview/DELIVERY.md). |
| Playback experiments | — | Opt-in Neural motion processing, native projectM/MilkRust preset visualizers and Dolby Vision FEL work have separate runtime and qualification requirements. See [Experimental playback and workspace](playback-and-library-features.md#experimental-playback-and-workspace). |

This table is a snapshot of downstream work and its current limits. The linked upstream requests provide context for the gap Pleazyng addresses; equivalent upstream implementations can replace the corresponding downstream code when their behavior and server coverage match.

<p>
  <a href="https://pleazyng.app/">Website</a> ·
  <a href="https://github.com/edde746/plezy">Upstream Plezy</a> ·
  <a href="https://github.com/snapetech-org/pleazyng/issues">Pleazyng issues</a> ·
  <a href="download-and-setup.md#download">Download</a> ·
  <a href="../CONTRIBUTING.md">Contributing</a> ·
  <a href="../LICENSE">License</a>
</p>

<p align="center">
  <img src="../assets/branding/pleazyng-artwork-dark.webp" alt="Pleazyng by SnapeTech — brand illustration" width="900" />
</p>

[All guides](README.md) · [Back to Pleazyng](../README.md)
