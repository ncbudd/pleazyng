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
  channel lists and RSS podcasts use **Browse an M3U playlist or RSS podcast**.
  The list limit is 4 MiB or 10,000 entries. HTTP links from HTTPS feeds are ignored.
- Choose **Record direct MPEG-TS stream** or a channel's **Record** action
  for 15–240 minutes of local capture. The file limit is 4095 MiB. Stay
  on that screen. Choose **Finish and save** to end early or B to discard.
  HLS and encrypted transport streams are excluded.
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
- Open EPUB, CBZ, PDF and plain text files in **Reading room**. The system
  picker depends on storage providers available on the device.
- **Game streaming** requires an already paired Pleazyng HTTPS gateway and
  its 64-character hexadecimal key. Choose Moonlight or Steam. Hold View
  and Menu to end the session. One controller is forwarded.

## Playback

The system player provides transport controls and supported audio tracks
and captions. For identified UHD and PQ content, Pleazyng requests a
compatible HDMI mode up to 60 Hz and restores the default afterward.
The Playback capabilities screen shows OS information. Confirm the actual
signal on the display.

Automatic processing can reconstruct compatible nested Profile 7 FEL into
HDR10 P010. Optional neural motion handles compatible SDR video. These
experimental software paths use the default audio mix in stereo without
alternate tracks or subtitles. If the embedded path fails, playback retries
the system path. Eligible server titles can also retry with conversion.
Local and direct sources have no server fallback. No native Dolby Vision
HDMI signal is requested. See docs/maintainers/console-ports.md for the
test matrix, processing limits and qualification status.
