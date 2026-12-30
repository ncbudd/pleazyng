# Pleazyng for Xbox Series S and Series X

Install the x64 MSIX bundle in Developer Mode using Device Portal. Unzip
the dependencies from the same build and include Microsoft VCLibs x64 if
requested. The .cer is the public certificate for this test build. CI uses a
fresh development signing key each time and never distributes the private key.

## Connect and browse

Use the D-pad, A to select and B to return. Link Plex with the code at
plex.tv/link and choose the secure server endpoint. For Jellyfin, enter the
full server URL, including the scheme and base path, then choose Jellyfin
Quick Connect and approve from another device. Manual sign-in accepts Plex,
Jellyfin and Emby tokens or a Jellyfin or Emby username and password. Prefer
HTTPS. Use HTTP only on a trusted local network.

Choose **Save this connection** to store the library token in Credential
Locker. Reconnect or forget it under **Saved libraries**. Eligible video
and audio items have a context menu for watched state and, on Jellyfin and
Emby, favorites. Downloads are foreground transfers. Keep the screen open
until complete. Anyone using this app on the same Xbox account can access
the copies after library sign-out. Remove them under **On this Xbox**.

- Enter a direct stream or HLS URL and choose **Play URL**. For UTF-8 M3U
  channel lists and RSS or Atom podcasts use **Browse M3U, RSS or Atom**.
  Audio and video enclosures can be downloaded when the file type is supported.
  The list limit is 4 MiB or 10,000 entries. HTTP links from HTTPS feeds are ignored.
- Choose **Record MPEG-TS or HLS stream** or a channel's **Record** action
  for 15–240 minutes of local capture. The file limit is 4095 MiB. Stay
  on that screen. Choose **Finish and save** to end early or B to discard.
  For HLS use one clear HTTPS media playlist with same-origin .ts segments.
  Master playlists, gaps, redirects, key tags and fragmented MP4 are rejected.
- On Jellyfin or Emby choose **Guide and DVR** for current, upcoming and
  sports programs, channel schedules, recordings and timers. Review the
  server defaults before confirming a program or series. Reopen Scheduled
  recordings or Series recordings to verify or cancel a timer. The server
  needs a tuner, guide and recording permissions. It owns the schedule.
- Open a movie, episode or video context menu and choose **Watch Together**.
  Enter a display name. Host on a public Open Watch Party relay or join
  with its six-character code. The host shares the title and duration.
  Each guest selects their own matching copy first. The title must match
  exactly and durations must agree within 1.5 seconds. The host's playback
  controls drive the room. B leaves. Rejoin manually after a disconnect.
- Select two to four compatible videos or channels in multiview. Start the
  grid, move focus for audio, press A to enlarge or restore and B to close.
  Select several videos in the file picker or select **Add** next to
  downloads. Back keeps the selection so you can mix offline copies and
  network streams. Use **Undo last pane** to remove a selection.
  Eligible files use the same automatic FEL processing and optional SDR
  motion smoothing as single playback. Live channels use the system player.
  Save the multiview report in Playback capabilities for per-pane diagnostics.
- Open EPUB, CBZ, PDF and plain text files in **Reading room**. The system
  picker depends on storage providers available on the device.
- **Game streaming** connects directly to a Moonlight or Steam PC on your
  LAN. Enter its IPv4 address and approve the PIN. Pairing lasts until exit.
  Choose an app, Steam Big Picture or enter a Steam game ID. Direct sessions
  can request up to four controllers with rumble, stereo, quad, 5.1 or 7.1
  audio and SDR up to 4K60. Choose H.264 or prefer HEVC or AV1 (dav1d
  builds). HEVC and H.264 try D3D11VA and recover to software decoding.
  A request does not guarantee that rate or hardware decoding.
  Hold View and Menu to exit. The separate one-controller HTTPS gateway
  option accepts a paired gateway address and a 64-character hexadecimal key.

## Playback

The system player provides transport controls and supported audio tracks
and captions. For identified UHD and PQ content, Pleazyng requests a
compatible HDMI mode up to 60 Hz and restores the default afterward.
For a known frame rate it prefers an exact multiple of the output cadence,
including doubled rates during interpolation. If the preferred mode is
rejected, it tries the highest compatible refresh before changing format.
Two consecutive late interpolation attempts suspend smoothing for about
one second while source playback continues.
Playback capabilities shows OS queries and timed tests for advertised
HDR10 and low-latency Dolby Vision modes. The idle-view tests restore the
default after eight seconds or Back. Verify actual content on the display.

Automatic processing can reconstruct compatible nested Profile 7 FEL into
P010 and map supported Profile 5, 7 MEL and 8.1 pictures. D3D11 compute
has a CPU fallback. If HDR is unavailable or the PQ display request fails,
the embedded player maps those pictures to limited-range BT.709 NV12.
When HDR is unavailable, it can also map correctly tagged limited-range
10-bit HEVC HDR10 bases. The SDR path keeps the source dimensions and
uses a 203-nit target with a full-range PQ shoulder. Use
`--expect toneMapped fel` on the single-player counter report for a
continuous Profile 7 SDR test. Multiview panes choose SDR on non-HDR
systems. Optional neural motion accepts compatible SDR video up
to 3840 × 2160 and tries D3D11VA for supported 8-bit input. Single-layer
Profile 5 and 8.1 originals can request low-latency Dolby Vision when both
the selected OS track and HDMI mode qualify. Check the actual signal.
In enhanced playback use the transport controls to change audio or select
embedded text subtitles. ASS and SSA dialogue includes line breaks and spacing.
The text player skips drawing commands and ignores styling. Audio is mixed to 48 kHz stereo. Up to eight audio
and eight plain-text subtitle tracks are offered. After playback, open
**Playback capabilities** to save counters to LocalState/last-playback.json.
Save the timed report separately for continuous 4K intervals.
Check D3D11VA decoded frames separately from GPU conversions.

Compatible bases can retry with the system player. Profile 5
requires native playback, mapping or server conversion. Local and direct sources have no
server fallback. Dolby Vision HDMI playback remains unqualified.

Use the [hardware kit](../../docs/maintainers/console-hardware.md) and
[console guide](../../docs/maintainers/console-ports.md) for device tests.
