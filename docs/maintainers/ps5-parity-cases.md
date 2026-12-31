# PS5 parity acceptance cases

Use these cases with the [implementation ledger](ps5-parity.md) and the [hardware test procedure](../../ps5/QUALIFICATION.md). Each row describes the expected experience or a decision to verify. A row’s presence does not indicate a passing test.

Start each run with the same media fixtures, profile, account permissions, display settings and focused item on both clients. Record the app revision, device, provider and observable result for each ID. Use **passed**, **different**, **blocked** or **untested**. For actions exclusive to another platform, record the agreed scope and the visible PS5 behavior. Keep account secrets and private media addresses out of evidence.

For a visual check, capture both clients at the same pixel dimensions, language and animation point. Use [the frame comparison tool](../../ps5/compare_tv.py) and preserve the original images. A matched still frame covers only that state. Verify controller transitions separately.

## Foundation

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| F01 | One screen system | Trace a title from Home, Search and a connected server. Each path must show the same title, options, player and return state. |
| F02 | Visual rules and drawing | Compare bounds, baselines, type, corner radii, accents and state transitions at 1080p and 2160p, including overscan compensation. |
| F03 | Back and exit | Open filters from a scrolled grid, then back out one step at a time. No unintended exit, jump or underlying player launcher. |
| F04 | Focus memory and controller events | Hold Cross on a Watchlist poster without also opening it. Back restores the same item after sorting, asynchronous refresh and returning from playback. |
| F05 | Rail order, visibility and current page | Compare first install, Steam-only, multiple same-name libraries, offline with files, active music and hidden tabs. Collapse More while focused inside it. |
| F06 | Stale current section | Select Podcasts, open a feed and reopen the rail. Check highlight and Back. Cancel Search without losing the previous selection. |
| F07 | Menus, dialogs and messages | Check destructive cancel, nested overlays, retry while loading, disabled actions and accessibility text. A failed request must never appear as an empty library. |
| F08 | Translated titles control navigation | Run the reproducer. Then reorder, remove and undo, restore focus and validate icons in every locale, including French and Arabic. |
| F09 | Localization coverage and accessibility | Test long German, Arabic RTL, CJK, 24-hour time, mixed-script provider names and largest text. Confirm logical focus order with motion disabled. |
| F10 | Loading and late responses | Delay a reply beyond Cancel, retry, account switch and exit. No stale data, duplicate actions or indefinite spinner. |

## Profiles and setup

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| A01 | Cold start and first run | Fresh storage → local profile → Home. Repeat with a slow server, rejected sign-in, offline download and a hidden startup destination. |
| A02 | Profile PIN at protected actions | Protected profile → each route via rail and shortcut → cancel, wrong PIN, correct PIN, then switch during prompt. A canceled deletion leaves the copy intact. |
| A03 | Saved Pick Undo crosses profiles | Remove a pick as A, switch to B, inspect Saved picks and try Undo. B must never see or write A’s title. Repeat after restart and failed switch. |
| A04 | Personal libraries and session teardown | Seed disjoint A and B content. Switch while music, download, recording, reader and room tasks run. Verify no cross-profile history, notifications, titles, grants or file loss. |
| A05 | Profile chooser and household | Switch between a local child and Plex Home member, cancel a PIN, revoke a shared connection, then return offline. Verify identity and focus each time. |
| A06 | Connection registry and server selection | Connect two Jellyfin servers and two Plex servers with colliding item keys. Reverse discovery order, rotate credentials, fail over and verify progress and art stay on the correct copy. |
| A07 | Plex TV linking and successful return | Verify phone QR approval and typed entry independently, expiry, regenerate, Cancel, zero/one/multiple servers and an approval arriving after exit. Check that a direct address survives profile switches without providing an account token to Discover. No second sign-in or manual rediscovery. |
| A08 | Jellyfin and Emby forms | Try a subpath, manual server, wrong password, Quick Connect expiry, retry and switch provider with pending authentication. |
| A09 | Pleazyng account and access | Test lifetime, gift, expired session, unavailable service and declined deletion. No unsupported purchase buttons or loss of local profiles. |
| A10 | Connectors and private routes | Open a media source, tracker, public directory and private-only origin. Disconnect the private route and verify recovery never silently uses a direct connection. |

## Home and discovery

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| H01 | Home shelves and merge rules | Use overlapping Plex and Jellyfin shows, a short Next Up, a collection and a slow source. Compare IDs, order and refresh after completing an episode. |
| H02 | Spotlight and card actions | Test missing art, watched rewatch, long text, no-motion, idle, focus return and a slow backdrop arriving after focus moved. |
| H03 | One title across servers | Two servers, same title, different cuts and resume times. Disconnect one, reselect the other and verify the correct item starts and updates. |
| H04 | Watchlist | Save the same movie locally and on a service. Remove one membership and verify the other survives. Repeat after losing the network. Try a remake with the same name and a different year. |
| H05 | Explore and catalog results | Open an unmatched and a matched film from two sources. Verify badges, fallback actions, pagination and retained scroll after return. |
| H06 | Find your next controls | Skip twice, close, reopen, press Back and inspect history. Repeat after save failure and profile switch. Compare to the default TV path. |
| H07 | Discovery sources and taste | Offer an offline book, expired catalog item, live program and hidden show. Reopening must revalidate access. No implicit play, request or purchase. |
| H08 | Saved picks comparison and voting | Compare three picks, run a private vote, cancel halfway, then finish. Verify previous voters’ decisions remain hidden. |

## Search and libraries

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| B01 | Global search | Type, move Right to results, Up to types, Back to keyboard and Back to rail. Edit without losing position. Check no results, slow and failed providers. |
| B02 | Search federation and duplicates | Query one actor, a same-name remake and a multi-copy title. Reverse server response order and verify stable placement and actions. |
| B03 | Pagination and filters | Use a library larger than the accepted window, filter for a late item and cross pages. Check counts, duplicates, sort and focus when a provider fails. |
| B04 | Library landing and tabs | From rail open Recommended, visit Browse, jump A–Z, open a title, Back to the same poster, Up to controls and Back to rail. |
| B05 | Library grouping and management | Hide the Home band but leave two movie libraries available. Fold and unfold copies, change primary and reboot. |
| B06 | Bulk actions and retry | Mark three items with one rejected write. Only the failure remains selected. Change profile mid-operation and confirm pending writes stop. |
| B07 | Folders, collections and playlists | Open home videos, play a folder, open a collection and reorder a playlist. Repeat with a read-only account and refresh. |
| B08 | Photos, albums and screensaver | Enter a mixed album, pan, play a video, return and wait for idle. Verify no private artwork on a locked profile or after switching. |

## Title pages and requests

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| T01 | Movie and catalog detail | Compare single, resumed, completed, missing and offline movies. Open More and close it without moving the page or losing focus. |
| T02 | Show → season → episode | Test 24 seasons with specials, one missing episode and a rewatch. Complete an episode and return to the correct updated row. |
| T03 | Cast, crew and related navigation | Two actors share a name. Open the correct biography, follow a credit into another library and back through both pages. |
| T04 | Metadata, extras and title integrations | Test owner and guest on the same title. Cancel an edit, open an extra, return, then inspect a region with no vendor result. |
| T05 | Requests inbox and detail | Test partially available, processing, pending, blocked, declined, failed and available results. Open an available book and an unavailable TV season. |
| T06 | Request submission | Request one missing season of a partially available show. Inspect the payload and status. A second click or delayed response must never request the whole show. |
| T07 | Seerr identity and setup | Connect from Services, request from Search, switch profiles, revoke access, then reconnect with a subpath. |
| T08 | Tracker and external service accounts | Link two trackers, change one rating, revoke a grant mid-playback and verify no duplication or cross-account update. |

## Video and subtitles

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| V01 | Choose copy, version, quality and tracks | Choose a lower-bitrate copy and commentary track, cancel, resume, then change version mid-play. Confirm timeline, subtitles and provider session. |
| V02 | Player overlay, pause and seek | Compare tap and hold seek, release, chapter boundaries, preview, sleep timer, auto-hide and Back. Verify the TV seek acceleration thresholds. |
| V03 | Episode continuity and completion | Skip intro, cancel Up next, retry a missing episode, finish the last episode and reopen the series. Submit exactly one completion per actual finish. |
| V04 | Resume and watched state across entry paths | Pause, close, reopen through Search and rewatch after marking watched. Compare position, audio restart, checkmark and remaining time on all views after external changes. |
| V05 | Playback errors, lifecycle and media info | Fail before first frame and mid-playback, change output, suspend and reconnect. No ghost audio, false completion, repeated purchase or duplicate player. |
| V06 | Audio and subtitle selection | Change language with one horizontal move, attach a track, preview style, reopen and start the next episode. Check remembered scope and cancel. |
| V07 | Subtitle timing and export | Test a constant delay and drifting subtitle, then replay, export and reopen. Edit a cue, undo, redo, save two versions and restore the older one. Check that a different profile cannot see either version. Attach the selected version on Plex, Jellyfin and Emby and verify language, forced and hearing-impaired flags. Refused server writes must keep the local correction. |
| V08 | Speech, translation and transcript review | Use a local clip. Generate, cancel, retry, translate, revise and revert, then seek a cue. Check privacy, memory and progress during playback. |
| V09 | Player tools and audio/video effects | Test every choice for effective value, preview, reset and restart. Disable incompatible effects with an explanation. Compare decoded and passthrough states. Step both ways over a keyframe on a variable-rate video, compare displayed timestamps and resume in sync. Check both boundaries and a failed server seek. Sweep 0.5× to 7× on stereo, 5.1 and 7.1, seek with a partial grain, return to normal, change title, and join a room. Check 50% and 200% zoom on both letterboxed and cropped material. Add, edit and remove peak and shelf filters, check each step size, cancel a draft and restore a profile backup. Verify a profile switch cannot carry over the filters. At end-of-video sleep, confirm a queued track and next episode stay stopped. |
| V10 | HDR, Dolby Vision and motion | On PS5 and Pro capture actual TV/HDMI mode and app diagnostics for SDR, HDR10, HDR10+ where available, P5/P7/P8 and incompatible displays. Test transitions and sustained 4K. |

## Live TV and shared playback

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| L01 | Guide and On now | Navigate across midnight and conflicting channel numbers. Tune and return to the same time and station. Check empty and partial EPG. |
| L02 | Live providers and channel organization | Add two IPTV lineups, reorder favorites, tune a locked duplicate-number channel, refresh XMLTV and play one VOD item with correct resume. |
| L03 | Live player and timeshift | Pause, wait for a sliding window, seek behind it and recover. Test delayed manifests, discontinuity, expired stream and rapid channel changes. |
| L04 | DVR and recording | Schedule one and a series, cancel one occurrence, then record a selected stream with no retyping. Test storage exhaustion, stream stall and app close. |
| L05 | Watch Together lobby and player | Host and guest on different servers. Try mismatched copies, sync, network interruption, transfer, kick, leave and end. Verify correct role and resume after reconnect. |
| L06 | Multiview sessions and input | Mix video, live, book and game. Change focus without moving locked audio. Promote and return, remove one source, then relaunch after server reorder. |
| L07 | Multiview under load | Run two and four independent 4K sources, AVC and Main10 mixed, one stalled source, focus changes, mute and return on both consoles. Preserve requested resolution. |

## Downloads and sources

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| D01 | Downloads screen and queue | Interrupt a large transfer, restart, change network and resume. Check correct file, space reporting, duplicate suppression and protected deletion. |
| D02 | Automatic downloads and quality | Change quality on a show with specials, sync twice, mark an episode watched and test retention without deleting another profile’s copy. |
| D03 | Offline and reconnect | Disconnect during playback and again during upload. Restart mid-file, resume with the same strong validator and compare the resulting bytes. Repeat with a replaced file of the same length, a weak validator and a changed account. Verify that a progress retry sends the latest reviewed position to the original server account. Try another profile and a different account on the same server. |
| D04 | Local, NAS and managed sources | Add each supported source, pick a subfolder, index, search, browse, reauthorize, remove and verify offline files remain with the owner. |
| D05 | Open media, transfers and sidecars | Open an expiring link, playlist, local video with NFO, external subtitle and unsupported protocol. Verify private URLs are absent from history and logs. |
| D06 | Cloud streams and add-ons | Link, import a subset, prepare two items, cancel one and restart. Play after URL renewal and verify source-specific resume without duplicate cards. |
| D07 | Remote book catalogs and lending | Test OPDS pagination and authentication, unavailable edition, expired loan, public link, official purchase site and downloaded file. Never label a handoff as a loan or owned file. |
| D08 | EPUB, text and PDF | Read a long illustrated EPUB and a PDF. Search across chapters, change layout, annotate, restart and resume the same semantic location. Test encrypted and oversized files. |
| D09 | Comics, manga and magazines | Use mixed page sizes and a right-to-left spread. Change mode mid-book, save a mark and reopen it offline on the correct page. |
| D10 | Audiobooks, progress and annotations | Rename or replace a file, resume mid-chapter, sync two conflicting positions, disconnect then delete a profile. Verify the correct copy and retained history. |

## Music, podcasts and karaoke

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| M01 | Music Home, artist and album | Open an album from Home, Search and an artist. Play disc two, leave Music and return via the rail without losing playback or focus. |
| M02 | Now playing, lyrics and queue | Advance across gapless tracks while browsing. Open lyrics, seek and reorder next. Close and restore without restarting the current track. |
| M03 | Music services, stations and sharing | Try artist search, a new station and a shared playlist. Deny edits, revoke an invitation, reconnect and verify correct ownership. Compare a whole Plex invitation with single-item revocation. Switch accounts or rename the playlist during confirmation, interrupt the acknowledgement, and verify that received playlists are read-only and scoped to their original server. |
| M04 | Sound, speakers and visualization | Move playback between two clients. Fail the transfer and keep the original active. Change a preset and verify persistence plus reduced motion. |
| M05 | Podcast discovery and subscriptions | Import duplicates, search the directory, follow a show, load old episodes and export with confirmation. Test a feed that requires renewed access. |
| M06 | Podcast listening and storage | Switch between stream and offline copy, follow a transcript cue and resume after restart. Retention must preserve pinned items. |
| M07 | Karaoke | Run a two-singer queue, join from a phone, cancel a song and recover the next turn. Test no microphone present. |

## Games and remote control

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| G01 | Games landing and detail | Save the same game on two hosts, disconnect the preferred host and choose the other. Return to the original filtered card after exit. |
| G02 | Moonlight and Steam sessions | Pair both without a gateway, reconnect after host sleep, change input owner and return to Games. Record requested vs actual video and audio modes. |
| G03 | Steam session and host availability | Test a restricted title, unavailable PC, competing session and denied takeover. Verify a failed attempt leaves existing host sessions intact. |
| G04 | Remote game catalog | Select a title available on two hosts. Disconnect the preferred host, choose the other and verify the session returns to the selected entry when it ends. |
| G05 | Companion Remote and deep links | Pair, deny a command, accept playback, revoke and attempt reconnection. Test a locked title and a stale link while another profile is active. |

## Settings

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| S00 | Settings shell and page hierarchy | Compare visible categories for an owner, protected profile and offline profile. Right enters the pane. Back unwinds to the original category then rail. |
| S01 | Profiles | Change the startup picker and a profile name. Reopen the app and verify the protected choice remains locked. |
| S02 | Servers | Edit a server path and hide one library. The rail, Home and Search must converge without a restart. |
| S03 | Playback | Change quality, motion and DV, restart and open the player. Compare the saved value, negotiated behavior and fallback display. |
| S04 | Audio and subtitles | Set two languages and custom subtitles, check a movie and series, override once, then reset and restart. |
| S05 | Home and sidebar | Change all three, switch profiles, reboot and check hidden destinations are absent from the sidebar but still reachable through their owner. |
| S06 | Appearance and accessibility | Apply an extreme theme and largest text. Recover a clipped screen with Back, reboot and compare settings and player surfaces. |
| S07 | Remote and buttons | Rebind a safe command, detect collision, restore defaults and unplug the controller during capture. Keep menu and game controls separate. |
| S08 | Live TV | Change a favorite and a recording default, then reopen Guide and the record dialog to confirm both changes. |
| S09 | Downloads | Remove a storage device or fill it, change quality, retry and verify the selected profile’s jobs and other copies are intact. |
| S10 | Services | Open one linked and one unlinked service from rail and Settings. Both entry points show the same state and return to the invoking control. |
| S11 | Parental controls | Unlock as A, switch to B immediately and open the same protected item from each shortcut. B must face the correct gate before playback. |
| S12 | Language | Change language on a nested page, reopen the rail, switch profiles and reset. Confirm endonyms, RTL, plurals and original titles. |
| S13 | Notifications | Introduce one new episode for A, poll twice, switch to B and return. Show it once for A only. |
| S14 | System, backup and reset | Round-trip between profiles, import an older backup, inject a failed write and restore from cloud. Verify unchanged credentials and no partial apply. |
| S15 | Help, logs and reports | Open a previous report, inspect redaction, cancel a draft and return. Verify nothing is sent automatically and no pairing code appears. |
| S16 | About and capabilities | Confirm every document is readable offline, correct version and supported modes appear, and Back returns to About. |

## Platform decisions and verification

| ID | Screen or flow | Acceptance check |
| --- | --- | --- |
| X01 | OS-only actions and other form factors | For each source action record direct port, equivalent input, supported handoff or owner-approved exclusion with reason. Never count a hidden control as implemented. |
| X02 | Store, vehicle, mobile and vendor integrations | Build a distribution-by-capability table. No dead actions, simulated purchases or implied voice support. Confirm role disclosure when using another device. |
| X03 | Other editions as a coverage check | For each sibling-specific task link a PS5 scenario or a documented decision. Review independent clients separately when their feature sets change. |
| X04 | Documentation drift | Check source, documentation and packaged settings agree on profile scope, button mapping, native support and qualification after each change. |
| X05 | Visual regression and route coverage | Compare the reference inventory, run the top journeys at both resolutions, attach per-state differences and require review of any visual tolerance or exception. |
| X06 | Console acceptance | Attach matching captures, timing and state logs. Re-run against the exact packaged revision and record each unverified outcome separately. |
