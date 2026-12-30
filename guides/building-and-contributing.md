[Pleazyng](../README.md) / [Guides](README.md) / Building and contributing

# Building and contributing

- [Building from Source](#building-from-source)
- [Contributing](#contributing)
- [License](#license)
- [Acknowledgments](#acknowledgments)
- [Upstream sources](#upstream-sources)

## Building from Source

### Prerequisites
- Go 1.27.5 and a target C compiler for [Private Connections](../docs/maintainers/private-connections.md)
- Flutter SDK 3.47.8 (tvOS builds use the separately pinned custom 3.47.1 engine)
- A Plex account, or a Jellyfin or Emby server with user credentials

### Setup

```bash
git clone https://github.com/snapetech-org/pleazyng.git
cd pleazyng
flutter pub get
scripts/codegen.sh
flutter run
```

For a Windows source build, install the [qualified patched Flutter runtime components](https://github.com/snapetech-org/pleazyng/releases/tag/flutter-security-3.47.8) into the matching Flutter 3.47.8 SDK cache after precaching. The script downloads and checks the architecture-specific archive against its pinned SHA-256 digest:

```powershell
flutter precache --windows
.\windows\tool\install-patched-engine.ps1 -Architecture x64
# Use -Architecture arm64 on a native ARM64 build host.
```

These ZIP files are Flutter engine components for building Pleazyng, not Pleazyng installers. For app downloads, use the [Pleazyng release](https://github.com/snapetech-org/pleazyng/releases/tag/v3.0.7). Re-run the script after an SDK upgrade or forced precache.

<details>
<summary>Code generation</summary>

After modifying model classes or other generated sources:

```bash
scripts/codegen.sh
```

After modifying translations:

```bash
dart run slang
```

</details>

<details>
<summary>Packaging a Flatpak bundle</summary>

Packages an **already fully resolved Linux release bundle** — pinned libmpv and bundled libraries included, not a Flathub source-build manifest. Run it on Linux, on the same architecture as the bundle, after following the bundle preparation steps in [the Linux release workflow](../.github/workflows/build.yml): `flutter build linux` alone does not produce all the required bundled libraries.

Install the packaging tools (Debian/Ubuntu shown) plus the native-architecture SDK and runtime:

```bash
sudo apt-get update
sudo apt-get install -y flatpak flatpak-builder imagemagick
flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.freedesktop.Platform//25.08 org.freedesktop.Sdk//25.08

BUNDLE_DIR=build/linux/x64/release/bundle
python3 linux/packaging/build-flatpak.py --bundle "$BUNDLE_DIR" --arch x64 --output "$PWD"
```

That writes `pleazyng-linux-x64.flatpak`, installable with the Flatpak commands above; on arm64, use the prepared arm64 bundle directory and `--arch arm64`. Package from the checkout matching the bundle, since the version comes from `pubspec.yaml`.

Cross-architecture packaging needs native Flatpak tools, a registered binfmt interpreter, and the target SDK/runtime installed with `flatpak install --user --arch=x86_64` (or `aarch64`) — never run Flatpak's namespace tools under emulation. Pass `--arch x64` or `--arch arm64` to the checker and the matching Flatpak architecture to `flatpak run --arch=...`.

Check the installed package against the runtime (not just the SDK), then launch it on a Wayland desktop and exercise streaming, audio, downloads/offline playback, and file chooser portals:

```bash
python3 linux/packaging/check-flatpak.py
```

The check fails on a non-executable entry point or an unresolved bundled ELF dependency. A container without a GPU can use `flatpak run --env=GALLIUM_DRIVER=softpipe org.snapetech.pleazyng` for software-rendered verification; this is not a hardware-decoding or HDR test.

</details>

<details>
<summary>Local checks</summary>

```bash
scripts/ci_checks.sh
```

To install the same pre-commit checks locally:

```bash
scripts/setup_hooks.sh
```

End-to-end tests (Android emulator plus a Dockerized Jellyfin fixture):

```bash
python3 scripts/maestro/run_maestro.py basic
```

</details>

## Contributing

See [CONTRIBUTING.md](../CONTRIBUTING.md) for development workflow, formatting, tests, and translation guidelines.

## License

Plezy is licensed under [GPL-3.0](../LICENSE).

## Acknowledgments

- Built with [Flutter](https://flutter.dev)
- Supports [Plex Media Server](https://www.plex.tv), [Jellyfin](https://jellyfin.org), and [Emby](https://emby.media)
- Playback powered by [mpv](https://mpv.io) via our [mpv-build](https://github.com/edde746/mpv-build) pipeline (started as a fork of [MPVKit](https://github.com/mpvkit/MPVKit); on Android through its mpv-android library, whose Kotlin/JNI glue descends from [libmpv-android](https://github.com/jarnedemeulemeester/libmpv-android)), Android [ExoPlayer](https://developer.android.com/media/media3/exoplayer), and [libass-android](https://github.com/peerless2012/libass-android)

## Upstream sources

Feature history links in **What Pleazyng has built** lead to the original
Plezy PRs and issues. The [source ledger](../UPSTREAM_ATTRIBUTION.md) credits
each record's originating project and author, and separates adapted code,
reports, proposals and planned work. Credited people contributed or made their
suggestions to the named upstream project; Pleazyng adapted or verified the
relevant behavior independently. Relevant feature guides include their own
source footers.

[All guides](README.md) · [Back to Pleazyng](../README.md)
