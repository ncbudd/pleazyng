# Switch 2 and Xbox homebrew port research

This documents the reverse-engineered media stack of the two candidate native
homebrew targets as of 2026-12-30, so a port decision rests on measured
platform facts rather than marketing. Codec and display capabilities were
read from the pinned reference sources below, not from store pages. Nothing
here is a shipping Pleazyng port; it is the evidence a port plan would use.
Native Dolby Vision display signaling and FEL reconstruction remain separate
capabilities that neither reference player demonstrates.

Reference checkouts (pinned commits):

| Project | Purpose | Commit |
| --- | --- | --- |
| [mizuiroame/kaivideo](https://github.com/mizuiroame/kaivideo) | Switch 2 media player | `e68c4e016a50e3eb0ca37251271dced4f11440ec` |
| [ouncebrew/libounce](https://github.com/ouncebrew/libounce) | Switch 2 libnx-compatible library | `ce810490341568f10c9ee895c5d576b8ae6e5beb` |
| [ouncebrew/kaihen](https://github.com/ouncebrew/kaihen) | Switch 2 homebrew enabler | `06cebd58840ec691919f2cd509a69a965ee418e6` |
| [TheElixZammuto/moonlight-xbox](https://github.com/TheElixZammuto/moonlight-xbox) | Xbox Developer Mode game streaming | `353ebdde73df2c4067a5d118fdc611ff8dac155d` |
| [jellyfin/jellyfin-xbox](https://github.com/jellyfin/jellyfin-xbox) | Xbox media client | `44c3118e6d0ed592f7b3fe47f1ead6e90b9a2879` |
| [sharktie/nuvio-uwp-vlc](https://github.com/sharktie/nuvio-uwp-vlc) | Xbox Developer Mode LibVLC player | `395d48780804f1a1289b610baf92ab9a85640fc1` |

## Switch 2

### Hardware decode service

`libounce` exposes the native Switch 2 video decoder as one object in
`nx/include/switch2/video/decoder.h`, over the GSV1 root and the `viddec`
service (`nx/include/switch2/services/viddec.h`). Measured facts:

- **Codecs**: `ViddecCodec_H264=0`, `Vp9=1`, `Av1=3`, `Vp8=4`. **There is no
  HEVC/H.265 case.** This is the definitive answer to "hardware HEVC": the
  service does not advertise it.
- **Output formats**: `ViddecOutputFormat_Rgba=2`, `Nv12=3`,
  `RgbaHdr=4` (RGBA HDR, "Only VP9 and AV1").
- **Tiling**: pitch-linear or block-linear. Block-linear (the GPU's tiled
  layout) is required for AV1 and must be copied out with
  `videoDecoderCopyFrame` / `viddecImagePoolReadNv12`.
- **Rate limits**: the service caps total decode to
  `VIDEO_DECODER_PIXEL_RATE=248832000` px/s across all decoders — exactly
  3840x2160 at 30 fps — and each decoder to 60 fps
  (`VIDEO_DECODER_MAX_FRAME_RATE`). A decoder that does not fit fails to
  create. **4K60 HEVC (or any 4K60) cannot be satisfied even in software
  through this service.**
- **Work memory**: at 3840x2160 about 272 MiB pitch-linear or 308 MiB
  block-linear, plus about 12 MiB per NV12 image
  (`videoDecoderCreate` note). That is a large fixed cost on a handheld.

`decoder.h` states the service "parses the bitstream and runs the decoder
hardware"; client CPU memory backs the image pools. This is a true hardware
decode path for H.264/VP9/AV1/VP8 only.

### How KaiVideo uses it

`kaivideo/source/video.c`:

- `videoDecoderCreate` for the console decoder, `videoDecoderSubmit` for
  samples, `videoDecoderGetFrame` + `videoDecoderCopyFrame` to NV12
  (`video.c:350-421`).
- **HEVC is software-only**: `AV_CODEC_ID_HEVC` maps to
  `SWFRAME_HEVC` and decodes through `avcodec` (`video.c:594-623`).
- Presentation uses the libnx CPU framebuffer on the default window:
  `framebufferCreate(&g_fb, nwindowGetDefault(), ..., RGBA_8888, 2)` in
  `gfx_switch.c`, with a GL/GPU path (`gfx_gl_switch.c`) behind
  `#ifdef KAI_GPU`.
- **HDR is converted to SDR, never output natively**: `video.c:1058`
  `int hdr = v->hdr_convert ? (int)v->hdr : HDR_NONE;` and `hdr.h` opens
  "HDR video shown on an SDR screen". PQ and HLG are detected
  (`hdrDetect` on transfer/primaries/mastering), peak is read from MaxCLL or
  mastering metadata, and a BT.2390 curve maps light down to the SDR white
  (203 nits). KaiVideo therefore demonstrates **SDR output with an HDR
  source**, not HDR10 output.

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
  real time for 1080p10; 4K HEVC is not demonstrated and the service cap
  blocks 4K60 anyway.
- **HDR10 output**: not demonstrated. The reference player tone-maps HDR to
  SDR on an SDR framebuffer. The console hardware may be HDR-capable, but no
  homebrew path is shown in these sources.
- **Dolby Vision / FEL**: no evidence anywhere in the checked sources.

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
- **FEL**: no evidence; the profile-7 enhancement layer remains a Pleazyng
  FFmpeg/mpv-side processing feature, and would run before any Xbox
  presentation.

## Cross-check against Pleazyng

| Capability | Switch 2 | Xbox Series S/X |
| --- | --- | --- |
| Native homebrew | kaiHEN (firmware 23.0.1 route) | Developer Mode (official) |
| H.264 HW | `viddec` (proven) | D3D11VA/MF (proven) |
| HEVC HW | **none exposed**; SW only | **proven** (4K60 Main10) |
| VP9 HW | `viddec` (proven) | MF (8/10-bit, documented) |
| AV1 HW | `viddec` (proven) | unverified |
| HDR10 output | **not demonstrated**; SDR tone-map only | **proven** (Moonlight) |
| Dolby Vision output | unestablished | unestablished |
| FEL reconstruction | Pleazyng-side only | Pleazyng-side only |
| Presentation | CPU framebuffer / GL / Vulkan | D3D11 (swapchain) |

## Recommended port evidence steps

1. **Xbox first**: declare `rescap:hevcPlayback`, implement the FFmpeg
   D3D11VA decoder and D3D11 HDR10 renderer mirroring Moonlight, and verify
   `ProtectionCapabilities.IsTypeSupported` for HEVC/HDR10 on hardware.
2. **Switch 2 second**: reuse the `viddec` hardware decoder for
   H.264/VP9/AV1 with the 4K30 service cap, keep FFmpeg software HEVC, and
   present through libounce's framebuffer or OunceVK. Plan 272+ MiB decode
   work memory at 4K.
3. Do not advertise native HDR10 on Switch 2 or Dolby Vision on either
   platform until a wire capture or display-mode verification demonstrates
   it, consistent with the native DV qualification policy.
