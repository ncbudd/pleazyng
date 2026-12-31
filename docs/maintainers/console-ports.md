# Pleazyng for Nintendo Switch 2 and Xbox Series S/X

These are experimental, controller-operated native clients. The Switch 2
build adapts [KaiVideo](https://github.com/mizuiroame/kaivideo/tree/e68c4e016a50e3eb0ca37251271dced4f11440ec)
by [@mizuiroame](https://github.com/mizuiroame) under MIT. The Xbox client uses
C++/WinRT, XAML and MediaPlayer. Library playback works independently of a game streaming gateway. Both
clients need physical console qualification. The [edition catalog](../product/platform-capabilities.md)
records feature limits separately from device results.

See the [hardware kit](console-hardware.md) for fixtures, installation and a device report for each model.

## Install and play

**Switch 2** — Take `pleazyng-switch2.nro` from the
[Switch 2 workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/build-switch2.yml).
On a console already set up for compatible homebrew, place it at
`sdmc:/switch/pleazyng/pleazyng-switch2.nro`. Launch Pleazyng, choose a folder or
server, and open a title. The port keeps settings, downloads and watch state
separate from KaiVideo. Update with the Pleazyng release asset. Open Playback
in Settings for Dolby Vision FEL and HDR-to-SDR choices. Press down during
playback to see the video path for the displayed frame.

**Xbox Series S and Series X** — Both use the same package from the
[Xbox workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/build-xbox.yml).
Unpack `pleazyng-xbox-dependencies.zip` and install the matching
`pleazyng-xbox-x64.msixbundle` in Developer Mode using Device Portal.
Add Microsoft VCLibs x64 if requested. Use the same run for both files.
Packages are development-signed with a fresh non-exportable key. Only
the public certificate is distributed. See [Xbox setup](../../console/xbox/README.md).
Select Link Plex with a code, Jellyfin Quick Connect, or sign in manually.
Select a library and a title. Use A to select and B to return.

## Media and controller guide

| Area | Switch 2 | Xbox Series S and Series X |
| --- | --- | --- |
| Sources | Plex, Jellyfin, Emby, SD, SMB, WebDAV, FTP, SFTP, IPTV, Xtream, SD audio and RSS or Atom podcasts | Plex, Jellyfin, Emby, HTTP(S) streams, M3U channels, RSS and Atom podcasts and the system file picker where available |
| Library | Server profiles and offline downloads from the pinned player | Search, continue watching, progress reports, watched state and Jellyfin/Emby favorites. Save a connection explicitly to use Credential Locker |
| Offline | Downloads on the SD card including podcast episodes | Foreground downloads of eligible direct files, podcast enclosures and downloadable Jellyfin/Emby titles with a known size. Sign-out leaves copies under **On this Xbox** |
| Reader | EPUB text, CBZ and UTF-8 text on SD | Same formats plus PDF. Open from the system picker or a downloadable Jellyfin/Emby book |
| Multiview | One main source and up to three direct sources. ZL + A changes audio | Two to four players for library video, live channels and direct URLs. Audio follows focus |
| Server DVR | Jellyfin guide and recording controls in the pinned player | Jellyfin and Emby programs, sports, recordings and timers |
| Local recording | Enter a direct stream under **Record live TV** | Enter a direct stream or choose **Record** beside a playlist channel |
| Saved games | Press L for the library. Save a paired Sunshine app list with Y, or add Steam titles with Plus | Choose Saved games or enter a PC address, numeric Steam app ID and game name to save |
| Game streaming | Direct Moonlight and Steam LAN pairing, optional gateway | Direct Moonlight and Steam LAN pairing, optional gateway |
| Watch Together | ZL + Y to host, join or leave a room on a public relay | Host or join a room on a public Open Watch Party relay. Match title and duration, rejoin manually |
| HDR | PQ and HLG mapped to SDR by default; native PQ/HLG output when VI2 reports an HDR display (Settings → Display → Native HDR output, first-run trial, pending hardware qualification) | Query Main10 and HDR. Request a supported HDMI mode up to 60 Hz for identified UHD/PQ sources and restore the default on exit |
| Profile 5 | Eligible HEVC with RPU mapping and SDR output or refusal | Eligible HEVC with RPU conversion to PQ. Request server conversion or stop on failure |
| Profile 7 | Compatible base with optional nested FEL reconstruction before SDR tone mapping or native PQ composition | Compatible base with optional nested FEL reconstruction to 10-bit PQ, then system or server recovery |
| Profile 8 | RPU processing on compatible 8.1, compatible PQ, SDR or HLG base otherwise | Eligible 8.1 RPU processing or identified compatible PQ or SDR base. Request conversion for incompatible library items |
| Dolby Vision HDMI | No native signaling | Guarded P5 and P8.1 playback requests on supported tracks. HDMI output unverified |

### Reading and multiview

On Switch 2 open **Settings → Playback → Reading room**. Copy books to the
displayed folder, normally `sdmc:/switch/pleazyng/config/Books`. A opens a
title or advances. Use the arrows to turn pages, L/R for chapters, X for
type size, Y for reading direction and B to save and return. Both readers
use EPUB spine order and natural CBZ page ordering. The shared reader
accepts files up to 128 MiB and individual uncompressed entries up to
16 MiB. Positions are local. EPUB support is text extraction, with no
script execution, font emulation or fixed-layout reproduction.

During Switch 2 playback hold ZL and press ZR to add a direct HTTP(S)
stream or `sdmc:/` path. ZL + X cycles enlarged secondary panes and the
grid. ZL + B closes a pane. Release ZL alone to rewind where supported.
ZL + A cycles sound through the panes in grid view. When enlarged it
switches between that pane and the main title. A missing track, a read
error or five seconds without audio sync returns sound to the main title.
Only one pane writes to audout. The muted main player uses a paced queue
to keep its provider session, clock and progress. Secondary players keep
a two-thread limit for base video decoding, with automatic FEL and optional
SDR motion processing available independently. Pane admission accounts for
queue, wide-frame, motion and decoder memory against a shared 2.5 GiB
budget and rejects a new source before allocating when it would exceed the
budget. Playback follows a plausible audible clock within 1.5 seconds
instead of requiring the old 400 ms window. The GPU keeps one texture pair
per source, so unchanged panes are not uploaded again every frame. End
playback with the grid open to save active pane counts in `last-grid.json`.
Verify audio focus, pause, volume, a slow sync jump, decoded-stream
exhaustion and recovery with real hardware.
On Xbox enable multiview before choosing sources. Select **Start multiview**,
move focus with the D-pad, press A to enlarge or restore and B to close.
Xbox opens independent decoders for seekable, supported sources. Automatic
processing includes Profile 5 reshaping and Profile 7 FEL. Optional motion
applies to eligible SDR streams. A pane can recover to system playback or
server conversion without restarting its neighbours. A known Profile 5
input requires reshaping or conversion. Live channels use system playback.
Decoder resources can limit concurrent streams on every device.

### Live TV, recording and podcasts

On Switch 2 the Jellyfin Live guide uses R for program actions and L for
recordings. ZR alone accesses recording while watching a Jellyfin channel.
On Xbox **Guide and DVR** reads Jellyfin or Emby schedules. Select a
program, verify the channel and time, then confirm recording or cancellation.
Refresh the appropriate timer list to check server acceptance. The server
must have guide data, tuner access and permission to record. These server
jobs can outlive the app.

The local recorder accepts unencrypted, aligned 188-byte MPEG-TS over
HTTP(S). It checks framing across read boundaries and saves only complete
packets. Keep the recording screen open and the device awake. Select
15–240 minutes, with a 4095 MiB file cap. Switch 2 saves to the displayed
`config/Recordings` directory. X finishes early and Y discards. Xbox saves to **On this
Xbox**. Select **Finish and save** to keep a shorter capture or B to discard.
PS5, Switch 2 and Xbox also accept a clear HTTPS .m3u8 media playlist.
The recorder starts with up to three segments near the live edge and
follows the media sequence. A completed playlist starts at the beginning.
Only whole segments that fit the remaining recording time are saved.
Use same-origin .ts paths without query strings, percent escapes or parent
traversal. Maximums are 256 KiB per playlist and 16 MiB per segment.
Key tags, master playlists, discontinuities, gaps, redirects, byte ranges
and fragmented MP4 fail the capture. Chase play is unavailable.

For a one-time delay of up to 1,440 minutes, press X before entering the
address on Switch 2, fill **Start in minutes** on Xbox, or choose **Start
recording → Change** on PS5. Zero starts immediately. The countdown begins
when you submit the URL or confirm the Xbox duration. Keep the app awake.
No stream opens until the timer fires. B or Y cancels a pending Switch timer.
On Xbox or PS5 choose **Cancel scheduled recording**. A late start shortens
the capture and an expired window is skipped. Closing the app clears the
timer. Use server DVR when the app will be closed.

On Switch 2 open **Settings → Library → Audio and podcasts**. Copy MP3,
M4A, M4B, FLAC, Ogg, Opus, AAC or PCM WAV files to the displayed
`config/Audio` folder, or press X to enter a direct HTTPS RSS or Atom feed.
The list shows up to 200 items. Use Left and Right to skip eight and A
to save an episode to SD and start playback. B cancels a transfer.
During playback press A to pause, Left to go back 15 seconds, Right to
skip 30 seconds and B to stop and save your place. Feed addresses stay
in memory. Use the SD folder to manage copies. A feed can be up to
2 MiB and each episode up to 512 MiB. The app must stay open.

On Xbox use **Play URL** for HLS. **Browse M3U, RSS or Atom**
resolves relative URLs and filters the channel or episode list. The client
rejects HTTP links in HTTPS feeds, credentials in URLs, external XML
entities and HLS fragment lists. Limits are 4 MiB and 10,000 entries.

### Games and group viewing

In **Game streaming** enter the PC’s IPv4 address. Start Sunshine or
GameStream for Moonlight, or enable Steam Remote Play on the same LAN.
On Switch 2 press A for Moonlight or X for Steam. On Xbox choose the direct
connection button. Approve the displayed PIN on the host. In Steam use
**Settings → Remote Play → Pair Steam Link**. A Steam discovery reply must
match the address you entered. Pairing keys stay in memory until app exit.
Cancel with B and retry if a prompt expires.

Select a Moonlight app or Steam Big Picture. Both consoles accept a
numeric Steam game ID from Saved games. Choose 720p60, 1080p30, 1080p60 or 4K30.
On Switch 2 use X to cycle resolutions, L to toggle H.264 or software HEVC,
R to select one to four controllers and A to play. Audio is stereo. Hold
Plus and Minus to end a game.

On Xbox choose the format, number of controllers and speaker layout before
connecting. The Xbox can also request 4K60 and AV1 when dav1d is available.
H.264 and HEVC try D3D11VA and can fall back to CPU decoding. Quad, 5.1
and 7.1 use the selected PCM layout. If the host supplies stereo, the
remaining channels stay silent. Players keep their seats on a partial
disconnect. Main and trigger motors respond to host effects. Hold View
and Menu to end a session.

Direct game video is SDR. The initial request uses H.264, stereo and one
controller. A host may select AVC even when HEVC or AV1 is preferred.
The gateway has its own format and one controller. Check the negotiated
stream, performance and physical controller behavior on each target.

### Saved games

Xbox Series S/X, Switch 2 and PS5 keep up to 256 shortcuts with search,
favorites and a list of the last 30 games played. Saving a Sunshine list
does not replace a saved shortcut with a different title at the same ID.
Remove stale entries before importing renamed titles. Shortcuts contain
no credentials. Connecting still goes through the normal host checks.
PS5 keeps a list per local profile and lets you choose a discovered Steam
PC when launching. Xbox uses app-local settings and Switch 2 uses
`games.txt` under the app config folder. On Switch 2 use X to favorite,
Y to filter, R to search, L to reset filters and Minus to remove.

### Gateway and group viewing

The optional HTTPS gateway accepts a 64-character hexadecimal key.
On Switch 2 use Y for Moonlight or R for Steam. Gateway H.264 input
accepts up to 4096 × 2160. Older gateways can supply JPEG up to 720p.
The consoles do not include the desktop emulator library.

On Switch 2 hold ZL and press Y in a seekable video. Choose A for North
America, X for Europe or Y for Asia. R joins a room. Set a display name
and enter a shared title matching the other viewers. Use ZL + Y again
to leave. B cancels the selection. The client tries to reconnect on loss.

On Xbox use the context menu of a library movie, episode or video to open
**Watch Together**. Each participant needs their own seekable source.
The host chooses a region and shares a six-character code. Guests enter
the code against the same title. Durations must match within 1.5 seconds.
The public relay receives a display name, playback state, shared title and
duration. No video, library token or media URL is shared. The host controls
play, pause and seek. On Xbox B leaves and a drop requires manual rejoin.

### Motion smoothing

Choose **Motion smoothing → Neural** for compatible SDR material up to
3840 × 2160 with source frame intervals of 30–52 ms. Default is Off.
Both clients run the learned confidence model from the PS5 path on CPU.
The model gates block motion estimates and rejects scene cuts. For primary
video of 1920 × 1080 pixels or larger, up to three persistent workers share
the work with the presenter in groups of four tile rows. All rows vote on
the same scene cut before the player can display a midpoint. On Switch 2,
1080p and larger secondary panes get one helper worker each and smaller
video stays single-caller. On Switch 2 the presenter accepts a refresh up to
half a 60 Hz interval before the ideal midpoint. This accommodates a slightly
early refresh at 30 fps. A seek discards any pending correction and resets
the deadline history. When time is short, a miss
starts with four frames, doubles up to the 120-frame pause and resets after
a timely midpoint or a seek. Xbox requires limited-range BT.709 and
returns to system playback after four consecutive late frames. There is
no console NPU or sustained 4K interpolation claim.

Run `bash console/test.sh --benchmark` from the repository root for an
optional CPU comparison. It alternates serial and parallel processing
order, verifies every output byte on 60 dense, horizontally moving NV12
frames and reports elapsed times against 24 fps. This excludes decoding,
presentation, thermal behavior and all HDMI processing.

### Switch 2 processing

The Switch 2 build uses a checked source overlay, the pinned ounce-devkit
recipe, and GPU rendering. The pinned devkitPro base image already contains
devkitA64 r29.2 and every dependency of the [ounce] packages, so the recipe
does not contact pkg.devkitpro.org; only the pinned ounce package repository
is used. The corresponding source archive contains the prepared player,
license notices, FFmpeg and libsmb2 recipes and the portable decoder. The
app rejects excessive frame sizes before allocating its NV12 queue and
reserves its queue, wide-frame, motion and decoder estimate from a shared
video budget. The shared rate limit applies to viddec only. Software HEVC
has a separate CPU and battery budget.

The enhanced HEVC path validates each picture and its Dolby metadata.
Supported Profile 5, 7 MEL and 8.1 pictures can use the RPU without an
enhancement residual. An invalid Profile 5 picture cannot use a standard
base, so the player stops when mapping is unavailable.

For tagged Profile 7 with an HDR10-compatible base, automatic processing
extracts nested type-63 NAL units, decodes the enhancement stream separately,
and only applies a valid residual with matching timestamps and RPU metadata.
The portable code reuses Pleazyng's scalar mapping tables, validates the
picture format, expands half-resolution enhancement samples and applies
the per-picture colour matrices around PQ in the GPU shader. Enhanced pictures keep 10-bit samples
through texture sampling. Mapping tables and the expanded-row scratch are
reused per video instead of allocated per picture; secondary panes get up
to four enhancement rows at the corrected base-width scratch size. Each slot
tries once to grow to P010, which costs some 11.9 MiB extra at UHD. If
allocation fails, that slot keeps the NV12 path. The shader combines both
bytes before applying the matrices and tone mapping to SDR. Check the tenBit
count against displayed frames on enhanced clips.

When HDR-to-SDR conversion is active, full-size software-decoded Main10
PQ and HLG base pictures also use P010. The shader scales full-range
samples across all 1024 codes. Previews, mismatched sizes and slots that
cannot grow keep the NV12 path. The baseTenBit count covers displayed
ten-bit base pictures only, including compatible fallback pictures.

A seek clears pending enhancement frames and
re-arms the enhanced path. A frame more than one frame interval late uses its
compatible base and keeps enhancement timestamp pairing intact; a later
on-time frame resumes FEL, and sixteen consecutive late frames suspend the
enhancement decoder until the next seek. Missing or ambiguous pictures and
unsupported metadata also keep the compatible base. Explicit Off disables
FEL. Server-converted playback usually has no enhancement layer. Test a
direct file for FEL.

### Xbox processing

Xbox uses a UWP MediaStreamSource and the shipped
[FFmpegInteropX.UWP.FFmpeg 8.1.2](https://www.nuget.org/packages/FFmpegInteropX.UWP.FFmpeg/8.1.2)
libraries for enhanced playback. The package contains their notices. An
eligible seekable Matroska or MP4 source needs either the selected file
or HTTP range access. The player can map compatible Profile 5, 7 MEL
and 8.1 metadata. Profile 5 needs successful processing or conversion.
The embedded Profile 7 FEL path requires compatible
HDR metadata and HEVC with a nested enhancement layer. It matches layer
timestamps and RPU metadata and reconstructs valid pictures. On a PQ display
the output is BT.2020 P010. Without HDR or after a rejected PQ mode request,
the player converts to BT.709 NV12 internally. This also allows opt-in
interpolation after SDR conversion. For tagged HEVC, the embedded
player requests D3D11VA base decoding
when the bundled decoder and device expose it. Hardware pictures are
transferred as P010 and unpacked to planar samples with frame properties
preserved. A failed transfer or missing RPU triggers one software retry.
The embedded player attempts a D3D11 compute pass with a CPU fallback. It uploads
decoded pictures and per-frame tables and reads back P010 or NV12 for MediaStreamSource. The
ordinary system path for compatible bases can recover from open, mode selection or playback failure. Library
sources may then fall back to server conversion. Direct and local files
have no server conversion. Verify actual processed frame counts in the app.

On Xbox, the enhanced player offers up to eight audio options and eight
embedded text tracks in the system transport controls. The selected audio
is mixed to 48 kHz stereo PCM. Switching tracks reseeks to refill the
decoder while preserving the timeline of each stream. Captions support
plain UTF-8 SubRip, WebVTT, text, MP4 timed text and ASS or SSA dialogue. Only the latest 128
cues per track are retained. Image subtitles and styled ASS rendering
are outside that path. Neither console implements disc navigation or
a separate elementary-stream pair as a Profile 7 input.

The package declares the restricted `hevcPlayback` capability. Xbox can
deny it. Open **Playback capabilities** to record the actual memory budget,
HDMI mode and decoder queries. A D3D11 P010 format check only describes the
device. Media Foundation selects the system player decoder. For embedded
video, check the D3D11VA frame count separately from GPU conversions.
During automatic playback the Xbox client can open a validated single-layer
Profile 5 or 8.1 source through Media Foundation. It checks the selected
compressed DV subtype, full decoder support and the matching HDMI mode.
A generic HEVC track cannot request low-latency Dolby Vision. Rejection
returns playback to the internal PQ path. Profile 7 stays on the nested
enhancement path. Inspect receiver output independently.

The eight-second HDR10 and low-latency Dolby Vision diagnostics request
advertised modes in an idle view and restore the default at the end or
on Back. Check actual playback separately with a receiver or analyzer. The automatic setting uses server metadata to
reject incompatible profiles and conflicting transfer information. Turning
it off requests conversion for identified DV library sources.

## Verification and release

- Run `bash console/test.sh` on Linux for route, reader, capture, gateway,
  FEL pacing, motion pacing, video-budget, audio-sync and motion checks.
- Run `bash console/release.sh switch2` with Docker, ImageMagick, glslang,
  a C compiler, pkg-config and FFmpeg development headers. The build executes
  synthetic pixel, timestamp, ownership, seek and fallback checks and compiles
  the HDR shader before cross-compilation. It does not require live access to
  pkg.devkitpro.org.
- Use `console/xbox/build.ps1` on Windows with Visual Studio C++, UWP support
  and the Windows SDK. Supply `-Version` and an absolute `-OutDir`.
  Windows tests use the packaged decoder libraries for synthetic FEL
  pixels and H.264/AAC demux, seek, cancellation, P010 and neural frames.
  They also switch audio, validate text cues, and exercise M3U, RSS, guide matching and room snapshots. The script
  checks the bundle signature and exports the matching public certificate.
- Both Actions builds inspect the executable packages and record SHA-256
  digests and the exact source revision. Fresh release assembly checks
  the receipts again before attaching and attesting the assets. Historical
  releases before v3.0.64 are exempt when checked as already published.
- On each device separately test sign-in, selection, seeking, subtitles,
  audio changes, pause/resume, network loss, exit and relaunch. Test H.264,
  Main10, HDR10, Profile 5, Profile 7 MEL and FEL, and Profile 8.1/8.4. Compare
  automatic and Off on the same title. Record negotiated output, frame loss
  and A/V sync. Verify the display during playback and after exit. A decoded
  test picture or a service query does not prove HDMI signalling.
- Check offline access after disconnect, a network interruption during
  recording, a rejected timer change and a full disk. Verify two to four
  panes and decoder exhaustion. Test each game protocol with a paired
  host, controller and audio. Check Watch Together with two devices,
  mismatched media, buffering and a disconnected relay.

## Reference source research

The following notes describe the reference implementations reviewed for
these ports. Their results belong to those projects. The packaged builds
still require direct measurements. See [upstream attribution](../../UPSTREAM_ATTRIBUTION.md).

Reference checkouts (pinned commits):

| Project | Purpose | Commit |
| --- | --- | --- |
| [mizuiroame/kaivideo](https://github.com/mizuiroame/kaivideo) | Switch 2 media player | `e68c4e016a50e3eb0ca37251271dced4f11440ec` |
| [ouncebrew/libounce](https://github.com/ouncebrew/libounce) | Switch 2 libnx-compatible library | `ce810490341568f10c9ee895c5d576b8ae6e5beb` |
| [ouncebrew/kaihen](https://github.com/ouncebrew/kaihen) | Switch 2 homebrew enabler | `06cebd58840ec691919f2cd509a69a965ee418e6` |
| [nx2-stremio](https://github.com/capibawa/nx2-stremio) | Switch 2 HDR VI2/GSV protocol reference | `074bcfa98e63997a6b48f35a06915ab7db4e1a6b` |
| [ouncebrew/FFmpeg](https://github.com/ouncebrew/FFmpeg) | Switch 2 GSV H.265 gate analysis | `d598c6d553b32cf0d7825951c35ce3fb285eebc4` |
| [Eglantine](https://github.com/Eglantine-Community/Eglantine) | Switch 2 HLE emulator for local NRO smoke tests | `e3a926aba9b07b22a7604cd9edf9c5a3ef78b55b` |
| [pulpito-bc/disasm](https://github.com/pulpito-bc/disasm) | Public PS5 14.22 kernel/hypervisor disassembly artifacts | `baf0bdd2f45ab7bf3f273271ebf0246732b63d75` |
| [Redomic/PS5-1422-REHOST](https://github.com/Redomic/PS5-1422-REHOST) | QEMU rehost harness for the genuine PS5 14.22 kernel | `e13f07822a832005385dd7fce86eac14b9b08c8e` |
| [TheElixZammuto/moonlight-xbox](https://github.com/TheElixZammuto/moonlight-xbox) | Xbox Developer Mode game streaming | `353ebdde73df2c4067a5d118fdc611ff8dac155d` |
| [jellyfin/jellyfin-xbox](https://github.com/jellyfin/jellyfin-xbox) | Xbox media client | `44c3118e6d0ed592f7b3fe47f1ead6e90b9a2879` |
| [sharktie/nuvio-uwp-vlc](https://github.com/sharktie/nuvio-uwp-vlc) | Xbox Developer Mode LibVLC player | `395d48780804f1a1289b610baf92ab9a85640fc1` |

## Switch 2

### Hardware decode service

`libounce` exposes the native Switch 2 video decoder as one object in
`nx/include/switch2/video/decoder.h`, over the GSV1 root and the `viddec`
service (`nx/include/switch2/services/viddec.h`). Measured facts:

- **Codecs**: `ViddecCodec_H264=0`, `Vp9=1`, `Av1=3`, `Vp8=4`. The [libounce decoder](https://github.com/ouncebrew/libounce/blob/ce810490341568f10c9ee895c5d576b8ae6e5beb/nx/include/switch2/services/viddec.h)
  exposes no HEVC case. The [platform tracking issue](https://github.com/ouncebrew/libounce/issues/20)
  remains open. The branch named `hevc_decode` at `00c8347` also lacks
  the interface. The enum omits `2`, the H.265/HEVC slot; further reverse
  engineering of the Switch 2 GSV stack shows H.265 is implemented in GSV1
  and the Tegra decoder hardware, but GSV1 rejects H.265 before the decode
  path through a codec bitmask. `kaiHEN`'s RO service patches application/FS
  processes and does not hand out the GSV1 process handle, so bypassing the
  gate needs new GSV1/root-service work, not a client API. Keep software HEVC
  active until a supported decoder can open and return validated pictures.
- **Output formats**: `ViddecOutputFormat_Rgba=2`, `Nv12=3`,
  `RgbaHdr=4` (RGBA HDR, "Only VP9 and AV1"). This is a decoder
  format. VI2 reports capabilities and the [Switch Vulkan presenter](https://github.com/ouncebrew/ouncevk/blob/97d70925dcd8ccab07f308e9dfd0ee5812e4a01c/src/vulkan/wsi/wsi_switch_native.c#L887)
  accepts only nonlinear sRGB, so the stock presenter cannot output HDR.
  Pleazyng's GLES overlay bypasses that presenter restriction by wrapping
  GSV image creation with `pixel_format=4` (`RGB10A2_PQ`); this remains an
  experimental path requiring independent display confirmation.
- **Tiling**: pitch-linear or block-linear. Block-linear (the GPU's tiled
  layout) is required for AV1 and must be copied out with
  `videoDecoderCopyFrame` / `viddecImagePoolReadNv12`.
- **Rate limits**: the service caps total decode to
  `VIDEO_DECODER_PIXEL_RATE=248832000` px/s across all decoders — exactly
  3840x2160 at 30 fps — and each decoder to 60 fps
  (`VIDEO_DECODER_MAX_FRAME_RATE`). A decoder that does not fit fails to
  create. This service cannot decode a 4K60 stream. CPU decoding uses a separate path.
- **Work memory**: at 3840x2160 about 272 MiB pitch-linear or 308 MiB
  block-linear, plus about 12 MiB per NV12 image
  (`videoDecoderCreate` note). That is a large fixed cost on a handheld.
- **ForSystem path**: root command `904`
  (`InitializeVideoDecoderContextForSystem(u32)`) and image-pool commands
  `921`/`922` are documented by Switchbrew. The probe exercises `904` with
  candidate inputs and tries codec slot 2 on any returned creator; a console
  run is required to determine whether this bypasses the normal bitmask.

`decoder.h` states the service "parses the bitstream and runs the decoder
hardware"; client CPU memory backs the image pools. This is a true hardware
decode path for H.264/VP9/AV1/VP8 only.

### How KaiVideo uses it

`kaivideo/source/video.c`:

- `videoDecoderCreate` for the console decoder, `videoDecoderSubmit` for
  samples, `videoDecoderGetFrame` + `videoDecoderCopyFrame` to NV12
  (`video.c:350-421`).
- **HEVC**: upstream KaiVideo maps `AV_CODEC_ID_HEVC` to `SWFRAME_HEVC`
  and decodes through `avcodec` (`video.c:594-623`). Pleazyng adds a
  no-firmware slot-2 service trial for SDR Main with a bounded packet replay
  and automatic software fallback; it tries the public creator and, after a
  refusal, GSV root `904` ForSystem, root `906` with resolution unlimited,
  root `905` with `u8` 0/1, and root `902`, all using the same decoder
  commands. The public GSV1 gate can still refuse every route. See
  [Switch 2 HEVC notes](../../console/switch2/HEVC.md).
- Presentation uses the libnx CPU framebuffer on the default window:
  `framebufferCreate(&g_fb, nwindowGetDefault(), ..., RGBA_8888, 2)` in
  `gfx_switch.c`, with a GL/GPU path (`gfx_gl_switch.c`) behind
  `#ifdef KAI_GPU`.
- **HDR output**: upstream KaiVideo `video.c:1058` keeps HDR for SDR
  tone mapping (`int hdr = v->hdr_convert ? (int)v->hdr : HDR_NONE;`), and
  `hdr.h` maps PQ/HLG to 203-nit SDR. Pleazyng's Switch 2 overlay adds a
  separate native path in `console/switch2/native_hdr.c`, `hdr_output.c`, and
  `prepare_hdr.py`: VI2 commands `104`/`105` report the HDR mode and paper
  white, GSV image creation is wrapped to select `pixel_format=4`
  (`RGB10A2_PQ`), the UI is rendered to an RGBA8 target, and a final GLES3
  pass composes up to four HDR video panes in linear BT.2020, overlays the UI
  at the display paper white, tone-maps to the reported peak, and packs 10-bit
  PQ into the RGB10A2 scanout bytes. A marker file (`hdr.trial` in the app
  folder) gives the first HDR run a 30-frame trial and forces one SDR retry on
  the next launch if the app stopped early; `Settings → Display → Native HDR
  output` can disable it. The swapchain and shader path compile in the overlay;
  the hardware trial/fallback still needs a console run.

### Homebrew environment

`kaihen` (GPL-2.0 with a Nintendo exemption) provides a full environment:
`ro` maps NROs and publishes JIT, `hen` starts hbmenu, `layeredfs` applies
game/system mods, and `libkaihen` exposes `henGetFilesystemProcess` so
plugins can reach FS. Development is `ouncebrew/ounce-devkit`: libounce,
OunceVK (Vulkan/EGL/OpenGL/GLES), libkaihen, `switch2_rules` and
`Switch2.cmake`. Dynarec/JIT links `-lkaihen`. kaiHEN 1.0.0 (2026-12-29)
adds plugin hot-reload and crash reports.

### Switch 2 verdict

- **Hardware decode**: H.264, VP9, AV1, VP8 via the `viddec` service —
  proven by KaiVideo. 4K AV1 is hardware and fast; 4K is capped at 30 fps
  service-wide.
- **HEVC**: software via FFmpeg, demonstrated by KaiVideo at several times
  real time for 1080p10; 4K HEVC on the CPU needs separate qualification.
- **HDR10 output**: implemented in Pleazyng's Switch 2 overlay through the
  VI2/GSV RGB10A2_PQ path with a persisted frame trial, SDR fallback, and
  native PQ/HLG composition; a console hardware qualification run is still
  required to establish the actual display handshake and sustained output.
- **Dolby Vision / FEL**: no evidence anywhere in the checked sources.
- **Offline firmware/emulation**: [firmware acquisition notes](../../console/switch2/FIRMWARE.md),
  [HEVC notes](../../console/switch2/HEVC.md), [native HDR notes](../../console/switch2/HDR.md),
  and the [local probe/player harness](../../console/switch2/emulation/README.md).
  The official 23.0.1 update is encrypted `NHR0`; GSV1 still requires a
  console-derived dump. Eglantine builds/runs the probe and boots the full
  player to its GSV/GPU HLE stubs.

## Xbox Series S/X

### Sandbox and capability

Microsoft documents 4K HEVC playback for UWP on Xbox:
`learn.microsoft.com/windows/uwp/audio-video-camera/hevc-xbox`. Measured
facts:

- The `rescap:Capability hevcPlayback` **grants 3.25 GB** (2 GB more than an
  ordinary app) and is required for 4K and HDR10. It also suspends the app
  when a game starts (no background music with 4K).
- Query support with `ProtectionCapabilities.IsTypeSupported` for
  `video/mp4;codecs="hvc1,...";features="decode-res-x=3840,...,decode-bpc=10,
  display-bpc=10,hdr=1"`.
- `HdmiDisplayInformation.RequestSetDisplayModeAsync` switches the output;
  120 Hz modes are not supported for media playback.
- Series S/X support H.264 1080p60, HEVC 4K60 Main/Main10, VP9 4K60 Profile
  2 (8 and 10 bit) per `learn.microsoft.com/windows/uwp/apps-for-xbox/
  supported-technologies`.

All three checked projects declare `rescap:hevcPlayback` in their
`Package.appxmanifest` (Moonlight and Jellyfin verified at
`moonlight-xbox/Package.appxmanifest:50` and
`jellyfin-xbox/Jellyfin/Package.appxmanifest:50`).

### Decode paths

Two proven approaches:

1. **FFmpeg + D3D11VA hardware decode** (Moonlight):
   `Streaming/FFmpegDecoder.cpp:219-235` allocates
   `av_hwdevice_ctx_alloc(AV_HWDEVICE_TYPE_D3D11VA)`, binds the app's D3D11
   device/context, and decodes H.264 and HEVC
   (`FFmpegDecoder.cpp:199-203`), 10-bit as P010 (`:239`). Decoded surfaces
   are sampled directly by a D3D11 pixel shader
   (`Streaming/VideoRenderer.cpp`). Moonlight's FAQ documents 4K120 HEVC and
   HDR10 working on Series S/X in Developer Mode. **This proves full
   hardware HEVC + HDR10 reachable from a sideloaded Dev Mode app.**
2. **UWP `MediaPlayer` (Media Foundation) or LibVLC** (Jellyfin, Nuvio):
   `jellyfin-xbox/Jellyfin/Core/NativeMediaPlayerEngine.cs` wraps
   `Windows.Media.Playback.MediaPlayer`; `VlcPlayerEngine.cs` and
   `nuvio-uwp-vlc/Nuvio/Playback/VlcPlayer.cs` use LibVLCSharp with
   `HardwareDecoding = true`.

### Memory constraint evidence

The Kodi/XBMC history is the sharpest measurement of the cap
(`xbmc/xbmc#19044`, fixed by `#19659`): 4K HEVC on Series X crashed as an
app under the 1 GB App Mode budget; declaring the app a game (expanded
resources) or enabling the HEVC/expanded capability fixed it. Microsoft's
`hevcPlayback` documentation confirms the 3.25 GB grant. Pleazyng must
declare the capability and plan decoder/swapchain buffers inside the grant.

### Xbox verdict

- **Hardware HEVC + HDR10**: proven by Moonlight through FFmpeg D3D11VA and
  by Jellyfin through Media Foundation. 4K60 Main10 is documented and
  demonstrated. This is the strongest candidate target of the two.
- **AV1**: not present in the checked projects; Microsoft's table omits AV1.
  Unverified.
- **Dolby Vision**: Moonlight lists "Allow Dolby Vision" only as a host/TV
  gaming setting; neither checked player decodes DV. Microsoft's table
  covers HDR10, not DV. **Native Dolby Vision signaling on Xbox is
  unestablished**, and DV licensing (as with other consoles) is separate
  from any codec capability.
- **FEL** — The reviewed Xbox players provided no enhancement processing
  evidence. Pleazyng performs its own processing before presentation.

## Reference projects compared with Pleazyng

The hardware examples below come from other players. The current Pleazyng
paths and their qualification status are described above.

| Capability | Switch 2 | Xbox Series S/X |
| --- | --- | --- |
| Native homebrew | kaiHEN (firmware 23.0.1 route) | Developer Mode (official) |
| H.264 HW | `viddec` (proven) | D3D11VA/MF (proven) |
| HEVC HW | GSV1/HW H.265 exists but is rejected by GSV1 codec bitmask; public `viddec` has no case, SW only | **proven** (4K60 Main10) |
| VP9 HW | `viddec` (proven) | MF (8/10-bit, documented) |
| AV1 HW | `viddec` (proven) | unverified |
| HDR10 output | native VI2/GSV RGB10A2_PQ path implemented with trial/SDR fallback; console qualification pending | **proven** (Moonlight) |
| Dolby Vision output | unestablished | unestablished |
| FEL reconstruction | Pleazyng-side only | Pleazyng-side only |
| Presentation | CPU framebuffer / GL / Vulkan | D3D11 (swapchain) |

## Remaining hardware and renderer investigations

1. **Xbox** — Verify the capability grant on both models. Evaluate a custom FFmpeg
   D3D11VA decoder and D3D11 HDR10 renderer mirroring Moonlight, and verify
   `ProtectionCapabilities.IsTypeSupported` for HEVC/HDR10 on hardware.
2. **Switch 2** — Run the probe and full NRO on a console to measure the
   existing `viddec` hardware decoder for H.264/VP9/AV1 with the 4K30 service
   cap, determine whether root command 904 admits HEVC, and qualify the
   active slot-2 trial/fallback. Use the [local harness](../../console/switch2/emulation/README.md)
   for NRO builds/probe flow; Eglantine's HLE stops at its GSV/GPU stubs.
3. **PS5 14.22** — Use the [QEMU kernel rehost](../../ps5/hdmi/emulation.md)
   and [ICC map](../../ps5/hdmi/icc-14.22.md) for static/emulated checks;
   qualify the helper and screen path on a controlled 14.22 console.
4. Do not advertise native HDR10 on Switch 2 or Dolby Vision on either
   platform until a wire capture or display-mode verification demonstrates
   it, consistent with the native DV qualification policy.
