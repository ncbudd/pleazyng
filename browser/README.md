# Pleazyng browser player

Serve the extracted directory as static files over HTTPS, or use a local
development server on localhost. Open the directory URL ending in a slash.
The player does not install a media server or a game gateway.

Connect to Plex, Jellyfin or Emby over HTTPS. Allow this site's origin in the
server's cross-origin settings. Sign-in credentials stay in the page session.
Alternatively open a local audio or video file, a direct HTTPS stream or a
public RSS, Atom or M3U source. Codec and HDR output depend on the browser.

In **Saved media, playlists and podcasts**, give a public URL a name to
keep it on this device. Use **Open once** for a temporary address.
Use **Download selected file** on a saved public audio or video file.
The server must allow direct cross-origin reads. Each file can be up to
64 MiB, with up to 32 files and 256 MiB total. The player shell and selected
downloads are available offline after the browser installs its service
worker. Clearing this site's data also removes its offline copies.
Browsers can reclaim local storage under pressure.

For public podcasts, save a feed and select **Automatically save the latest
episode**. Up to five feeds can be active. Each check considers the first
RSS item or Atom entry. It must link to a same-origin HTTPS audio file with no query string
and a declared length matching the download. One download attempt per show
per UTC day can use up to 64 MiB on the current connection. Files stay
until removed or evicted. Unchecking the option or removing the feed
revokes future checks and keeps the existing copies.

The browser stores the feed address in this site's data. Checks run on
startup, on return and every 30 minutes while open, with a 30-minute
minimum interval. The service worker also requests a daily check when
Periodic Background Sync is permitted. The browser decides when to run it.
The worker uses [sax](https://www.npmjs.com/package/sax) for RSS and Atom parsing.
The bundle includes its Blue Oak license.

**Play a game** opens a validated Moonlight or Steam invitation in a new tab.
Enter a game name to keep it in your 48-game library, or leave it blank to
play once. Search, favorite or remove saved games. The list keeps the most
recently opened games first. Invitations stay in this tab's memory. After
reloading, choose **Connect** and enter a new invitation.
The gateway handles pairing. The media library cannot read the game page.

To build from source, run `npm ci --prefix vega` and
`python3 browser/build.py /tmp/pleazyng-web` from the repository root.
The output contains the static site and a sibling ZIP archive.

Pleazyng is GPL-3.0-or-later. See the [source repository](https://github.com/snapetech-org/pleazyng).
The bundle includes [Mediabunny 1.66.2](https://www.npmjs.com/package/mediabunny/v/1.66.2)
under MPL 2.0. Its license is included alongside the player.

## Server DVR

Connect to Jellyfin or Emby, then open **TV guide**. Select a program and
review the channel and airtime before confirming. The server applies its
own recording defaults and continues after the player closes. Open
**Scheduled recordings** to check the result or cancel a timer. The
server needs a configured guide, tuner and recording permission.

## Watch Together and short recordings

Start a seekable copy on each device. Open **Watch Together**, enter a display
name and the same shared title. Leave the code blank to host or enter the
host's six-character code. Both copies must be within 1.5 seconds of each
other in length. The host controls play, pause and seeking. Rejoin manually
after a disconnect. The public relay receives the name and playback status.
Hosting also sends the shared title and duration.

Save a public HTTPS .ts or .m3u8 link as **Audio or video**. Choose the duration
and **Start in minutes** (0 for now, up to 1,440), then **Record selected stream**.
Keep the screen open and awake. **Cancel timer** prevents a pending capture.
**Stop and save** finishes early and **Discard recording** drops the clip.
Clips stop at 32 MiB or the time limit and share the offline library quota.

Use AVC video with optional AAC audio and allow cross-origin access. For HLS,
choose a clear media playlist with whole, same-origin TS segments up to 16 MiB
each. Live capture begins with the last three available segments. Only complete
segments are saved. Master playlists, keys, gaps and discontinuities are unsupported.

## Multiview

Play a main video, then open **Multiview**. Add up to three additional
direct HTTPS videos. The browser edition can also open local videos.
Select a pane and choose **Listen to this video** to switch the audio.
Choose **Main video only** to release the extra decoders. The main video
owns Watch Together and video processing. Test simultaneous decoder capacity
on each device.

## Reading and subtitles

Choose **Read on this device** for UTF-8 text (8 MiB maximum), CBZ comics
with JPEG, PNG or WebP pages, and EPUB text chapters. Book archives must
be unencrypted, up to 512 MiB, with at most 5,000 entries. ZIP64, fixed
layout and scripted EPUBs are unsupported. Reopen the file to resume.
By default a fingerprint and the last page stay in site storage for up to
100 books. Use **Previous**, **Next** or the left and right arrow keys.

With a video open, choose **Subtitles** for a UTF-8 SRT, WebVTT, SSA or ASS file
up to 2 MiB. Use a positive delay for later captions or a negative delay
for earlier ones. ASS and SSA display as plain dialogue. Text appears over the main video. Use the player's
**Full screen** control to keep the overlay visible.

Both controls also accept direct HTTPS links with a matching extension.
The file server must allow cross-origin reads without credentials or redirects.
Remote EPUB and CBZ files are limited to 64 MiB, text to 8 MiB and
subtitles to 2 MiB. Links are cleared on submission.

Run `python3 browser/test_rooms.py SITE_DIR KIT_DIR` with Playwright
Chromium and FFmpeg for local room, multiview, caption and reading tests.
The room relay is simulated inside Playwright.

## Offline reading and listening

To keep a book, enter a name before opening it. Choose **Read offline**
to return to a copy, or **Delete book** to remove it. A blank name opens
the book without saving a copy. Books and media share the same allowance
of 32 files, 64 MiB per file and 256 MiB total where IndexedDB is available.

Open an RSS or Atom feed, or an M3U playlist and filter the titles. **Play from here**
continues through the filtered list. **Download this track** saves one
direct public audio or video file without query parameters. The player
remembers the last position of offline media on pause and resets it when
playback ends. Removing a source leaves offline copies in place.
