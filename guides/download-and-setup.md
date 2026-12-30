[Pleazyng](../README.md) / [Guides](README.md) / Download and setup

# Download and setup

- [Download](#download)
- [Android closed beta](#android-closed-beta)
- [pleazyng:// links](#pleazyng-links)

Pleazyng started as a downstream fork for feature requests that Plezy upstream had declined, left open, or not yet shipped. The [comparison guide](feature-comparison-and-history.md#feature-comparison) maps those upstream gaps to the corresponding downstream implementation.  Our app has evolved from those roots, to encompass other media domains and integrations.

See [Files, books and listening](../docs/FILES_AND_BOOKS.md) for standard/cloud sources, readers and offline behavior, and [Public-library setup](../docs/LENDING_SETUP.md) for participating-library sign-in, borrowing, catalogue search and library website links.

Features depend on the platform, distribution channel, installed receiver and connected service. The [platform and edition matrix](../docs/product/platform-capabilities.md) records those differences from the same catalog used by **Settings → About → Features on this device**. Apple App Store editions exclude Games, embedded game streaming and local IPTV recording. A purchase unlocks the features included in that edition.

First-run setup offers **Music**, **Podcasts**, **Live TV**, **Games**, and **Files and books** alongside media-server sign-in. Each independent route uses a local profile and opens its setup inside the profile's normal navigation; existing protected profiles still require their normal authorization.

Browse the [documentation index](../docs/README.md) for product guides, feature records, maintainer runbooks, release evidence and historical snapshots.

The [capability and qualification ledger](../docs/maintainers/capability-manifest.json) tracks implementation evidence, release status, platform limits and remaining gates. Code being present does not imply device qualification or a published download.

The [December stabilization record](../docs/maintainers/stabilization-2026-12-10.md) maps the integration corrections to their tests and remaining release, provider and hardware requirements.

The [debrid, Stremio and remote-streaming guide](../docs/plezyng/remote-streams/README.md) describes the implemented providers, shared playback and queue flows, architecture, native P2P status, and remaining validation limits.

## Download

[Pleazyng 3.0.61 is published](https://github.com/snapetech-org/pleazyng/releases/tag/v3.0.61) with Android, Fire TV, Linux x64/ARM64, Windows x64/ARM64, universal macOS, iOS, tvOS, Tizen and webOS packages. See the [recorded GitHub publication evidence](../docs/maintainers/releases/v3.0.61.json) and [all releases](https://github.com/snapetech-org/pleazyng/releases).

| Platform | Download |
| --- | --- |
| Desktop and mobile | [Release files for Android, Fire TV, Linux, Windows, macOS, iOS and tvOS](https://github.com/snapetech-org/pleazyng/releases/tag/v3.0.61) |
| webOS TV | [Experimental ARMv7 IPK](https://github.com/snapetech-org/pleazyng/releases/tag/v3.0.61); model/firmware and media playback qualification remain separate from publication. See the [compatibility matrix and port status](../docs/maintainers/webos-tv.md). |
| Samsung Tizen TV | [Experimental ARM tester handoff](https://github.com/snapetech-org/pleazyng/releases/tag/v3.0.61); TV qualification and Tizen 10 remain pending. See the [build guide and rollout plan](../docs/maintainers/tizen-tv.md). |

### Switch 2 and Xbox Series S/X

Experimental media players are available from the [Switch 2 builds](https://github.com/snapetech-org/pleazyng/actions/workflows/build-switch2.yml) and [Xbox builds](https://github.com/snapetech-org/pleazyng/actions/workflows/build-xbox.yml). Both connect to Plex, Jellyfin and Emby. Switch 2 uses a native homebrew NRO and includes experimental Profile 7 FEL processing with SDR output. Xbox Series S and X share a Developer Mode x64 bundle with native media playback and HDR10 mode requests. Physical playback and display verification are pending. See [installation, controls and feature limits](../docs/maintainers/console-ports.md).

### PS5 homebrew and PS5 Linux

[PS5 builds](https://github.com/snapetech-org/pleazyng/actions/workflows/build-ps5.yml) include a native image and folder ZIP for PS5 and PS5 Pro. The independent client is based on [EVO Player](https://github.com/sainsaji/EVO-PLAYER-PS5). The controller menu includes library playback, multiview, Seerr, podcasts, music, audiobooks, reading, account sign-in and bundled game streaming clients. For the Flutter interface and desktop processing tools on PS5 Linux, extract `pleazyng-ps5-linux-x64.tar.xz` and run `./pleazyng-ps5.sh`. See [downloads, controller shortcuts and qualification status](../docs/maintainers/ps5.md). The native port is experimental and has not yet been tested on a physical console.

<details>
<summary>Install with a package manager</summary>

### macOS — Homebrew

Install the signed and notarized macOS release from the [Pleazyng Homebrew tap](https://github.com/snapetech-org/homebrew-pleazyng):

```bash
brew tap snapetech-org/pleazyng https://github.com/snapetech-org/homebrew-pleazyng
brew install --cask snapetech-org/pleazyng/snapetech-pleazyng
```

### Linux — Flatpak

Install Flatpak with your distribution's package manager, download the bundle for your architecture above, then run:

```bash
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08
flatpak install --user ./pleazyng-linux-x64.flatpak
flatpak run org.snapetech.pleazyng
```

On arm64, install `pleazyng-linux-arm64.flatpak`.

<details>
<summary>Sandbox, playback, and folder access</summary>

- Not on Flathub — the remote supplies the Freedesktop runtime only.
- Video playback needs a Wayland session; a pure X11 session shows the interface but cannot create the video plane.
- No broad access to your home or host filesystem by default; app data lives in `~/.var/app/org.snapetech.pleazyng/`. Specific runtime paths are available for media artwork and Discord integration. Grant access to additional folders through the desktop file chooser portal, and choose a writable download folder. User overrides can grant additional access.
- Network, display, audio, and device access are enabled. `--device=all` (Flatpak 1.14 compatibility) exposes more than GPUs and controllers; session-bus access stays filtered.

</details>

### Arch Linux — Pacman / AUR

Install [Pleazyng from the AUR](https://aur.archlinux.org/packages/pleazyng-bin) on x86_64 or ARM64:

```bash
git clone https://aur.archlinux.org/pleazyng-bin.git
cd pleazyng-bin
makepkg -si
```

The recipe downloads Pleazyng's own release bundles and verifies their checksums. It is separate from upstream Plezy's Arch package.

### Fedora — DNF / COPR

Install Pleazyng on supported Fedora releases, on x86_64 or ARM64, from the [Pleazyng COPR repository](https://copr.fedorainfracloud.org/coprs/slskdn/pleazyng/):

```bash
sudo dnf copr enable slskdn/pleazyng
sudo dnf install pleazyng
```

RHEL-compatible distributions need separate dependency qualification. The Flatpak bundle above is an alternative where Flatpak is supported.

### Nix

Run Pleazyng using its maintained flake on x86_64 Linux or ARM64 Linux:

```bash
nix run 'github:snapetech-org/pleazyng?dir=linux/packaging#pleazyng'
```

The flake pins nixpkgs and the published Pleazyng release. Native builds pass on both architectures; hardware playback qualification remains separate. The [nixpkgs contribution](https://github.com/NixOS/nixpkgs/pull/585758) is awaiting upstream review.

### aerynOS — Moss

The independent [aerynOS 3.0.33-5 preview](https://github.com/snapetech-org/pleazyng-aerynos/releases/tag/main-240994590dd3-r5) passed native build, Moss upgrade, playback QA and anonymous installation from its live and pinned feeds. Physical HDR/FEL accuracy and official aerynOS repository acceptance remain unqualified. See the [qualification record](../docs/maintainers/aerynos-sync.md) and [Linux channel guide](../docs/maintainers/linux-distribution-channels.md#aerynos). The v3.0.7 playback failure is retained as historical evidence, not the current channel status.

Package publication and store acceptance are separate from the complete GitHub release. See the [channel readiness and qualification steps](../docs/maintainers/linux-distribution-channels.md).

</details>

## Android closed beta

Pleazyng's Google Play closed test is being prepared for `org.snapetech.pleazyng`. Once the test release is activated, invited testers can opt in at [the Pleazyng Google Play test page](https://play.google.com/apps/testing/org.snapetech.pleazyng). The link is inactive until then, and only accounts added to the test can join. For personal developer accounts subject to Google's [production-access testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465), at least 12 testers must stay opted in continuously for 14 days before applying for production access. See the [publishing readiness checklist](../docs/maintainers/publishing-readiness.md) for signing, billing, review and activation gates.

## pleazyng:// links

Pleazyng generates canonical `pleazyng://` links. Use the hosts and parameters below to start Pleazyng from outside the app. Any link may add `profile=<profile>`: a profile id, a Plex Home user UUID, or a display name (ignoring case; it must match one profile). Pleazyng switches to that profile first, and a protected profile still asks for its PIN. A link replaces whatever is playing.

| Link | Does |
|---|---|
| `pleazyng://open` | Opens Pleazyng |
| `pleazyng://play?server=<server>&id=<item>` | Plays one item on one server, any backend |
| `pleazyng://play?type=movie\|show&tmdb=<n>` | Plays a title from whichever server has it. Use `tmdb`, `tvdb`, `imdb=tt<n>`, or `plex=<hash>` (the Plex GUID without `plex://movie/`) |
| `pleazyng://live?channel=<channel>` | Tunes a Live TV channel by key, number, or call sign. Optional `server=<server>` and `start=beginning\|live` |

For a show, `mode=next` (the default) plays the next episode to watch, and `mode=shuffle` plays the show shuffled. The menu of any movie, show, or episode has **Show link**, and each profile's menu in **Switch Profile** has **Show profile link**. Both show the link as text and a QR code.

```sh
# Android / Android TV, over adb (Home Assistant: remote.turn_on with activity: pleazyng://...)
adb shell am start -a android.intent.action.VIEW -d "pleazyng://play?type=show\&tvdb=81189\&profile=Kids"
# macOS
open "pleazyng://play?type=movie&tmdb=603"
```

On iOS, use the Open URLs action in Shortcuts.

[All guides](README.md) · [Back to Pleazyng](../README.md)
