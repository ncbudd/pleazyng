[Pleazyng](../README.md) / [Guides](README.md) / Playback and library features

# Playback and library features

- [Features](#features)
  - [Private connections](#private-connections)
  - [Browse & Discover](#browse--discover)
  - [Find your next](#find-your-next)
  - [Explore & Requests](#explore--requests)
  - [Files, books, comics & audiobooks](#files-books-comics--audiobooks)
  - [Cloud & add-on streaming](#cloud--add-on-streaming)
  - [Playback](#playback)
  - [Subtitles and local AI](#subtitles-and-local-ai)
  - [Music](#music)
  - [Podcasts](#podcasts)
  - [Live TV & DVR](#live-tv--dvr)
  - [Downloads & Offline](#downloads--offline)
  - [Watch Together](#watch-together)
  - [Games & home streaming](#games--home-streaming)
  - [Experimental playback and workspace](#experimental-playback-and-workspace)
  - [Integrations](#integrations)
  - [Platform & Customization](#platform--customization)
- [Dolby Vision experiments](#dolby-vision-experiments)

## Features

This list covers the current Pleazyng codebase, including additions since the fork. Server APIs, build options and native runtimes determine availability. Experimental and gated features are identified below; implementation does not by itself establish a published package or device qualification.

### Private connections

Set up a private media server before sign-in with WireGuard, Tailscale, Headscale or Tailcat. The [setup guide](../docs/plezyng/private-connections.md) covers QR codes, device pairing, automatic connections and troubleshooting. See [platform coverage and verification](../docs/maintainers/private-connections.md) for current limits.

### <img src="../assets/readme_icons/browse.svg" height="20" alt="" align="center" /> Browse & Discover

- Libraries, collections, and playlists — video and audio
- Shuffle a whole movie or TV library
- Discover hub — Continue Watching, Next Up, trending, and recommendations
- Configurable Home rows: merge Recently Added / Recently Released across whichever libraries you pick, or a collections row scoped to specific libraries or collections
- Hide Home backdrop artwork and choose compact, standard, or large Continue Watching cards
- Cross-server search across connected Plex, Jellyfin, and Emby libraries, including actors and directors
- Unified Search also includes indexed Files and books, connected catalogs and Seerr; exact catalog IDs suppress duplicate server/catalog results
- Continue Watching shows a title held in several libraries or on several servers once, and asks which copy to play
- Filtering, sorting, and alphabetical jump navigation
- Folder browsing and folder playback — home-video libraries open in folder view
- Resolution, HDR/Dolby Vision, and audio-format badges on cards and detail pages
- Favorites and unwatched library filters[^mb]
- Extras — trailers, deleted scenes, behind-the-scenes
- Genre browsing, bulk watch-state actions, and library/collection/playlist controls

### Find your next

- A cross-media discovery deck for video, music, books, comics, audiobooks and live programs, with touch, keyboard, D-pad and gamepad controls
- Source, genre, mood, familiarity and available/offline filters; explicit preferred/avoided genres and per-pick hide, restore and taste reset
- Profile-local Saved picks, review history, undo/retry, two- or three-pick comparison, and private pass-the-device shortlist voting
- Bounded OPDS sample previews, exact-ID adaptation links, and browse-only Open Library candidates
- Optional AI reranking through a user-configured endpoint, with ordinary ranking as fallback; optional encrypted Saved-pick sync
- See the [discovery guide and delivery limits](../docs/plezyng/swipe/README.md)

### <img src="../assets/readme_icons/explore.svg" height="20" alt="" align="center" /> Explore & Requests

- Explore tab — watchlist, trending, popular, and recommendation rows from Plex Discover[^plex], Trakt, MyAnimeList, AniList, Simkl, and Seerr[^connect]
- Search any connected catalog source
- Catalog titles matched back to your own libraries by external ID
- Seerr — request movies and shows with per-season, 4K, and advanced destination options, and see request status inline
- [Minimal Requests](../docs/SEERRNG_REQUESTS.md) — a native user-only Requests destination for movies, TV seasons, ebooks and audiobooks; SeerrNG provides book discovery/request APIs, with administration kept in its web interface
- Watchlist sits above Libraries even when empty. Use the bookmark beside Play or the menu’s **On this device** action to save a movie or show for the active profile. The list works offline and downloaded titles can open offline.
- Filter Watchlist by source or media type, search titles and sort by title or year. Each entry identifies its source. Removing it only affects that copy. On TV, connected account actions remain in **More → Your library**.
- Watchlist sync — add and remove titles on Plex, Trakt, MyAnimeList, AniList, and Simkl from anywhere in the app
- Custom MDBList Explore lists and a searchable, region-aware directory of official provider/storefront destinations

### Files, books, comics & audiobooks

- Start with a local profile and use Files and books without a Plex, Jellyfin or Emby account
- Local imports and desktop folders; SMB2/3, NFSv3 with optional RPC-with-TLS, FTP/FTPES/FTPS, SFTP, DLNA/UPnP, WebDAV/Nextcloud and S3-compatible sources
- Public-library links to Open Library, Hoopla, The Palace Project, cloudLibrary, BorrowBox, Cantook and Onleihe; sign in and manage loans on provider websites. See [Public-library setup](../docs/LENDING_SETUP.md).
- Google Drive, OneDrive and Dropbox file browsing; OPDS 1/2 catalogs, Komga libraries and Audiobookshelf
- Video shelves with offline Kodi/Jellyfin NFO/poster sidecars, opt-in Trakt metadata/cast/artwork/trailer matching, and OpenSubtitles lookup
- EPUB reading with contents, search, highlights, notes, resume and authored media-overlay read-along; PDF search, outlines, notes and pinch/pan
- Local CBZ/CBR/CB7 and Komga comics with one/two-page spreads, LTR/RTL direction, wide-page splitting, continuous scrolling, thumbnails and zoom
- Reader font, spacing, margins, columns, colour and scrolling preferences; platform text-to-speech where available
- Multipart audiobooks with reviewed file ordering, chapters, bookmarks, speed, sleep timer, background controls and resume
- Optional encrypted reading/listening progress and annotation sync through supported cloud storage; concurrent positions remain an explicit choice
- Hardcover shelf import, exact-edition matching and preview/undo for shelf and reading-progress updates
- Public catalog browsing through Open Library and Google Books, plus edition-aware official bookstore and comic-storefront handoffs
- See [Files, books and listening](../docs/FILES_AND_BOOKS.md). Document reading is unavailable on TV; Linux EPUB and comic archives (CBZ/CBR/CB7) open in the system browser.

### Cloud & add-on streaming

- Profile-scoped Real-Debrid, AllDebrid, Premiumize and TorBox connections, cloud-file browsing and indexed Search/Home entries
- Stremio account linking with an add-on import preview, manual HTTPS add-ons, Explore catalogs, episode browsing and stream selection
- Shared video player, previous/next queues, subtitles, resume and renewable links for supported cloud/add-on streams
- Exact-identity cloud/server library-card merging and server-copy choices; unmatched streams retain source-local progress
- Durable preparation jobs with cancellation, retry and recovery; eligible files use the existing Downloads queue
- Optional native libtorrent peer-to-peer streaming requires a compatible packaged runtime
- See the [remote-streaming guide](../docs/plezyng/remote-streams/README.md). Live-provider and packaged-device qualification remain open; matched external streams now report active sessions through their owning server, with live server acceptance pending.

### <img src="../assets/readme_icons/playback.svg" height="20" alt="" align="center" /> Playback

- Wide codec support (HEVC, AV1, VP9, and more)
- HDR and Dolby Vision[^hdr]
- Direct play, or transcode presets from 240p/320 kbps to 1080p/20 Mbps
- Multi-version switching with per-version file details
- Full ASS/SSA subtitles with customizable styling
- Optional TheIntroDB intro timings when Plex, Jellyfin, or Emby has no intro marker; disabled by default
- Online subtitle search and download where supported by the server or configured OpenSubtitles source
- Audio and subtitle track selection with server-provided defaults
- Optional pre-play track selection, remembered per-show audio/subtitle choices, ordered preferred languages and scoped sync offsets
- MPV alternate video-track selection when a source exposes multiple video streams
- Progress sync and resume
- Auto-play next episode with skip intro / skip credits
- Server cinema intros, random local pre-rolls, detail-page theme songs and Home spotlight music where supported
- Frame stepping, swipe seeking, subtitle-delay shortcuts and remembered version choices across episodes
- Optional audio-only continuation when the app backgrounds on Android and iOS
- Chapter navigation with thumbnail scrub previews
- Playback speed from 0.25x to 8x, audio sync offset, sleep timer (fixed durations or end of video)
- Video zoom 50-200% with pinch, presets, and hotkeys
- Audio passthrough[^pass], output channel limit (5.1 or stereo, with center-channel boost), and loudness normalization
- Ten-band device-local equalizer plus MPV stereo widening, room ambience and pitch shift; active filters decode audio and turn passthrough off
- Named device-local playback bookmarks for server media and Open media audio/video, plus temporary MPV A/B segment looping in existing playback controls
- File Info sheet — every version, file, and stream the server reports
- Ambient lighting and GLSL shader presets[^mpv]
- Picture-in-Picture[^pip]
- Refresh-rate matching[^rrm]
- Motion & clarity — motion presets, temporal blending, motion-compensated frame generation, OLED and sports profiles, generated-rate and search controls, desktop player-bar toggle with hold-to-open presets, mobile Video settings access, live A/B comparison, and scoped preferences[^mpv]. See the [Motion & clarity guide](../docs/plezyng/motion-clarity/guide.md).
- External player launch (VLC, MX Player, etc.) with progress sync back[^android]
- **Open media** — session-only HTTP(S) streams, HLS and M3U/PLS playlists (including safe same-folder local entries), profile-local safe favorites, temporary local file and desktop folder queues, desktop same-folder M3U export, direct MPV File Info, and edition/disc-title choices when exposed by the input
- Advanced RTSP/RTMP/RTMPS/UDP/RTP inputs, opt-in unencrypted FTP streams, optical-disc/ISO playback, and Wi-Fi file transfer on supported builds
- MPV picture adjustments and optional 360° flat view; desktop MPV live-stream recording
- Desktop screen/camera recording with optional audio or live preview in the MPV player, plus temporary HLS sharing over a private IPv4 network
- Data-only HTTPS search extensions and the `tools/plezyctl` CLI, with results handed to the existing Open media form
- Desktop local conversion/remux to MP4/MKV, M4A, MP3, FLAC, WAV, Ogg Opus, or WebM when the user-installed FFmpeg has the required encoders and output containers
- Direct HTTP(S) playback uses a session-owned loopback gateway; recognized credential/signature parameters cannot be saved. Platform boundaries and transfer limits are in the [Open media guide](../docs/UNIVERSAL_MEDIA.md).

### Subtitles and local AI

- In-player style preview, size/position/colour controls, primary and secondary subtitles, SDH/CC and generated/translated track labels
- Exact millisecond offsets, separate secondary delay, cue alignment, two-anchor drift calibration, temporary preview and undo on supported MPV text paths
- Local subtitle import, desktop drop and Android share; bounded ZIP, TAR and gzip-TAR archives, including supported paired IDX/SUB files
- Cue copy, previous/next navigation, replay with preroll, and corrected SRT/WebVTT/simple ASS export where supported
- Local WAV-based speech recognition and translation, same- and cross-language timing synchronization, and automatic drift/cut repair
- Editable bilingual review, terminology/glossary warnings, provenance, device-local revision history, restore/undo, SRT/versioned JSON export and supported server attachment
- Captured-transcript search, cue seeking and optional hide-future-dialogue filtering on the Android ExoPlayer path
- Live captions/capture and model acceleration are capability-gated. MPV paths need matching native capture extensions; webOS requires supplied audio. Hardware placement, sustained performance and device behavior remain unqualified. See the [subtitle implementation](../docs/plezyng/subtitles/PLAN.md) and [qualification matrix](../docs/plezyng/subtitles/QUALIFICATION.md).

### <img src="../assets/readme_icons/music.svg" height="20" alt="" align="center" /> Music

- Music libraries — artist, album, and track browsing with square artwork
- [Play on another Pleazyng device](../docs/plezyng/music/PLAY_ON.md) — paired handoff, live queue controls, return-to-device and optional encrypted cross-network relay
- Album and artist screens with play, shuffle, and Instant Mix
- Gapless playback with a full play queue — reorder, remove, play next, add to queue
- Now Playing with synced lyrics[^lyrics], persistent mini-player, and sleep timer
- Accessible visualizer that follows Plex analysis or optional live audio stats on compatible MPV builds
- Background playback with lock-screen, media-key, and notification controls[^bgaudio]
- Paired music transfer to compatible Pleazyng sessions, with a [managed Linux ARM64 / Raspberry Pi endpoint](../scripts/music_endpoint/README.md)
- Offline playback of downloaded albums and tracks
- Streaming quality presets — Original, 320, 192, or 128 kbps
- OpenSubsonic/Subsonic artist, album, track and recent-album browsing, search and shared-player playback; progress is profile-local, with optional WebDAV state sync
- Visualizer preset library with offline starter pack, local preset/texture-pack imports, search, favorites, playlists, shuffle, lock and fullscreen controls. Native projectM/MilkRust rendering is experimental and needs matching engine/PCM dependencies; see the [visualizer guide](../docs/plezyng/visualizations/USER_GUIDE.md).

### Podcasts

- Dedicated Podcasts hub for subscriptions, latest episodes, search, listening status, ordering and verified-offline filters
- Apple Podcasts directory discovery without an account, optional Podcast Index search/trending with personal credentials, and direct public/private RSS or Atom feeds
- OPML subscription import/export with explicit confirmation before exporting private feed links
- Audio/video enclosures, show notes, publication/season/episode metadata, Podlove and Podcasting 2.0 chapters
- Audiobookshelf podcast shows and episode-specific playback/progress; shared-player resume, speed, sleep timer, bookmarks and manual offline downloads
- Per-show automatic downloads and retention, archive pagination, transcript search/seek and opt-in gpodder synchronization are implemented in source. See the [podcast implementation and limits](../docs/plezyng/podcasts/IMPLEMENTATION.md) for protocol and device qualification limits
- Dedicated karaoke host/songbook, singer rotation, open rendition packages, timed lyrics/CD+G, practice and optional microphone/private-take workflows are integrated in source. Venue controls include a one-touch emergency pause that stops local and paired-phone app capture while preserving the session and queue. OS/MDM kiosk hardening, room reservations, licensed catalogs, hosted sharing and native microphone monitoring remain open; see the [karaoke ledger](../docs/plezyng/karaoke/PLAN.md)

### <img src="../assets/readme_icons/live-tv.svg" height="20" alt="" align="center" /> Live TV & DVR

- Live TV channel browsing, tuning, and favorites
- EPG guide with What's On and per-show schedules
- DVR recording rules, scheduled recordings, and a rememberable recording target library[^plex]
- Multi-server Live TV support where available
- Plex timeshift timeline; Jellyfin/Emby DVR-window seeking depends on server API support
- Profile-owned IPTV setup for M3U/XMLTV, Xtream, Tunerr, Dispatcharr and optional Stalker/Ministra portals, plus supported VOD, local timeshift and recording paths. Provider credentials, backend behavior and device acceptance remain separate requirements; see the [IPTV plan and delivery tracker](../docs/plezyng/iptv/PLAN.md).

### <img src="../assets/readme_icons/downloads.svg" height="20" alt="" align="center" /> Downloads & Offline

- Download movies, shows, and music for offline playback[^dl]
- Background queue with pause / resume
- Sync rules for automatic downloads, with per-show "Include Specials"
- Per-rule download quality, plus automatic Continue Watching downloads with cleanup when an item leaves the shelf
- Converted video downloads for Plex, Jellyfin, and Emby; progressive server transcodes may restart after an interrupted transfer
- Optional per-item quality prompt, playlist downloads, manual Sync now, custom quantities and random episode selection
- Offline browsing with watch state sync-back on reconnect
- Local profile PIN gates for Settings and download deletion; per-profile Explore visibility
- Storage and per-item size reporting, watched-item cleanup, and review/removal of orphaned tagged files in app-managed folders
- Offline source books, comics, audio and video with complete-file checks; interrupted source playback preserves resume and offers retry

### <img src="../assets/readme_icons/watch-together.svg" height="20" alt="" align="center" /> Watch Together

- Rooms on [Open Watch Party](https://openwatch.party) — share a six-character code; friends join from Plezy or another Open Watch Party app
- Everyone plays their own copy from their own server — Plex, Jellyfin, or Emby — matched by catalogue IDs, with a picker when several copies fit
- Synchronized play / pause / seek, host or shared control, room lock, and host handoff
- Public relays by default, or point Plezy at your own self-hosted relay
- Recent rooms, reconnect/readiness states, media-mismatch handling, per-user offsets and supported online-backed downloads

### Games & home streaming

- Optional profile-scoped Games library with paired computers, favorites, recent games, LAN discovery, manual addresses and explicit Wake-on-LAN
- Embedded Android Moonlight/GameStream engine for compatible hosts, with PIN pairing, certificate trust, host application lists and touch/controller input
- Experimental Steam receivers in Android, Linux, Windows and Apple source, with secure pairing, H.264/HEVC/HDR paths, surround preferences, controller feedback, editable touch layouts, explicit microphone sharing and connection diagnostics. Internet relay and Cloud/Family actions require their configured services and live acceptance checks
- RomM catalog, exact-copy selection, in-app browser/stream/native play routes, offline files and durable save synchronization are integrated in source; native cores and signing remain platform build inputs. See the [RomM integration](../docs/games/ROMM_INTEGRATION.md)
- Supported Steam quality/audio preferences, reconnect controls, account-linked reference catalogs and host-bound game activity
- Separately permissioned Companion Remote game-session and host actions
- See the [Games architecture](../docs/games/ARCHITECTURE.md) and [validation record](../docs/games/VALIDATION.md). HDR presentation and paired internet traversal are implemented in source; native build coverage and real host/controller/device/network qualification vary by platform.

### Experimental playback and workspace

- **Neural motion processing:** opt-in desktop PME, Android LiteRT/QNN and Apple paths; bundled Windows/Linux ONNX and default Android LiteRT models, with checksum-verified on-demand model installs for intentionally smaller Android packages and compatible provider contexts, live Performance/Balanced/Quality switching where supported, capability diagnostics and smoothing/normal-playback fallbacks. Real-time device and presentation qualification remains separate; see [motion processing](../docs/plezyng/motion-processing.md).
- **Dolby Vision FEL:** platform-specific routes on Linux, Android, Windows, Apple and webOS, with compatible base-layer/server HDR routes on Tizen. Server fallback verifies HDR first and keeps SDR as the final tier. Implemented paths ship in normal compatible builds and are requested automatically by default, with a persisted Off override. Platform/display qualification remains separate; see [Dolby Vision experiments](#dolby-vision-experiments).
- **Multiview:** app-owned floating/side-by-side media workspace with session tray, move/resize/return controls, separate audio/input ownership and capability-gated video, reading, music and Steam surfaces. The workspace reserves two native video slots and implements detached desktop video windows; concurrent decoding, native composition and platform/device acceptance remain unverified. See the [workspace delivery record](../docs/plezyng/multiview/DELIVERY.md).
- Native preset visualization has its own [runtime requirements](../docs/plezyng/visualizations/USER_GUIDE.md); provider-gated lending, Watchmode availability and the Apple Music subscription retain their separate activation requirements. The optional full Discord client remains a deferred design.

### <img src="../assets/readme_icons/integrations.svg" height="20" alt="" align="center" /> Integrations

- Discord Rich Presence[^desktop]
- Trakt, MyAnimeList, AniList, and Simkl — ratings, watched sync, and real-time scrobbling[^rt]
- Scores from connected trackers on detail pages — Trakt, Simkl, MyAnimeList, and AniList, plus Rotten Tomatoes, Metacritic, Letterboxd, IMDb, and TMDB through MDBList
- Plezy Remote — control desktop and TV from mobile
- **Play on** in the video player moves the current movie or episode to a Google Cast receiver from Android/iOS. The phone keeps play, pause, seek and stop controls. The receiving device can control the same session.
- Previewed Trakt movie-history CSV export for manual Letterboxd import, including rewatches
- Official storefront/rental handoffs, commercially gated Watchmode availability, and native iOS Apple Music playback with an app-owned queue and shared playback controls; see the [integration status and activation gates](../docs/plezyng/service-integrations/README.md)
- Watch Next row and tvOS Top Shelf[^shelf]
- Android automation links for media launch, active-video controls, and profile selection
- [`pleazyng://` links](download-and-setup.md#pleazyng-links) to open a profile, play a title, or tune a channel from Home Assistant, launchers, or an NFC tag; any movie, show, or episode menu shows its link[^links]

### <img src="../assets/readme_icons/customization.svg" height="20" alt="" align="center" /> Platform & Customization

- Desktop, mobile, and TV — full D-pad, keyboard, and gamepad support
- Multiple servers at once — Plex, Jellyfin, and Emby side by side
- Profiles with per-profile downloads, watch state, and settings; Plex Home switching with PIN
- Jellyfin and Emby local-server discovery and multiple URLs per server; Quick Connect sign-in[^jf]
- TV layout options — corner spotlight backdrop, full-card artwork, and Force TV mode on desktop
- Customizable keyboard shortcuts[^desktop]
- Metadata and artwork editing
- Settings import/export
- Optional HTTPS WebDAV backup/restore of portable settings; credentials and media are excluded
- Preferred server per profile, direct Plex-server sign-in, and connector hub for servers, file sources and in-app services
- Foreground new-episode polling alerts and an idle artwork screensaver from selected libraries
- Shared accessibility preferences, scalable layouts, reduced motion, screen-reader labels and RTL/input navigation
- Household readiness checks, diagnostic log export and QR support flow with a reviewable issue draft and optional redacted logs
- Localized across 37 locale choices
- Experimental LG webOS and Samsung Tizen ports, with separate firmware/device qualification limits in the [download table](download-and-setup.md#download)

[^jf]: Jellyfin only.
[^mb]: Jellyfin and Emby only.
[^plex]: Plex only.
[^connect]: Requires connecting the service under Settings > Services.
[^hdr]: In-app HDR toggle on Windows, macOS, iOS, tvOS, and Linux — Linux needs a colour-managed Wayland compositor. Dolby Vision on Android, macOS, and Apple TV.
[^pass]: Desktop, Android TV, and Apple TV.
[^mpv]: Requires MPV; Android defaults to mpv, with ExoPlayer available as an opt-in alternative. Apple GLSL presets and ambient lighting use the AVFoundation shader stage, which skips Dolby Vision and composited picture-in-picture frames. See [playback compositor behavior](../docs/plezyng/playback-compositor.md).
[^pip]: Android, iOS, and macOS — not on Android TV or Apple TV.
[^rrm]: Windows, Android, tvOS, and fullscreen macOS playback where supported by the active display.
[^android]: Progress sync on Android.
[^lyrics]: Where your server provides lyrics.
[^bgaudio]: tvOS pauses music when the app is backgrounded.
[^dl]: Not available on tvOS.
[^desktop]: Desktop only.
[^rt]: Real-time scrobbling on Trakt and Simkl; MyAnimeList and AniList update on completion.
[^shelf]: Android TV / Fire TV and tvOS.
[^links]: Android, iOS, macOS, and tvOS.

## Dolby Vision experiments

Pleazyng has platform-specific Dolby Vision paths and one shared compatibility
order. Linux, Android and Windows package a Profile 7 FEL-capable MPV engine;
macOS, iOS and tvOS include the dual-layer runtime; webOS tries LG's native NDL
video plane; and Samsung Tizen uses a known compatible base layer when its
decoder allows it. After an eligible Dolby Vision video-route failure, online
compatibility playback requests a verified HDR rendition first and uses SDR
only when HDR is unavailable or fails validation. These implemented paths ship
in normal compatible builds, with automatic routing enabled by default under
**Settings → Playback** and an explicit Off override. The platform table below
records each route and its limits.

The locked Linux engine automatically pairs P7 layers and has rendered
synthetic FEL residual pixels through embedded libmpv without server conversion.
An experimental Android AAR passes a synthetic FEL-on versus explicit
EL-dropped pixel comparison through mpv's real `gpu-next` Surface output on an
API 36 x86_64 emulator. Compatible P8.1/8.2/8.4 base layers also stay local on
HEVC-capable players; P8.1 RPU effects are confirmed on synthetic output. Live
Pleazyng Wayland playback, independent reference-pixel accuracy and physical
Dolby Vision output still need qualification. P7→P8.1 compatibility discards
EL and is labelled separately. See the [buildout, setup and Luna handoff](../docs/maintainers/dv-platform-buildout.md)
and [Linux engine evidence](../docs/maintainers/dv-engine-luna-handoff.md).

Linux Dolby Vision playback and automatic fallback stay inside Pleazyng's
embedded player. The Standard Dolby Vision path can present a TV-led
carrier through a supported HDMI DRM lease. The decoded-frame fix and CM 4.0
extensions need refreshed x86-64 and ARM64 engine archives. Physical HDMI
output remains unqualified. See [Linux playback and HDMI status](../docs/maintainers/linux-native-dolby-vision.md).

[All guides](README.md) · [Back to Pleazyng](../README.md)
