<p align="center">
  <a href="https://pleazyng.app/">
    <img src="assets/branding/pleazyng-readme-hero.webp" alt="Pleazyng on your big screen: Steam game library on the TV with reading, comics, and audio across devices" width="100%">
  </a>
</p>

<p align="center"><a href="https://pleazyng.app/">pleazyng.app</a> · <a href="https://pleazyng.app/features.html">Feature comparison</a></p>

Watch movies, resume shows and play music from Plex, Jellyfin or Emby. Open local files, listen to podcasts and audiobooks, or read ebooks and comics. Pleazyng is an independently maintained fork of [Plezy](https://github.com/edde746/plezy).

> Bring your own media. Features vary by provider, platform and distribution channel. Review the [privacy policy](PRIVACY.md) before connecting services.

[Downloads](https://github.com/snapetech-org/pleazyng/releases) · [First session](#first-session) · [Device support](docs/product/platform-capabilities.md) · [Screenshots](guides/interface-gallery.md#screenshots) · [Manual](docs/README.md) · [Support](https://github.com/snapetech-org/pleazyng/issues) · [All guides](guides/README.md)

## Choose a build

| Device | Where to start |
| --- | --- |
| Android phone, tablet, Fire TV or Android TV | [Download options](guides/download-and-setup.md#download) · [Closed beta](guides/download-and-setup.md#android-closed-beta) |
| Windows or macOS | [Desktop packages](https://github.com/snapetech-org/pleazyng/releases) · [Homebrew](https://github.com/snapetech-org/homebrew-pleazyng) |
| Linux | [Distribution packages](guides/download-and-setup.md#download) · [aerynOS preview](https://github.com/snapetech-org/pleazyng-aerynos) |
| iPhone, iPad or Apple TV | Check the [edition matrix](docs/product/platform-capabilities.md) and [distribution instructions](guides/download-and-setup.md#download). Unsigned packages require a separate signing path. |
| Tizen, webOS or a console | Check the package and device requirements in [platform notes](guides/download-and-setup.md#download) before installing. Console projects have separate build and test requirements. |

## First session

Choose the source you actually use. Sign in to an existing server and select a library, or choose a local profile for Music, Podcasts, Live TV, Games or Files and books where the edition offers them. Open one familiar title and check subtitles, audio and resume before connecting additional sources.

In **Settings → About → Features on this device**, check what your build includes. Apple App Store editions exclude Games, embedded game streaming and local IPTV recording. A purchase unlocks the features in that edition.

<table>
<tr>
<td align="center" valign="top" width="33%"><a href="test/ng/goldens/s3c-movie-single-1200.png"><img src="docs/readme/tv.webp" width="100%" alt="TV movie page with cast, related titles and playback controls" /></a><br /><sub>Movie details</sub></td>
<td align="center" valign="top" width="33%"><a href="test/ng/goldens/liv-01-guide-1200.png"><img src="docs/readme/guide.webp" width="100%" alt="Live TV schedule with programme details" /></a><br /><sub>TV guide</sub></td>
<td align="center" valign="top" width="33%"><a href="docs/maintainers/feature-gallery/multiview-dark.png"><img src="docs/readme/multiview.webp" width="100%" alt="Source list, ebook and video arranged in one workspace" /></a><br /><sub>Multiview</sub></td>
</tr>
</table>

<table>
<tr>
<td align="center" valign="top" width="33%"><a href="docs/maintainers/readme-captures/tablet-dark-library.png"><img src="docs/readme/library.webp" width="100%" alt="Tablet movie library with cover art" /></a><br /><sub>Tablet library</sub></td>
<td align="center" valign="top" width="33%"><a href="docs/maintainers/feature-gallery/ebook-reader-dark.png"><img src="docs/readme/reading.webp" width="100%" alt="Two-page ebook view" /></a><br /><sub>Reading</sub></td>
<td align="center" valign="top" width="33%"><a href="docs/maintainers/feature-gallery/steam-library-dark.png"><img src="docs/readme/games.webp" width="100%" alt="Steam game library with covers and search" /></a><br /><sub>Game streaming</sub></td>
</tr>
</table>

[Playback controls](test/ng/goldens/s3c-player-osd-1200.png) · [TV, mobile and reader screenshots](guides/interface-gallery.md#screenshots) · [Image credits](docs/maintainers/feature-gallery/README.md#image-credits)

## Explore your library

| Task | Guide |
| --- | --- |
| Open files or listen offline | [Files, books and listening](docs/FILES_AND_BOOKS.md) |
| Borrow from a participating library | [Library setup and borrowing](docs/LENDING_SETUP.md) |
| Request something missing | [SeerrNG requests](docs/SEERRNG_REQUESTS.md) |
| Configure a remote source | [Streaming providers](docs/plezyng/remote-streams/README.md) |
| Compare playback, subtitles and downloads | [Feature guide](guides/playback-and-library-features.md#features) · [Playback experiments](guides/playback-and-library-features.md#dolby-vision-experiments) |
| Launch from another app | [Pleazyng links](guides/download-and-setup.md#pleazyng-links) |

## Feature comparison

Pleazyng is an independently maintained fork of [Plezy](https://github.com/edde746/plezy). The [comparison tables](guides/feature-comparison-and-history.md#feature-comparison) distinguish inherited features from additions and link to the [evidence and limitations](docs/FEATURE_COMPARISON.md). For the current device, start with the [platform matrix](docs/product/platform-capabilities.md). Experimental Dolby Vision paths depend on the media, player, output chain and display. Implementation alone cannot confirm hardware output.

## Help and development

Review [privacy](PRIVACY.md) before linking accounts. For playback problems, include the app version, device, playback backend, source type and whether a local file behaves differently. Remove access tokens, account details and private server URLs.

The [qualification record](docs/maintainers/capability-manifest.json) tracks remaining device tests. See [building from source](guides/building-and-contributing.md#building-from-source), [upstream sources](guides/building-and-contributing.md#upstream-sources), [credits](guides/building-and-contributing.md#acknowledgments) and [licence](guides/building-and-contributing.md#license) before contributing.

## Guides

<a id="aerynos--moss"></a><a id="android-closed-beta"></a><a id="arch-linux--pacman--aur"></a><a id="download"></a><a id="fedora--dnf--copr"></a><a id="linux--flatpak"></a><a id="macos--homebrew"></a><a id="nix"></a><a id="pleazyng-links"></a><a id="ps5-homebrew-and-ps5-linux"></a><a id="switch-2-and-xbox-series-sx"></a>

**[Download and setup](guides/download-and-setup.md)**

<a id="appearance--dark--oled--light"></a><a id="books-and-listening--dark"></a><a id="games--dark"></a><a id="phone-and-tablet--dark"></a><a id="playback-and-subtitles--dark--oled"></a><a id="screenshots"></a><a id="sources-discovery-and-workspace--dark"></a><a id="tv-interface-previews"></a>

**[Interface gallery](guides/interface-gallery.md)**

<a id="browse--discover"></a><a id="cloud--add-on-streaming"></a><a id="dolby-vision-experiments"></a><a id="downloads--offline"></a><a id="experimental-playback-and-workspace"></a><a id="explore--requests"></a><a id="features"></a><a id="files-books-comics--audiobooks"></a><a id="find-your-next"></a><a id="games--home-streaming"></a><a id="integrations"></a><a id="live-tv--dvr"></a><a id="music"></a><a id="platform--customization"></a><a id="playback"></a><a id="podcasts"></a><a id="private-connections"></a><a id="subtitles-and-local-ai"></a><a id="watch-together"></a>

**[Playback and library features](guides/playback-and-library-features.md)**

<a id="capabilities-outside-these-clients"></a><a id="other-pleazyng-extensions-to-existing-features"></a><a id="pleazyng-additions-without-an-equivalent-in-either-inventory"></a><a id="plezy-features-inherited-by-pleazyng-that-differ-from-plex"></a><a id="what-pleazyng-has-built"></a>

**[Feature comparison and history](guides/feature-comparison-and-history.md)**

<a id="acknowledgments"></a><a id="building-from-source"></a><a id="contributing"></a><a id="license"></a><a id="prerequisites"></a><a id="setup"></a><a id="upstream-sources"></a>

**[Building and contributing](guides/building-and-contributing.md)**

[Documentation index](docs/README.md) · [Changelog](CHANGELOG.md) · [Report a security issue](SECURITY.md) · [Contribute](CONTRIBUTING.md) · [Attribution](UPSTREAM_ATTRIBUTION.md) · [License](LICENSE) · [Issues](https://github.com/snapetech-org/pleazyng/issues)
