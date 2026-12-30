# Platform and distribution capabilities

Catalog revision: `2026-12-30.6`.

This catalog drives the installed app's edition screen, setup gates and diagnostics. The website renders the same catalog. Included means the source path is present; runtime availability, physical qualification and a published artifact are separate facts.

## Distribution

Apple App Store builds exclude Games, embedded game streaming, local IPTV recording and the related recording schedule. A lifetime purchase unlocks the installed edition; it does not add another channel's excluded capabilities.

| Platform | Distribution channels |
|---|---|
| android | googlePlay, direct |
| androidTv | googlePlay, direct |
| fireTv | amazon, direct |
| ios | appleStore, direct |
| tvos | appleStore, direct |
| macos | appleStore, direct |
| windows | microsoft, direct |
| linux | direct |
| webos | lgStore, direct |
| tizen | samsungStore, direct |
| harmonyos | harmonyStore, direct |
| roku | rokuStore |
| browser | web |
| vega | amazon, direct |
| ps5 | direct |
| switch2 | direct |
| xboxSeriesS | direct |
| xboxSeriesX | direct |

## Features

| Feature | Source status | Platforms | Backend / requirements | Limits and behavior |
|---|---|---|---|---|
| [Independent files, books and music](../../lib/navigation/navigation_tabs.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, ps5, switch2, xboxSeriesS, xboxSeriesX | source-controller / source | Independent sources remain browsable when media servers are unreachable. Each source still needs its own network or file access. |
| ↳ Independent files, books and music on ps5 | limited | ps5 | ps5-hub / source | The native Hub provides local and remote browsing and a controller reader. |
| ↳ Independent files, books and music on switch2 | limited | switch2 | switch2-sd / source | Browse local and network media. Read EPUB text, CBZ and plain text from the Books folder. |
| ↳ Independent files, books and music on xboxSeriesS | limited | xboxSeriesS | xbox-files / source | Direct URLs and the system file picker where available. The reader supports EPUB text, CBZ, PDF and plain text. |
| ↳ Independent files, books and music on xboxSeriesX | limited | xboxSeriesX | xbox-files / source | Direct URLs and the system file picker where available. The reader supports EPUB text, CBZ, PDF and plain text. |
| [Offline downloads](../../lib/providers/download_provider.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, ps5, switch2, xboxSeriesS, xboxSeriesX | download-manager / storage | Requires a writable download location and a downloadable source. Device suspension and OS background limits remain platform dependent. |
| ↳ Offline downloads on ps5 | limited | ps5 | ps5-downloads / storage | Manual and automatic downloads depend on the source and available local storage. |
| ↳ Offline downloads on switch2 | limited | switch2 | switch2-sd / storage | The pinned player supports offline server downloads to the card. |
| ↳ Offline downloads on xboxSeriesS | limited | xboxSeriesS | xbox-local / storage | Foreground downloads of supported direct URLs and downloadable Jellyfin or Emby titles need a known length and local storage. |
| ↳ Offline downloads on xboxSeriesX | limited | xboxSeriesX | xbox-local / storage | Foreground downloads of supported direct URLs and downloadable Jellyfin or Emby titles need a known length and local storage. |
| [Games library](../../lib/screens/settings/services_settings_screen.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, harmonyos | games / source | Games is visible by default on supported builds and can be hidden per profile. Browsing and connecting a game library do not establish receiver or emulator availability. |
| ↳ Games library on harmonyos | limited | harmonyos | harmony-native / source | Separate client with a native Steam account view. Its account grant is session scoped; Flutter catalog, downloads and emulator coverage do not carry over. |
| [Sunshine / Moonlight streaming](../../lib/games/gamestream/stream_request.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, harmonyos, roku, switch2, xboxSeriesS, xboxSeriesX, ps5 | native-gamestream / receiver | Native decoder and display probes constrain the codec offer. Requests up to 4K120, HEVC/H.264/AV1 SDR, HEVC HDR10, surround and four controllers are implemented; the host's negotiated result and device performance must be inspected separately. AV1 HDR and 4:4:4 are not advertised. |
| ↳ Sunshine / Moonlight streaming on android | included | android | android-moonlight / receiver | Uses the separately embedded Android Moonlight client. Codec, display and controller capabilities come from that Android client. |
| ↳ Sunshine / Moonlight streaming on androidTv | included | androidTv | android-moonlight / receiver | Uses the separately embedded Android Moonlight client. TV hardware and HDMI output determine available modes. |
| ↳ Sunshine / Moonlight streaming on fireTv | included | fireTv | android-moonlight / receiver | Uses the separately embedded Android Moonlight client. Fire TV hardware and HDMI output determine available modes. |
| ↳ Sunshine / Moonlight streaming on harmonyos | limited | harmonyos | harmony-native-gamestream / receiver | Separate native receiver offers 1080p60/120 or 4K60, H.264/HEVC/AV1 SDR and conditional HEVC Main10 HDR10, verified 2/4/6/8-channel client PCM, four physical controller seats and negotiated-stream diagnostics. Video startup can recover once to 1080p60 H.264 SDR; surround setup can recover once to stereo. Physical rumble and gyro are not implemented. Signed HAP and actual output/performance qualification remain required. |
| ↳ Sunshine / Moonlight streaming on roku | limited | roku | jpeg-wav-gateway / gateway | Steam and Moonlight use a paired HTTPS gateway with SDR JPEG frames, stereo WAV when offered, and one controller. Choose 360p or 720p in the home menu. Input uses the Roku remote. |
| ↳ Sunshine / Moonlight streaming on switch2 | limited | switch2 | console-avc-direct / receiver | Pair directly by LAN IPv4 and PIN, then select a host app. Pairing lasts for this app session. Direct SDR H.264 requests up to 1080p60 or 3840 × 2160 at 30 fps, stereo and one controller. Optional HTTPS gateway supports AVC up to 4096 × 2160 or JPEG up to 720p. Hardware performance unverified. |
| ↳ Sunshine / Moonlight streaming on xboxSeriesS | limited | xboxSeriesS | console-avc-direct / receiver | Pair directly by LAN IPv4 and PIN, then select a host app. Pairing lasts for this app session. Direct SDR H.264 requests up to 1080p60 or 3840 × 2160 at 30 fps, stereo and one controller. Optional HTTPS gateway supports AVC up to 4096 × 2160 or JPEG up to 720p. Hardware performance unverified. |
| ↳ Sunshine / Moonlight streaming on xboxSeriesX | limited | xboxSeriesX | console-avc-direct / receiver | Pair directly by LAN IPv4 and PIN, then select a host app. Pairing lasts for this app session. Direct SDR H.264 requests up to 1080p60 or 3840 × 2160 at 30 fps, stereo and one controller. Optional HTTPS gateway supports AVC up to 4096 × 2160 or JPEG up to 720p. Hardware performance unverified. |
| ↳ Sunshine / Moonlight streaming on ps5 | limited | ps5 | ps5-game / receiver | Native client and optional paired gateway. The receiver and host determine codec and stream quality. |
| [Steam Remote Play](../../lib/games/game_streaming_client.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, harmonyos, roku, browser, switch2, xboxSeriesS, xboxSeriesX, ps5 | native-steam / receiver | Steam has its own receiver, codec and input negotiation. Moonlight capabilities do not imply Steam parity. Native runtime availability and active stream diagnostics determine actual output. |
| ↳ Steam Remote Play on webos | limited | webos | webos-steam / receiver | The Steam quality selector currently exposes up to 1080p60 on webOS. Moonlight uses separate settings and negotiation. |
| ↳ Steam Remote Play on harmonyos | limited | harmonyos | harmony-native-steam / receiver | Native receiver with runtime HEVC/AV1 and HDR probes. Requires a signed device build and live account/network/device qualification. |
| ↳ Steam Remote Play on roku | limited | roku | jpeg-wav-gateway / gateway | Steam and Moonlight use a paired HTTPS gateway with SDR JPEG frames, stereo WAV when offered, and one controller. Choose 360p or 720p in the home menu. Input uses the Roku remote. |
| ↳ Steam Remote Play on browser | limited | browser | web-gateway / gateway | Uses the configured web streaming gateway. Browser codec, controller and latency constraints apply. |
| ↳ Steam Remote Play on switch2 | limited | switch2 | console-avc-direct / receiver | Pair by PIN with the specified Steam PC discovered on the LAN and open Big Picture. Pairing lasts for this app session. Direct SDR H.264 requests up to 1080p60 or 3840 × 2160 at 30 fps, stereo and one controller. Optional HTTPS gateway supports AVC up to 4096 × 2160 or JPEG up to 720p. Hardware performance unverified. |
| ↳ Steam Remote Play on xboxSeriesS | limited | xboxSeriesS | console-avc-direct / receiver | Pair by PIN with the specified Steam PC discovered on the LAN and open Big Picture. Pairing lasts for this app session. Direct SDR H.264 requests up to 1080p60 or 3840 × 2160 at 30 fps, stereo and one controller. Optional HTTPS gateway supports AVC up to 4096 × 2160 or JPEG up to 720p. Hardware performance unverified. |
| ↳ Steam Remote Play on xboxSeriesX | limited | xboxSeriesX | console-avc-direct / receiver | Pair by PIN with the specified Steam PC discovered on the LAN and open Big Picture. Pairing lasts for this app session. Direct SDR H.264 requests up to 1080p60 or 3840 × 2160 at 30 fps, stereo and one controller. Optional HTTPS gateway supports AVC up to 4096 × 2160 or JPEG up to 720p. Hardware performance unverified. |
| ↳ Steam Remote Play on ps5 | limited | ps5 | ps5-game / receiver | Native client and optional paired gateway. The receiver and host determine codec and stream quality. |
| [Local IPTV recording and time shifting](../../lib/iptv/iptv_recording_scheduler.dart) | limited | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, switch2, xboxSeriesS, xboxSeriesX | local-recorder / awakeDevice | A local schedule belongs to this running app. Keep the app open and device awake. Local scheduling is not a guarantee of recording while the app is closed or the device is suspended. |
| ↳ Local IPTV recording and time shifting on switch2 | limited | switch2 | console-mpegts / awakeDevice | Foreground recording of direct MPEG-TS for 15 to 240 minutes. Keep the capture screen open. No local schedule or chase play. |
| ↳ Local IPTV recording and time shifting on xboxSeriesS | limited | xboxSeriesS | console-mpegts / awakeDevice | Foreground recording of direct MPEG-TS for 15 to 240 minutes. Keep the capture screen open. No local schedule or chase play. |
| ↳ Local IPTV recording and time shifting on xboxSeriesX | limited | xboxSeriesX | console-mpegts / awakeDevice | Foreground recording of direct MPEG-TS for 15 to 240 minutes. Keep the capture screen open. No local schedule or chase play. |
| [Unattended IPTV recording](../../lib/iptv/iptv_source_repository.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, ps5, switch2, xboxSeriesS, xboxSeriesX | dispatcharr / recordingServer | Requires a configured reachable Dispatcharr server and a server-confirmed schedule. That server owns recording and storage while the client is closed. |
| ↳ Unattended IPTV recording on ps5 | limited | ps5 | ps5-provider-dvr / recordingServer | Supported live TV servers own recordings and schedules. |
| ↳ Unattended IPTV recording on switch2 | limited | switch2 | jellyfin-dvr / recordingServer | Jellyfin owns the schedule and recordings. Requires guide data, a configured tuner and permission from the server. |
| ↳ Unattended IPTV recording on xboxSeriesS | limited | xboxSeriesS | jellyfin-emby-dvr / recordingServer | Jellyfin or Emby owns the schedule and recordings. Requires guide data, a configured tuner and permission from the server. |
| ↳ Unattended IPTV recording on xboxSeriesX | limited | xboxSeriesX | jellyfin-emby-dvr / recordingServer | Jellyfin or Emby owns the schedule and recordings. Requires guide data, a configured tuner and permission from the server. |
| [Podcast background automation](../../lib/sources/podcast_background_refresh.dart) | limited | android, androidTv, fireTv, ios, macos, windows, linux | podcast-worker / profileAuthorization | Explicit consent for the last active profile and exact feed rules authorizes refreshing, bounded downloads, notifications and retention in supported OS workers. Includes consenting PIN-protected and Plex Home profiles. Shared leases protect manual files and cancellation; OS policy determines execution timing. tvOS/webOS/Tizen have foreground automation only. |
| [Apple Music](../../lib/services/music/apple_music_kit_client.dart) | included | ios | music-kit / subscription | Requires Apple Music authorization and a compatible subscription. Uses a shared playback owner and common mini player; Apple owns the underlying playback engine. |
| [Native Dolby Vision HDMI output](../../docs/plezyng/dolby-vision-platform-research.md) | limited | androidTv, fireTv, tvos, webos, tizen, linux | platform-video-output / display | Requires a supported decoder, profile and actual DV output chain. Embedded FEL processing or HDR10 recovery alone does not prove native Dolby Vision HDMI signaling. |
| ↳ Native Dolby Vision HDMI output on linux | unavailable | linux | embedded-mpv / display | The internal native DV HDMI transport is unfinished. Embedded DV/FEL processing and HDR/SDR recovery remain available. No external-player handoff is used. |
| ↳ Native Dolby Vision HDMI output on tizen | unavailable | tizen | tizen-native / display | The Samsung native output path does not expose Dolby Vision. Use the compatible HDR/SDR route. |
| [Motion smoothing](../../lib/services/motion_processing_service.dart) | limited | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, harmonyos, vega, ps5, switch2, xboxSeriesS, xboxSeriesX | selected-motion-provider / motionProvider | Frame blending, motion-vector synthesis and neural inference are different algorithms. Actual processing dimensions and generated-frame evidence must come from the active backend. 4K HDR/DV neural performance is not established by a mode setting. |
| ↳ Motion smoothing on linux | limited | linux | mpv-opencl / motionProvider | Native-size bidirectional OpenCL vectors support progressive 24/30 fps SDR/HDR through the matching native-depth engine ABI, preserving transfer/primaries/metadata. Requires rebuilt verified mpv-build binaries and a usable accelerator; older pins retain renderer blending. DV/RPU synthesis is refused. Neural is SDR with even 256x144 through 1920x1088 source fitting and separate model dimensions. Actual generated frames and device throughput remain runtime facts. |
| ↳ Motion smoothing on windows | limited | windows | mpv-opencl / motionProvider | Native-size bidirectional OpenCL vectors support progressive 24/30 fps SDR/HDR through the matching native-depth engine ABI, preserving transfer/primaries/metadata. Requires rebuilt verified mpv-build binaries and a usable accelerator; older pins retain renderer blending. DV/RPU synthesis is refused. Neural is SDR with even 256x144 through 1920x1088 source fitting and separate model dimensions. Actual generated frames and device throughput remain runtime facts. |
| ↳ Motion smoothing on webos | limited | webos | tvmpv-opencl-sdr / motionProvider | Native-size GPU motion vectors or reported blend fallback for progressive 24/30 fps SDR. The RGBA output budget retains ordinary UHD; the hidden Mali-G510 360p reduction is removed. LG NDL accepts encoded video and does not present these filtered raw HDR frames. Full-resolution C6 throughput is unmeasured. |
| ↳ Motion smoothing on tizen | limited | tizen | tvmpv-native-hdr10 / motionProvider | Native-size SDR vectors plus internal native PQ/BT.2020 limited-range 10-bit 4:2:0 HDR10 output for compatible direct progressive 24/30 fps VOD. Requires the rebuilt MPV output ABI, real Wayland surface and non-CPU Vulkan 1.1+ HDR10 swapchain. Static metadata is forwarded where supported. DV/RPU, HLG, rotated/anamorphic and full-range input are refused; no silent SDR texture retry. Actual frames establish output, and device performance remains unmeasured. |
| ↳ Motion smoothing on harmonyos | unavailable | harmonyos | harmony-avplayer / motionProvider | This separate AVPlayer/XComponent client has HDR source/display negotiation but no integrated app motion-synthesis or filtered-frame output. Flutter motion paths do not carry over. |
| ↳ Motion smoothing on ps5 | limited | ps5 | ps5-anvil / motionProvider | Source-level CPU and GPU modes require a playback deadline check on the console. |
| ↳ Motion smoothing on switch2 | limited | switch2 | console-neural-cpu / motionProvider | Opt-in learned motion confidence and midpoint synthesis for compatible SDR streams. Runtime timing and scene cuts can suppress interpolation. |
| ↳ Motion smoothing on xboxSeriesS | limited | xboxSeriesS | console-neural-cpu / motionProvider | Opt-in learned motion confidence and midpoint synthesis for compatible SDR streams. Runtime timing and scene cuts can suppress interpolation. |
| ↳ Motion smoothing on xboxSeriesX | limited | xboxSeriesX | console-neural-cpu / motionProvider | Opt-in learned motion confidence and midpoint synthesis for compatible SDR streams. Runtime timing and scene cuts can suppress interpolation. |
| [Watch Together](../../lib/watch_together/services/watch_party_relays.dart) | included | android, androidTv, fireTv, ios, tvos, macos, windows, linux, webos, tizen, ps5, switch2, xboxSeriesS, xboxSeriesX | watch-together / source | Requires compatible media available to the participants and the selected connection/relay. The separate HarmonyOS and Roku clients do not inherit this Flutter feature. |
| ↳ Watch Together on ps5 | limited | ps5 | ps5-party / source | Native room and relay workflows depend on a compatible session and reachable media. |
| ↳ Watch Together on xboxSeriesS | limited | xboxSeriesS | xbox-openwatchparty / source | Host or join using the public relays and matching seekable library videos. Host controls, exact title match, manual rejoin. |
| ↳ Watch Together on xboxSeriesX | limited | xboxSeriesX | xbox-openwatchparty / source | Host or join using the public relays and matching seekable library videos. Host controls, exact title match, manual rejoin. |
| ↳ Watch Together on switch2 | limited | switch2 | switch2-openwatchparty / source | Host or join on a public relay with a seekable video. Enter the same shared title on each device. The host controls playback. |

## Evidence boundaries

Effective output dimensions, active codec, frame generation, HDR/Dolby Vision signaling, audio layout and input latency must come from the active receiver or playback session. An unqueried receiver is unknown. A failed receiver probe is unavailable. Neither is a platform-wide promise or a reason to remove its setup route.
