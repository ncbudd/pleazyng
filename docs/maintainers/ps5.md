# Pleazyng on PS5

Choose **PS5 homebrew** to launch directly on the console. Choose **PS5 Linux** if you already use Linux on the console and want Pleazyng's full Flutter interface, Linux plug-ins and account support. Neither route requires a separate Pleazyng server.

## Native homebrew

This experimental build targets PS5 and PS5 Pro consoles already set up to launch homebrew app modules. Build and archive checks run on Linux. Device qualification is outstanding.

**Install only the Pleazyng packages marked `PPSA98637`.** Discard earlier test downloads marked `PPSA99736`, which [another project reserved](https://prosperostore.net/app/PPSA99736/). Never overwrite a different application on your console. Renaming an old package leaves the wrong ID inside.

Before compiling, `ps5/check_title.py` compares the fixed ID against the [homebrew catalog](https://github.com/darkxex/ps5-homebrew-catalog/tree/main/apps), including reservations and shared IDs, and a [retail index](https://github.com/Ephellon/game-store-catalog/tree/main/ps5). The build stops on conflicts or incomplete results. Public indexes cannot cover private installs or guarantee a permanent allocation. A [community reservation](https://github.com/darkxex/ps5-homebrew-catalog/blob/main/docs/submitting.md#reserving-a-title-id) is a separate public submission. Until confirmed, an ownerless reservation is treated as a collision.

Get the **ps5-native** artifact from a successful [PS5 workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/build-ps5.yml) or use the [release files](https://github.com/snapetech-org/pleazyng/releases) for a version that includes PS5. The workflow artifact is an outer ZIP. Extract it first. Match the selected file's SHA-256 to the provenance record and, for a published version, the signed release checksum manifest.

| File | Use |
| --- | --- |
| `pleazyng-ps5-PPSA98637.ffpfsc` | For an image-capable launcher. Use the installed name `PPSA98637.ffpfsc` in the launcher's homebrew folder. |
| `pleazyng-ps5-PPSA98637.zip` | For a folder launcher. Extract the included `PPSA98637` directory alongside other homebrew titles. Keep `eboot.bin`, `sce_module`, `sce_sys` and `assets` together. |
| `pleazyng-ps5-provenance.json` | Version, Pleazyng commit, pinned components, file hashes and build qualification. |
| `pleazyng-ps5-source.tar.gz` | Modified player sources, UI sources, FFmpeg archive, notices, configuration and build instructions. |

Install **one** of the two formats. The game-category tile is called Pleazyng. Folder installations update by replacing the app folder when the player is closed. An image installation with the canonical name in a supported launcher directory can check GitHub for newer published Pleazyng releases. Review and accept the update before replacement. A workflow artifact alone is invisible to that updater.

Settings and server sessions live under `/data/pleazyng` when persistent storage is available. They are separate from EVO Player. Protect this directory as account data. Sign out before sharing the console. A temporary storage fallback can lose settings after exit.

The phone diagnostics page keeps playback details local. Opening a GitHub draft includes the selected category, app version and the text you entered. Issues are public. Review downloaded reports for server addresses, file names and other private information before attaching them.

### First play

1. Select Plex, Jellyfin or Emby from Home. Complete the service's pairing or sign-in flow. The **Live TV** and **Xtream** tiles open their own setup screens.
2. Press **Triangle** on Home to switch between the server shortcuts and the library, including file browsing, saved items and settings. **All Sources** opens the complete provider picker.
3. Use the D-pad to move, Cross to select and Circle to go back. Play a title, select a subtitle or audio track and stop. Choose the title on Home to resume. Options on a recent item removes it from the local list.

The native client uses the EVO media engine, its FFmpeg fallback and native controller interface. The console and connected display determine the actual decoder, audio route and HDR output. A tone-mapped Dolby Vision stream does not prove native Dolby Vision output or Profile 7 FEL playback.

### Feature boundaries

| Area | Native PS5 | PS5 Linux |
| --- | --- | --- |
| Films and TV | Plex, Jellyfin, Emby, recent items, subtitles, audio tracks, network and local files | Existing Pleazyng players and server integrations |
| Live TV | M3U and Xtream provider flows | Existing Linux Live TV features |
| Books, dedicated music and podcast libraries, Seerr, account entitlements, Moonlight and multiview | No Flutter feature parity claim. These workflows use the Linux edition. | Full Linux client, subject to provider and device support |
| Settings and sign-in | Own data directory and provider sessions | Ordinary Linux profile and credentials |

## PS5 Linux

For pre-release testing, [the Linux validation workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/ps5-linux.yml) builds the portable x64 client and runs the layout checks in separate desktop and console sessions. Extract the outer `ps5-linux` workflow ZIP and check the tarball against `SHA256SUMS.txt`. The console archive excludes the Intel GPU and NPU plugins and NVIDIA-specific GStreamer components. CPU inference, WebGPU, software video and the full Linux media tools stay available. Packaging compares every retained file with the desktop build.

Extract `pleazyng-ps5-linux-x64.tar.xz`. Start `./pleazyng-ps5.sh` in that folder from your graphical Linux session. It selects the TV home layout and fullscreen for that launch while retaining Linux rendering and gamepad handling. The normal `./pleazyng.sh` entry point keeps the user's desktop preferences. No additional runtime download is required. This tarball runs inside Linux, outside the PS5 home screen.

## Building and verification

Use Linux x86-64 with Docker, Git, Python 3.11 or newer, Node.js 20 or newer, g++, curl and ImageMagick. Use a clean checkout. Run from the repository root.

```sh
bash ps5/test.sh
version=$(python3 scripts/pubspec_version.py pubspec.yaml)
bash ps5/build.sh "${version%%+*}" "$PWD/ps5/build"
python3 ps5/release.py verify ps5/build "${version%%+*}" "$(git rev-parse HEAD)"
```

The standalone workflow runs for native source changes on main and supports manual dispatch. It builds with read-only repository permission. The full release workflow uses the validated product commit and version. It downloads this run's packages, rechecks the build record and required content, attests each output and includes the files in the global checksum and size manifests. A failed or absent native build blocks fresh publication. Apple-only append operations leave an existing published release intact.

The source distribution includes the prepared player tree. To rebuild directly in that tree on a Linux host matching the container's default user ID, use its Dockerfile and the same FFmpeg and app-module commands as `pleazyng/ps5/build.sh`. Network access is needed for the pinned toolchain dependencies. The player tree is already patched. Reapplying the patch is unnecessary.

### Console acceptance

Record the package SHA-256, console model, firmware, launcher, display and receiver for every run. An outstanding row stays unverified.

| Check | Pass condition |
| --- | --- |
| Base and Pro | Tile launches, focus moves correctly, exit and relaunch succeed. |
| Persistence | Sign in, relaunch, disconnect and sign out. Separate app data and existing EVO installs stay intact. |
| Library | Each shortcut opens the correct setup or server. Triangle switches both ways. Resume, removal, next episode and server progress agree. |
| Streams | Validate 1080p AVC, 4K HEVC Main 10, HDR10, unsupported codec fallback, seek, A/V sync, subtitles and track changes. Record the actual output. |
| TV and network | Test M3U, Xtream, guide loading, channel changes, dropped connections, local storage and network shares. |
| Updates | Check cancelled and damaged downloads preserve the old image. Confirm a valid update retains settings. |
| Linux | Test TV focus and fullscreen, controller mapping, HDMI audio and actual libmpv hardware decoding. Confirm a later desktop launch retains existing preferences. |

## Source and credits

Pleazyng's native PS5 edition adapts [EVO Player v0.14.5 by sainsaji and contributors](https://github.com/sainsaji/EVO-PLAYER-PS5/tree/3d7804bf9cd7b08857f9b75057950193ef70df48), based on [ProsperoPlayer by KINGDKAK](https://github.com/KINGDKAK/ProsperoPlayer). [PS5 Homebrew UI](https://github.com/sainsaji/ps5-homebrew-ui/tree/47f4b9868c33264716b2e92922b0d2c9d0f2ab0f) provides UI components. See [the lock file](../../ps5/lock.json), [changes](../../ps5/player.patch) and [notice](../../ps5/NOTICE). This is an independent GPL-3.0-or-later homebrew project.
