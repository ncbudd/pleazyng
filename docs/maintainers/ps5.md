# Pleazyng on PS5

Choose **PS5 homebrew** to launch directly on the console. Choose **PS5 Linux** if you already use Linux on the console and want Pleazyng's full Flutter interface, desktop plug-ins and processing tools. Neither route requires a separate Pleazyng server.

## Native homebrew

This experimental build targets PS5 and PS5 Pro consoles already set up to launch homebrew app modules. Build and archive checks run on Linux. Device qualification is outstanding.

**Install only the Pleazyng packages marked `PPSA98637`.** Discard earlier test downloads marked `PPSA99736`, which [another project reserved](https://prosperostore.net/app/PPSA99736/). Never overwrite a different application on your console. Renaming an old package leaves the wrong ID inside.

Before compiling, `ps5/check_title.py` compares the fixed ID against the [homebrew catalog](https://github.com/darkxex/ps5-homebrew-catalog/tree/main/apps), including reservations and shared IDs, and a [retail index](https://github.com/Ephellon/game-store-catalog/tree/main/ps5). The build stops on conflicts or incomplete results. Public indexes cannot cover private installs or guarantee a permanent allocation. A [community reservation](https://github.com/darkxex/ps5-homebrew-catalog/blob/main/docs/submitting.md#reserving-a-title-id) is a separate public submission. Until confirmed, an ownerless reservation is treated as a collision.

Get the **ps5-native** artifact from a successful [PS5 workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/build-ps5.yml) or use the [release files](https://github.com/snapetech-org/pleazyng/releases) for a version that includes PS5. The workflow artifact is an outer ZIP. Extract it first. Match the selected file's SHA-256 to the provenance record and, for a published version, the signed release checksum manifest.

| File | Use |
| --- | --- |
| `pleazyng-ps5-PPSA98637.ffpfsc` | For an image-capable launcher. Use the installed name `PPSA98637.ffpfsc` in the launcher's homebrew folder. |
| `pleazyng-ps5-PPSA98637.zip` | For a folder launcher. Extract the included `PPSA98637` directory alongside other homebrew titles. Keep the entire folder together, including `eboot.bin`, `moonlight.bin`, `steam.bin`, `sce_module`, `sce_sys` and `assets`. |
| `pleazyng-ps5-provenance.json` | Version, Pleazyng commit, pinned components, file hashes and build qualification. |
| `pleazyng-ps5-source.tar.gz` | Modified player, streaming client and UI sources, FFmpeg archive, notices, configuration and build instructions. You can skip this download when installing. |

Install **one** of the two formats. The game-category tile is called Pleazyng. Folder installations update by replacing the app folder when the player is closed. An image installation with the canonical name in a supported launcher directory can check GitHub for newer published Pleazyng releases. Review and accept the update before replacement. A workflow artifact alone is invisible to that updater.

Settings and server sessions live under `/data/pleazyng` when persistent storage is available. They are separate from EVO Player. Protect this directory as account data. Sign out before sharing the console. A temporary storage fallback can lose settings after exit.

The phone diagnostics page keeps playback details local. Opening a GitHub draft includes the selected category, app version and the text you entered. Issues are public. Review downloaded reports for server addresses, file names and other private information before attaching them.

### First play

1. Select **Continue watching** to open Home or **Media servers** to open the source picker. Select Plex, Jellyfin or Emby. Complete the service's pairing or sign-in flow. The **Live TV** and **Xtream** tiles open their own setup screens.
2. Press **Square** on Home to reopen the Pleazyng menu. Press **Triangle** on Home to switch between the server shortcuts and the library, including file browsing, saved items and settings. **All Sources** opens the complete provider picker.
3. Use the D-pad to move, Cross to select and Circle to go back. Play a title, select a subtitle or audio track and stop. Choose the title on Home to resume. Options on a recent item removes it from the local list.

The native client uses the EVO media engine, its FFmpeg fallback and native controller interface. The console and connected display determine the actual decoder, audio route and HDR output. A tone-mapped Dolby Vision stream does not prove native Dolby Vision output or Profile 7 FEL playback.

### Controller guide

| Menu item | How to use it |
| --- | --- |
| Multiview | Choose two to four direct video URLs or recent direct streams and files. Select **Watch together**. Left and Right switch the highlighted pane and its sound. Cross opens that source through the main player. Circle closes the grid. |
| Game streaming | Select Moonlight or Steam Remote Play, confirm the switch, then pair with your host in the client. Relaunch Pleazyng to return. |
| Seerr | Enter the HTTPS base address, including any subpath, and your server API key. Use Trending or Search. Select a title, then confirm the movie or all seasons. Requests lists recent status changes. |
| Podcasts | Subscribe to a public HTTPS RSS or Atom feed without query parameters. Reopen it to refresh episodes. Remove a subscription through **Manage feeds**. |
| Music and Audiobooks | Open the matching console folder or a USB drive, then choose an audio file. Recent playback supplies the resume position. |
| Books, Comics and Magazines | Open EPUB, TXT or CBZ from the matching console folder or USB. Left and Right page through a book, Up and Down scroll text, L1 and R1 change chapters or comic pages and Triangle changes text size. Circle saves your position. |
| Pleazyng account | Select the original store, then enter your existing account handle and password. Check lifetime access or sign out. Purchases and account recovery remain in the store clients. |
| Settings | Open the player's video, display, track, subtitle and audio options. Verify upscaling and motion smoothing on the intended console and display. |

The console folders are `Music`, `Audiobooks`, `Books`, `Comics` and `Magazines` under the currently displayed storage root. Open a shelf once to create its local folder. The reader uses the EPUB spine for text, sorts CBZ pages numerically and reads JPEG, PNG and BMP images. It skips encrypted entries. Use the full Linux edition for PDF, CBR, CB7 and provider-backed reading.

Multiview uses software decoding, one decoder thread per pane, up to 1920 × 1088 input per feed and 480 × 270 previews. It mixes one selected stereo source at 48 kHz. Use direct playback addresses. Provider links requiring a new login or additional headers cannot be resolved in a preview. The main player retains its own decode and display path. Four simultaneous streams and audio sync need console measurements.

The Pleazyng session and Seerr key are held in memory. A game client switch drops them. Use **Sign out** before switching to revoke a Pleazyng session on the server. Authenticated requests require a trusted certificate and refuse redirects. The library file stores the Seerr address, public subscriptions, file paths and reader positions. Existing player history may contain playback links. Use public addresses for subscriptions and direct streams.

### Native and Linux scope

Native uses a controller menu on the EVO engine. The Linux edition runs the Flutter interface, libmpv, the desktop media processing tools and existing library integrations. The native controls cover a subset of the desktop workflows. In particular, native reading is local, account access is for sign-in and entitlement checks, and game clients run in separate processes. Native Profile 7 FEL processing, desktop neural tools and feature parity with Flutter have not been verified.

## PS5 Linux

For pre-release testing, [the Linux validation workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/ps5-linux.yml) builds the portable x64 client and runs the layout checks in separate desktop and console sessions. Extract the outer `ps5-linux` workflow ZIP and check the tarball against `SHA256SUMS.txt`. The console archive excludes the Intel GPU and NPU plugins and NVIDIA-specific GStreamer components. CPU inference, WebGPU, software video and the full Linux media tools stay available. Packaging compares every retained file with the desktop build and preserves shared libraries as hard links. The regular desktop x64 tarball stays unchanged.

Extract `pleazyng-ps5-linux-x64.tar.xz`. Start `./pleazyng-ps5.sh` in that folder from your graphical Linux session. It selects the TV home layout and fullscreen for that launch while retaining Linux rendering and gamepad handling. The normal `./pleazyng.sh` entry point keeps the user's desktop preferences. No additional runtime download is required. This tarball runs inside Linux, outside the PS5 home screen.

## Building and verification

Use Linux x86-64 with Docker, Git, Python 3.11 or newer, Node.js 20 or newer, g++, curl, ImageMagick, pkg-config, FFmpeg and development headers for zlib, libxml2, libavcodec, libavformat, libavutil, libswresample and libswscale. Use a clean checkout. Run from the repository root.

```sh
bash ps5/test.sh
version=$(python3 scripts/pubspec_version.py pubspec.yaml)
bash ps5/build.sh "${version%%+*}" "$PWD/ps5/build"
python3 ps5/release.py verify ps5/build "${version%%+*}" "$(git rev-parse HEAD)"
```

The standalone workflow runs for native source changes on main and supports manual dispatch. It builds with read-only repository permission. The full release workflow uses the validated product commit and version. It downloads this run's packages, rechecks the build record and required content, attests each output and includes the files in the global checksum and size manifests. A failed or absent native build blocks fresh publication. Apple-only append operations leave an existing published release intact.

The source distribution includes the prepared player tree. From the extracted source root, run `python3 -B pleazyng/ps5/streaming.py player` to stage the exact client releases. Use the prepared player's Dockerfile and the same FFmpeg and app-module commands as `pleazyng/ps5/build.sh` on a Linux host matching the container's user ID. Network access is needed for pinned dependencies. The source archives for both streaming clients are in `streaming/`. The player tree is already patched. Reapplying the patch is unnecessary.

### Console acceptance

Record the package SHA-256, console model, firmware, launcher, display and receiver for every run. An outstanding row stays unverified.

| Check | Pass condition |
| --- | --- |
| Base and Pro | Tile launches, focus moves correctly, exit and relaunch succeed. |
| Persistence | Sign in, relaunch, disconnect and sign out. Separate app data and existing EVO installs stay intact. |
| Library | Each shortcut opens the correct setup or server. Triangle switches both ways. Resume, removal, next episode and server progress agree. |
| Streams | Validate 1080p AVC, 4K HEVC Main 10, HDR10, unsupported codec fallback, seek, A/V sync, subtitles and track changes. Record the actual output. |
| TV and network | Test M3U, Xtream, guide loading, channel changes, dropped connections, local storage and network shares. |
| Multiview | Switch between independent feeds with distinguishable sound, close during connection, reopen and promote a pane to fullscreen. Check audio sync and memory. |
| Game streaming | Test each client from both ZIP and image installations. Pair, stream video and audio, use the controller, quit and relaunch Pleazyng. Confirm the single title and its data remain intact. |
| Books and audio | Navigate a multi-chapter EPUB, large CBZ and TXT book, save on exit, relaunch, resume an M4B and play a podcast episode. |
| Account and Seerr | Verify keyboard privacy, sign-in, access status and sign-out. Cancel and then confirm one test request. Confirm bad credentials and redirects are refused. |
| Updates | Check cancelled and damaged downloads preserve the old image. Confirm a valid update retains settings. |
| Linux | Test TV focus and fullscreen, controller mapping, HDMI audio and actual libmpv hardware decoding. Confirm a later desktop launch retains existing preferences. |

## Upstream sources

- [@enigmaticrex](https://github.com/enigmaticrex) authored the upstream [EVO Player v0.14.5 release commit](https://github.com/sainsaji/EVO-PLAYER-PS5/commit/3d7804bf9cd7b08857f9b75057950193ef70df48) in [@sainsaji's project](https://github.com/sainsaji/EVO-PLAYER-PS5). Pleazyng independently adapted its PS5 media-client baseline. EVO Player identifies [ProsperoPlayer by @KINGDKAK](https://github.com/KINGDKAK/ProsperoPlayer) as its upstream basis; Pleazyng does not claim a separate direct import.
- [@enigmaticrex](https://github.com/enigmaticrex) authored the pinned [PS5 Homebrew UI revision](https://github.com/sainsaji/ps5-homebrew-ui/commit/47f4b9868c33264716b2e92922b0d2c9d0f2ab0f). Pleazyng independently integrated its reusable components and retains the original notices in [`ps5/NOTICE`](../../ps5/NOTICE).
- [@BlackBearRevived](https://github.com/BlackBearRevived) authored the pinned [ProsperoLight 1.000.380 release](https://github.com/BlackBearRevived/ProsperoLight/commit/2264c2279f58a78533b785382e526e35c774e01f). Pleazyng independently packages its Moonlight client as a separate process; it is not embedded in native PS5 multiview.
- [@jmelovich](https://github.com/jmelovich) authored the pinned [Steam Link PS5 v1.2.0 release](https://github.com/jmelovich/Steam-Link-PS5/commit/731424c62377493dfa7fed24c94b69d3247a05fb). Pleazyng independently packages it as a separate process and retains its corresponding source and license.

The source lock, patches and package notices are recorded in [`ps5/lock.json`](../../ps5/lock.json), [`ps5/player.patch`](../../ps5/player.patch) and [`ps5/NOTICE`](../../ps5/NOTICE). Both game clients use the player's runtime. Their source archives, license and third-party notices are in the PS5 source package. Their runtime compatibility and launch behavior still require console testing. See [`UPSTREAM_ATTRIBUTION.md`](../../UPSTREAM_ATTRIBUTION.md) for the reviewed records. No direct contribution to or endorsement of Pleazyng is implied.
