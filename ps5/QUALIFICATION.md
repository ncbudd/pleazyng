# Pleazyng on PS5 and PS5 Pro

Record the commit, app version, console model, firmware, controller, display and refresh setting for each hardware run. Keep the build identifier PPSA98637. A successful build proves archive integrity. It cannot establish playback speed, HDMI signalling or successful account approval on a console.

## Account and library checks

1. On a clean profile, open Connectors and select Plex. Enter the four characters shown on the console at [plex.tv/link](https://plex.tv/link). Confirm that the intended Plex account and its servers load. Relaunch and check the same library.
2. Repeat after sign-out. Cancel with Circle while a request is pending. Request a replacement with Triangle. Approving an old code must leave the new session untouched. Test a disconnected console and retry after restoring the connection.
3. Test Jellyfin Quick Connect and password authentication separately. Test Emby using a password, and passwordless sign-in only on an account configured for that. Check failed credentials, server base paths, restart and sign-out.
4. Link Stremio through its code screen. Load a Nuvio manifest, an M3U source and an Xtream account separately. For each source, verify the catalog and start an item. Verify that a rejected Xtream account is reported.
5. On Home, use Options and open Library layout. Move a library with Left or Right, hide it with Cross and reopen the drawer with Square. Expand hidden libraries and confirm that the item remains reachable. Expand and collapse two different servers, restart, then check the order. Disconnect one server and retry from Reconnect libraries.

6. Search for a movie, show, audio track and downloaded book. On a results page, cycle types with L2 and R2, open sort and filter with Options and switch grid and list with Triangle. Use Touchpad for a new search. Options on Search in the drawer opens session history. Remove an entry with Options and check that history clears on exit.

7. From a movie or episode in Search or Explore, select Download. Test Plex with downloads enabled, Jellyfin and Emby over HTTPS. Try a server that denies downloads and one that ignores range requests. Cancel mid-transfer with Circle. Check that only completed files appear in Downloads. Restart without a network, open a saved title and use Options to remove its local copy. Repeat for a podcast under Libraries → Podcasts → Save episodes.
8. Open Libraries → Photos and home videos. Check a local folder, a USB drive and an authenticated server album. Compare the opened photo with the original. Use Options in the grid for a slideshow, Cross to pause, Options while playing to change the interval and Triangle to zoom. Confirm that Circle during a remote load discards the late response. Check a home video opens in the player.

9. In Live TV, check M3U and Xtream separately. On an HTTPS Jellyfin or Emby server with a tuner, browse On now, Sports, Favorites and the channel schedule. Start a channel, add it to Multiview, then promote it. Check a 4K original and a server-generated HLS variant against the server playback dashboard. The client leaves the output width and bitrate to the server.
10. On a test DVR profile, confirm a single program and a series. Verify the dates and padding on the server, play and resume a recorded title, and cancel only the timers created for this test. Check that backing out before confirmation leaves the server unchanged. Repeat with a profile without recording permission.

Never attach a pairing code, password, token, playlist URL or account file to an issue.

The normal controller suite simulates account responses. It exercises the app HTTPS client against a loopback server for Plex pairing, sign-out, DVR HTTP methods and private byte ranges. Set `PLEAZYNG_LIVE_PLEX=1` when running it on a host with libcurl development headers to request a real anonymous Plex code. It checks for four characters, polls once and cancels locally without displaying the code. This exercises the generated provider over host HTTPS. Console networking, display and account approval still need step 1.

## Playback measurements

Open Settings → Playback → Playback diagnostics after each session, before closing the app. Record the player scanout, the VideoOut reading and the actual TV input information separately. If the console converts SDR to HDR, these readings can differ.

- Compare SDR, HDR10 and a known Profile 7 FEL title. Check the changes in reconstructed and base-layer frame counters. A reconstruction count does not establish Dolby Vision HDMI output. The current renderer has SDR and HDR10 scanout modes.
- With a 3840 × 2160 SDR source at 24 fps, test ANVIL-S and ANVIL-M separately. Confirm that the reported model and input size match. A midpoint exceeding 41.67 ms fails the real-time budget. One fast sample cannot establish sustained performance. Check at least five minutes of motion, audio sync, seek and recovery.
- Start four independent 3840 × 2160 titles, first AVC, then HEVC Main10, then mixed providers. Use a known input frame count. Record the per-pane decoder, resolution and submitted and decoded counts. Compare both with the source and verify wall time, actual display cadence and audio sync. Keep all four panes visible during the count. An intentionally hidden pane continues decoding without being submitted.
- In a separate run, switch audio, mix, reorder, promote, exit and reconnect. Check playback position after promotion, including recovery from a decoder failure. Verify that a game session and a promoted movie can regain the decoder when the grid closes.

Use **Save measurements** to write `pleazyng-playback.json` in the app data folder. Each save replaces the last export. The file contains numerical counters only. It covers the last observed ANVIL segment, the last grid and session-wide FEL counts, which may come from different titles. A decoder reset, resolution change or model change starts a fresh timing segment. Compare `totalUs` with `budgetUs` and inspect `late`. Pane `spanMs` and `longestGapMs` start at submission two to exclude initial surface allocation. Compare the span with the elapsed time between the second and last input pictures. Hidden panes and intentional pauses can affect the result.

In schema 1, `playerMode` is 0 for unobserved, 1 for HDR10, 2 for SDR after an unavailable HDR10 request, 3 for SDR with HDR disabled and 4 for normal SDR. `videoOutRange` is 0 for unknown, 1 for SDR and 2 for HDR. ANVIL `quality` is 1 for S and 2 for M. Inspect the TV independently for actual input signalling.

Set `PLEAZYNG_UHD_CYCLES=50` on a test host for approximately five minutes of four independent 4K Main10 streams. The suite loops four six-second encodes with different image orientations and tones. Compare against 7,200 input pictures per pane. The test reports unique uploads and the longest interval between uploads after warm-up. Give the host at least 5 GiB of temporary storage. Add `PLEAZYNG_UHD_HTTP=1` to serve those same four files over loopback HTTP with byte ranges. Both modes work with `PLEAZYNG_REQUIRE_NO_DROPS=1`. A complete count can still include visible pauses. Check the longest gap and elapsed time as well.

For a seekable title that was on time within the last three seconds, a visible pane can retain its pending picture up to 750 ms late during a temporary stall. The decoder keeps the original clock and catches up as the renderer accepts pictures. The allowance drops to 200 ms under sustained load. A compositor that stops visiting the pane stops holding the decoder after 160 ms. The controller test temporarily refuses uploads for 340 ms and checks all 48 source pictures arrive in order. This recovery applies only to recorded files.

The packaging test in `ps5/tests/controller.sh` uses four six-second 4K/24 AVC clips with distinct colours and a changing marker. It also opens a moving 4K/24 HEVC Main10 clip in four independent decoders. It exercises FFmpeg and the texture upload code with simulated device calls. Set `PLEAZYNG_REQUIRE_NO_DROPS=1` to fail this host test on any missed submission. The slot tests simulate Main10 surfaces, four simultaneous leases, an occupied game or movie decoder, a partially allocated extra slot, startup failure, failure during playback and end-of-stream drain. Neither test measures HDMI flips.


For seekable UHD AVC and HEVC titles, each pane tries to claim a resident decoder or allocate an independent queue at the coded dimensions. The driver can deny these requests. Check the decoder and frame counts for **each** pane after closing the grid. A software pane uses three HEVC or two AVC frame workers where supported. The AGC renderer acknowledges a submission only when its current texture matches that pane, picture version and dimensions. A busy ring retaining an old texture does not increment the count.
