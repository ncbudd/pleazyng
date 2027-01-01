# Pleazyng on PS5

Choose **PS5 homebrew** to launch directly on the console. Choose **PS5 Linux** if you already use Linux on the console and want Pleazyng's full Flutter interface, desktop plug-ins and processing tools. Neither route requires a separate Pleazyng server.

The native homebrew client is being audited for parity with the Flutter
client. See the [PS5 parity ledger](ps5-parity.md) for scope and current gaps.

## Native homebrew

This experimental build targets PS5 and PS5 Pro consoles already set up to launch homebrew app modules. Build and archive checks run on Linux. Device qualification is outstanding.

**Install only the Pleazyng packages marked `PPSA98637`.** Discard earlier test downloads marked `PPSA99736`, which [another project reserved](https://prosperostore.net/app/PPSA99736/). Never overwrite a different application on your console. Renaming an old package leaves the wrong ID inside.

Before compiling, `ps5/check_title.py` compares the fixed ID against the [homebrew catalog](https://github.com/darkxex/ps5-homebrew-catalog/tree/main/apps), including reservations and shared IDs, and a [retail index](https://github.com/Ephellon/game-store-catalog/tree/main/ps5). The build stops on conflicts or incomplete results. Public indexes cannot cover private installs or guarantee a permanent allocation. A [community reservation](https://github.com/darkxex/ps5-homebrew-catalog/blob/main/docs/submitting.md#reserving-a-title-id) is a separate public submission. Until confirmed, an ownerless reservation is treated as a collision.

Get the **ps5-native** artifact from a successful [PS5 workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/build-ps5.yml) or use the [release files](https://github.com/snapetech-org/pleazyng/releases) for a version that includes PS5. The workflow artifact is an outer ZIP. Extract it first. Match the selected file's SHA-256 to the provenance record and, for a published version, the signed release checksum manifest.

| File | Use |
| --- | --- |
| `pleazyng-ps5-PPSA98637.ffpfsc` | For an image-capable launcher. Use the installed name `PPSA98637.ffpfsc` in the launcher's homebrew folder. |
| `pleazyng-ps5-PPSA98637.zip` | For a folder launcher. Extract the included `PPSA98637` directory alongside other homebrew titles. Keep the entire folder together, including `eboot.bin`, `moonlight.bin`, `steam.bin`, `sce_module`, `sce_sys` and `assets`. |
| `pleazyng-ps5-provenance.json` | Version, Pleazyng commit, pinned components, file hashes and build qualification. |
| `pleazyng-ps5-source.tar.gz` | Modified player, streaming client and UI sources, FFmpeg archive, notices, configuration and build instructions. You can skip this download when installing. |

Install **one** of the two formats. The game-category tile is called Pleazyng. Folder installations update by replacing the app folder when the player is closed. An image installation with the canonical name in a supported launcher directory can check GitHub for newer published Pleazyng releases. Review and accept the update before replacement. A workflow artifact alone is invisible to that updater.

Settings and server sessions live under `/data/pleazyng` when persistent storage is available. They are separate from EVO Player. Protect this directory as account data. Sign out before sharing the console. A temporary storage fallback can lose settings after exit.

**Profiles** supports optional four-digit PINs. A protected active profile opens
the profile chooser on startup. Choose profile at startup also enables the
chooser for unlocked profiles. Settings and download deletion require
separate PIN checks on protected profiles. Watchlist, Explore and Requests
share an approval until a different destination is selected. Playback and
channel locks are separate. Switching profiles clears approvals and undo
actions, leaves the room, stops active transfers and ends the local music
queue session. Playback settings, saved picks, Watchlist, recent searches,
reader bookmarks and progress, subscriptions, download rules, library layout,
music queues and saved Multiview arrangements follow the local profile.
The first active profile inherits the legacy library data. The original music
file belongs to the default profile. Downloaded media and the embedded
player’s recent file history still use console storage. Local profiles use
separate provider credentials for Plex, Jellyfin and Emby. Choosing a local
profile does not select a Plex Home user.

The persisted app language uses the existing 37 locale catalogs for matching static Hub, embedded-player UI-kit, player settings and RML page text. Dynamic media titles and provider text stay unchanged; missing or ambiguous phrases fall back to English.

The phone diagnostics page keeps playback details local. Opening a GitHub draft includes the selected category, app version and the text you entered. Issues are public. Review downloaded reports for server addresses, file names and other private information before attaching them.

### First play

1. On a new installation, choose a provider or **Continue without a server**. Select **Home** to continue watching or **Libraries → Media servers** to open the source picker. Select Plex, Jellyfin or Emby. Complete the service's pairing or sign-in flow. The **Live TV** and **Xtream** tiles open their own setup screens.
2. Press **Square** on Home to reopen the Pleazyng menu. Press **Triangle** to search connected servers. **Options → Files and sources** opens the file browser. Use **Connectors** for the complete provider picker.
3. Use the D-pad to move, Cross to select and Circle to go back. Play a title, select a subtitle or audio track and stop. Choose the title on Home to resume. Use **Options → Remove from recents** on a recent title to remove its local entry.

The embedded player's subtitle picker supports embedded tracks, downloaded
subtitles and local sidecars. It offers manual delay and subtitle-rate
correction, plus **Auto-Sync** for local files. Auto-Sync compares subtitle
timings against speech activity measured from the media audio and applies a
bounded delay/rate correction; it does not create a transcript or translate
dialogue. Remote playback is marked local-files-only for Auto-Sync. If analysis
cannot find a reliable match, use the manual controls. Check Auto-Sync progress,
cancellation, fallback and per-title track/sync persistence on console.

The native client uses the EVO media engine, its FFmpeg fallback and native controller interface. The console and connected display determine the actual decoder, audio route and HDR output. A tone-mapped Dolby Vision stream does not prove native Dolby Vision output or Profile 7 FEL playback.

In **Playback diagnostics → Dolby Vision Profile 7**, look for the number of unique pictures that used FEL reconstruction. **Playing**, **Last run** and **Rehearsal** refer to one presentation session. **App session** shows decoder totals across titles. A repeated refresh does not add a picture to the per-run count. Save measurements before starting another test. See the [FEL and timing checks](../../ps5/hdmi/vendor-path.md#check-timing-on-the-console) for verification.

### Sign in on a TV

Open **Connectors → Plex**. Scan the QR code with your phone or enter the four characters at [plex.tv/link](https://plex.tv/link). Both methods use the same short-lived PIN. The console checks approval every few seconds. Use Left and Right to choose **Get a new code** or **Other ways to connect**, then press Cross. Triangle replaces a code and Circle cancels. Expiry removes the PIN and QR code and focuses the retry action. A rejected request opens a retry screen. After approval, a provider with catalog support opens its library automatically. If the connector has no catalog, select it from Connectors.

**Plex server by address** is available from Welcome, Connectors and the Plex retry screen when signed out. Enter the HTTPS hostname and optional port, then use the server's existing access policy or enter a server token. The app checks the server ID and library access before saving to the current encrypted profile. Sign out to change the connection. Direct mode uses one server, has no Discover account and does not grant downloads. Server access requires a trusted certificate. Hosts behind a URL path prefix are not supported here.

**Jellyfin** accepts a server address including its base path, then offers Quick Connect. Press Square to switch to a password. **Emby** uses the server username and password. For an account without a password, cancel the keyboard and select **Passwordless user**. **Stremio** uses [link.stremio.com](https://link.stremio.com). **Test configured sources** runs a read-only request for the first catalog page and reports whether the source responded; sign in first when prompted. **Manage sources** provides discovery, editing, sign-out, manual add-ons, playlist files and the legacy provider picker. The Connectors screen also opens the remote book catalogs, Seerr, game pairing and the Pleazyng account.

For hardware verification, start from a signed-out console, request a replacement code, cancel during a poll and open the same connector again. Only the active code may link this installation. Approve it and confirm the intended server appears, persists across restart and disappears after sign-out. Record HTTP status or the visible error only. Never attach a code, session token or an unredacted URL.

### Controller guide

| Menu item | How to use it |
| --- | --- |
| Home | Press Up from the first shelf to browse the spotlight. Left from the first tile or Square opens the sidebar. L1 jumps to Home and R1 to Settings in the sidebar. Connected libraries appear under Libraries. Options opens Home layout, refresh and actions for the focused library item. Touchpad opens Watchlist by default. Use Left and Right to reorder shelves and Cross to hide or restore a row. |
| Find your next | Turn the deck with Left and Right or jump five with L1 and R1. Up and Down choose an action. Save, skip or hide a pick. Circle undoes the last skip, Triangle opens history and Options filters by Watch, Listen, Read or progress. Browse opens the server lists and Seerr. |
| Saved picks | Search, resume or remove a pick. Undo the last removal. Compare two or three titles or choose two to twelve for a private vote. A group of two to eight people passes the controller. Not tonight excludes a title. Among the remaining picks, the highest minimum rating wins, followed by total score and saved order. Ballots stay in memory only. |
| Search and Explore | Triangle in the sidebar opens Search. Use the on-screen keyboard and Options to submit, or Triangle for the system keyboard. Move Right past the keyboard to repeat a recent query. Options on a previous query removes it. On-screen search keeps results beside the editor. Left or Circle returns to typing. Right from results opens the full grid or list. Options exposes retry if a server fails. Use the D-pad in the poster grid, L1 and R1 to page through results and Triangle to switch between posters and a list. The console remembers the view. Select a result to browse a folder or open its title page. Left and Right move between actions. Available actions include play, resume, favorite, watched state, cast, similar titles and adding a pane. Explore opens catalog roots or Seerr. |
| Library and search results | Options → Select titles lists eligible videos on the filtered page. Select all or toggle individual copies. Mark watched and Mark unwatched show the count and progress reset warning before applying changes. Circle stops the remaining writes. An already sent update may still finish at the server. After a partial failure, only the failed copies remain selected. The next provider page inherits filters and sorting. |
| Episode folders | Options → Seasons and episodes groups a single series in the loaded folder. Specials come first. The episode menu preserves provider numbers even when some episodes are absent. |
| Title details | Compare sources lists matching copies already loaded in the current navigation history and Home shelves. Confirm the edition and progress before choosing. This does not search other libraries in the background. |
| Settings → Home and sidebar | Use Sidebar shortcuts to move optional destinations under More. Choose Restore sidebar to reset placement for this profile. Home, Search, Libraries, Profiles and Settings remain accessible. |
| Settings → Appearance | Toggle title logos, resolution badges, watched indicators and unwatched counts independently. Title art and badges use provider data when available. Use Language and accessibility → Advanced to hide or show the clock. |
| Settings → Live TV and DVR | Sources manages playlists, connected providers and recording. Channels opens the chosen lineup. Channel order sorts the Jellyfin and Emby channel list, favorites and guide by server order or by name in either direction. |
| Settings → Remote and buttons | Change what a button does assigns Search, Home options, Add to Multiview and Watchlist to Triangle, Options, L3 and Touchpad. Swaps and resets require confirmation. These assignments apply on Home only. |
| Settings → Audio and subtitles | Choose the preferred languages supported by the player, output channels, passthrough, upmix, volume boost and audio delay. Configure primary and secondary subtitle presentation separately. |
| Settings → Playback | Choose Best available or Last choice for videos with multiple versions. Choose version on a Plex, Jellyfin or Emby title lets you override this. Each profile keeps up to 64 recent version choices on the console. |
| Quality at home and away | Select Original or a limit from 320 kbps to 20 Mbps. Away inherits the home setting until changed. Plex discovery uses the connected route. Other endpoints use private addresses, local names and local domain suffixes. A server that cannot convert video can fall back to original quality, so the setting is not a strict data cap. |
| Settings → Playback | Set the next episode and intro switches. Use Left or Right to adjust forward and back intervals, or press Cross to choose between 5 and 120 seconds. Changing Intros and credits under Advanced sets both markers together again. |
| Settings → Playback → Advanced → Playback behavior | Choose resume, automatic next episode, intro and credits behavior, network buffer, frame-rate matching and stream selection. Available settings depend on the embedded player. |
| Libraries → Remote libraries | Open Jellyfin books through the signed-in HTTPS media server, or enter BookOrbit credentials for the current session. Enter an HTTPS address and the server key for Komga or Audiobookshelf, or open an OPDS Atom or OPDS 2 JSON catalog with an optional bearer token. Read Komga pages on demand. Compatible audio and book downloads appear in Downloads. |
| Multiview | Press L3 on a provider video or channel to pin it. Choose two to four provider items, direct video URLs, recent streams or local files. Select **Watch together**. Left and Right switch the highlighted pane and its sound. Cross opens that source through the main player. Circle closes the grid. |
| Video libraries | Plex, Jellyfin and Emby open on Recommended with Recently added and Top rated. Move to Browse, Collections, Playlists or Genres. Pause on a tab to load it or press Cross to open immediately. Touchpad searches the current library. Down returns to the last poster in a tab when it is still available. Circle returns to the tabs, then opens the sidebar. Back from the Search editor restores the previous section. More opens the library picker, layout and appearance. In list view or when a section is empty, press Up at the top for the library menu. |
| Jellyfin and Emby guide | Press Up from the first row to reach Watch, Record and More. Press Up again to reach the tabs, search and guide options. Use Circle to return to the grid. Up and Down follow the same time across channels. Left and Right move between programs and the channel. L1 and R1 move two hours, L2 and R2 move a day, Triangle returns to now. Options searches the loaded lineup, switches favorites, changes channel groups or jumps to a day. Select a future program to schedule it. |
| Podcasts | Search by name, host or Apple Podcasts link. Use Directory country to change the region. Browse without subscribing, search titles and notes, then use Options on an episode for notes, resume and offline controls. Import a public HTTPS OPML file or use pleazyng-podcasts.opml at the root of a USB drive. Preview the import before saving. Export includes public subscription URLs and names. |
| Watchlist sources | On a library title, choose Service watchlists and search a service. Verify the title and year before confirming. To view a full list, open Watchlist, then Options, or use the empty list action. Browse, search, add and remove Plex Discover and Trakt titles separately. Trakt uses the build’s public PLEAZYNG_TRAKT_CLIENT_ID when provided, or prompts for the client ID. Approve the device code on a phone. The console polls for approval on this screen. Choose Remember Trakt to keep the sign-in in encrypted profile storage. The app renews expiring tokens when Trakt provides a refresh token. Disconnect Trakt clears the saved sign-in. Jellyfin and Emby favorites stay with their server. |
| Services and accounts | Sign in with a phone for Simkl, MDBList or MyAnimeList. AniList needs an HTTPS relay you operate. The build can provide public client IDs with `PLEAZYNG_SIMKL_CLIENT_ID`, `PLEAZYNG_MDBLIST_CLIENT_ID` and `PLEAZYNG_MAL_CLIENT_ID`. Otherwise enter the public ID when prompted. Use Connect for an existing access token, including Hardcover. Remember sign-in stores tokens in this profile’s encrypted vault. |
| Service lists | Search from a service or open Service watchlists on a title. Check the match before adding it. Use a list entry to search your libraries, change status or confirm removal. Removing a Hardcover entry deletes its reading history. A changed Simkl, MyAnimeList or AniList entry can block removal. Reopen the list to see its latest status. |
| Server playlists | Use a title or song action to add to a new or existing playlist. Open a playlist and use item options to move or remove a specific occurrence. Move up and down across page boundaries or choose Move to beginning. Editing requires the original account and provider entry IDs. If another client has changed nearby entries, choose Refresh playlist before retrying. |
| Plex music sharing | Open a connected Plex music library and choose Shared playlists. Received playlists opens accepted shares for that server. Sharing invitations applies to whole Plex invitations, which can include non-music items. Server owners can use Playlist access to grant a live audio playlist to a Plex account or revoke just that playlist. Plex Home requires the administrator. If the response is lost, refresh before trying again. |
| OpenSubsonic | From Music, enter the HTTPS base URL and API key. Browse recent albums, search artists, albums or songs, play a server playlist, open favorites or start a station from a song. Choose Remember OpenSubsonic to save the API key in encrypted profile storage. Otherwise reconnect with the same key to play saved queue entries next time. Disconnect removes the saved key. From a song choose Add to server playlist. Complete server lists of up to 500 tracks support rename, reordering, removal of a single occurrence and visibility changes. Sharing makes a playlist visible to all server users. Creation follows the server’s default visibility. |
| Now Playing | Press Up from the controls to seek, or Down to choose an upcoming song. Open Queue to move a track with L1 or R1, remove another track with Square or jump with Cross. Choose More → Sleep timer for 15, 30 or 60 minutes, End of track or Off. Timed sleep continues when the queue advances. |
| Listening history | Open Music → Listening history. Move up to On this TV or Most played. Cross plays a track and Options opens queue and playlist actions. Clear asks for confirmation and affects only the local profile. From an owned Plex music library, use Everywhere to browse its server history. Select More to choose among multiple libraries. |
| Companion remote | Open Settings → Remote and buttons → Change what a button does → Companion remote. Choose the same account on the PS5 and phone. Use discovery or enter the console's address and port on the phone. Show pairing code displays the code for two minutes. Stop receiving preserves the pairing. Forget paired devices removes it. The receiver stays off after a restart. |
| Music Connect | Select the PS5 as the output on the connected phone to send a queue, or pull an active PS5 music queue from the phone. Both devices need access to the same catalog. The PS5 checks audio IDs before accepting up to 4,096 entries. Use a single supported backend per transfer. Local files, radio continuation and OpenSubsonic queues stay on their source. |
| History sync | With a paired Jellyfin or Emby user, open Listening history → More → Sync with the phone. Initiate a sync on the phone to pull the console's listens in the other direction. The console retains up to 1,500 entries per profile. Clearing local history leaves the phone's copy intact, so a later sync can restore those entries. |
| Server music | Open a music library for albums, artists, tracks, recent additions, most played and mixes. Use the queue to play or shuffle a selection. Music Home also offers local playlist copies and renaming. On a Jellyfin or Emby track choose Speakers to play now, queue or control playback on an active audio device for that user. Move playback resumes the current queue track on the receiver. Check playback retries confirmation if the receiver is slow. PS5 pauses only after the receiver reports the same track playing. |
| Watchlist and Saved picks | Cross opens the selected title. Hold Cross to review removal. Use Options for Undo, Watchlist filters and sorting, or Saved picks comparison and voting. Touchpad searches. Triangle switches the grid to a list. Artwork, years and watched status use loaded metadata. The two lists stay separate. |
| Seerr requests | On a connected server choose Requests, then Movies, TV shows, Ebooks or Audiobooks. Options filters status and quality on the current page, changes pages and refreshes status. Open a pending video request to review withdrawal. The server must confirm the same pending request, account, title and format. Book searches require a server with book support. |
| Subtitle editor | Press L3 → Advanced → Subtitle editor. Use Left and Right to choose a line or change its start or end by 0.1 s. Edit text with the keyboard, undo or redo, then save a version. Choose a version to restore, delete or attach to the current server video. Attach uses the selected saved version. Check language, forced and hearing-impaired flags, then confirm. A failed upload keeps the local copy. USB export writes the active track with its current timing. |
| Playback tools | Press L3 during playback. The More drawer shows automatic advance for recognizable episodes and queues. Advanced includes audio and subtitle tracks, chapters when available, file information, statistics and aspect ratio. Use Up and Down to choose a tool, Left and Right to adjust, Cross to apply, Square to reset and Circle to close. Go to moves by ten seconds. Under Advanced choose Frame step and press Left or Right to pause and move one frame. Reverse scans and seeks to the preceding decoded timestamp. It can take longer on remote sources. Resume with the regular playback control. Set a bookmark per profile and title or choose a loop start and end at least one second apart. Cross opens the speed, zoom and timer lists. The timer pauses after 5, 10, 15, 30, 45, 60, 90 or 120 minutes, or at the end before the next episode. Speed covers 0.5× to 7× on seekable decoded PCM. Zoom ranges from 50% to 200%. Go to, aspect, gain, Equalizer, bookmarks and repeat are under Advanced. In Equalizer adjust ten bands and preamp with Left or Right. Choose Flat, Restore saved settings or Save for this profile. Unsaved changes last for this item. Parametric EQ lets you combine up to 32 peak, low-shelf and high-shelf bands. Add a band, select its frequency, gain or Q and use Cross to change the adjustment step. Enable the correction and choose Save for this profile to apply it. Circle discards the draft. Parametric EQ settings travel with the profile backup. In Subtitle timing use Left and Right to browse lines. Cross jumps to the line, aligns a line to the current position or sets two sync points at least ten seconds apart to correct drift. Export writes a corrected external SRT to the first writable USB drive with a unique filename. Audio and subtitle delay and decoded volume boost apply immediately. Watch Together owns the timeline while bound. |
| Interrupted downloads | Downloads → Download queue → Unfinished downloads lists paused server files. For a Plex, Jellyfin or Emby original over 2 MiB, Circle pauses after the first saved block when the server supplies a strong ETag. Reopen the same item or use Resume download. PS5 verifies access, total size, file version and the first block before continuing. A changed file needs a fresh download. Discard partial copy removes only the unfinished data. Servers without strong validators use one-session transfers. |
| Sync playback | Open Downloads → Sync playback after playing a new Plex, Jellyfin or Emby download. Choose Sync all or a single update. Matching server snapshots allow an upload. If the server changed or the original position is unknown, compare both positions and choose the server, the PS5, or Decide later. Sync rechecks the server before applying a choice. In a batch, Skip for now keeps the current item pending and moves on. Retry checks whether an interrupted write reached the server. Stop sync keeps unfinished updates pending. Keep local only dismisses an update without changing the server. Failed sends remain pending. Removing a download removes its unsent update. Original files stay under the default profile. |
| Streaming controls | Set a requested bitrate for direct sessions independently of resolution. Map or disable individual buttons, swap sticks or triggers, adjust dead zones and camera sensitivity, invert camera Y, swap Cross and Circle or disable direct motion, light bar or touch forwarding. Vibration strength applies to direct connections. Console shortcuts use the original physical buttons. Touchpad + L3 suspends or resumes input while video continues. In a Multiview session use Touchpad + R3 instead, including while the game is fullscreen. Touchpad + Options disconnects. |
| Downloads | Use Left and Right across the action bar and Down to return to files. The queue refreshes as transfers advance. Filter each folder by Videos, Audio, Reading or In progress. Open Download queue to follow automatic transfers and waiting rules. Stop remaining transfers cancels the run and retains saved files and subscriptions. |
| Games | Up to eight recently played or favorite streaming shortcuts appear before connection actions. **Connect to Sunshine** pairs by PC address. **Connect to Steam** lists PCs on the local network. Both run inside Pleazyng. With one to three panes selected, use the corresponding Multiview entry. The gateway and standalone clients remain available as alternatives. |
| Requests | Enter the HTTPS base address, including any subpath, and your server API key. Use Trending or Search. Choose a title, select the missing seasons you want, review the selection and choose **Send request**. 4K checks the server configuration and account permissions. Advanced accounts can select a matching Sonarr or Radarr server. Requests lists recent status changes. |
| Podcasts | Subscribe to a public HTTPS RSS or Atom feed without query parameters. Reopen it to refresh episodes. Remove a subscription through **Manage feeds**. |
| Music and Audiobooks | In a local playlist or the play queue, use Right to move from actions to tracks and Left to return. Open the matching console folder or a USB drive, then choose an audio file. Recent playback supplies the resume position. |
| Books, Comics and Magazines | Open EPUB, PDF, TXT, CBZ, CBR or CB7 from the matching console folder or USB. Left and Right page through a book, Up and Down scroll text, L1 and R1 change chapters or comic pages and Triangle changes text size. Circle saves your position. Square toggles a bookmark and Options opens the reading menu. |
| Pleazyng account | Select Apple App Store or Google Play. Register, sign in, recover access, check lifetime access, pair a gift, change your password, replace the recovery code, revoke sessions or confirm account deletion. Make purchases through the store. |
| Settings → Help, About or Appearance → Accessibility | Help includes a read-only server test, a local activity log, reporting, settings reset and Controls and shortcuts. The report page provides a same-network phone link and saves current or previous-run reports to USB or Pleazyng storage. About shows the application ID, embedded player version, local diagnostics privacy and unfinished Dolby Vision HDMI status. Accessibility persists Default, Large and Larger text sizes across native Hub and embedded-player menus, Reduce motion, Reduce transparency and Stronger focus outline. Appearance persists System, 12-hour and 24-hour Home clock formats. |
| Settings → System → Settings backup | Export or restore portable Hub and embedded-player display, playback, subtitle and audio preferences at the root of a USB drive as `pleazyng-settings.json`. Import validates the complete file before applying it; earlier Hub-only backups remain supported. Credentials, parental controls, network/listener setup, history, subscriptions and saved media stay on this console. |
| Settings → Playback | Profile 7 uses automatic enhancement by default. Change it here and reopen the video. This page shows reconstructed and fallback frame counts and generated motion frames for the current app session. |
| Settings → Parental controls | Create a four-digit PIN to enable a maximum video rating and optional unrated-video blocking. Restricted playback asks for the PIN and allows protected videos for 15 minutes. IPTV, Xtream, Jellyfin and Emby channel details can each require a PIN; channel access lasts ten minutes when rating controls are off. Settings changes require the PIN; Lock now clears both access windows. Sign-in changes and sign-out lock access. |
| Settings → System → Player settings | Open the player's video, display, track, subtitle and audio options. Verify upscaling and motion smoothing on the intended console and display. |
| Settings → System → Restore default settings | Confirm to restore native Hub and embedded-player preferences. Account and provider sign-ins, parental controls, watch history, bookmarks, saved picks, subscriptions and saved media remain on the console. |

The reading menu supports numbered jumps, bookmarks and text search across chapters. On illustrated pages Triangle cycles fit, 1.5×, 2× and 3×. Pan with the D-pad and use L1 and R1 to turn pages while zoomed. The menu can reverse the Left and Right buttons for manga. EPUB chapters preserve reading order across reflowed text and embedded JPEG, PNG, WebP or BMP illustrations, including consecutive images and SVG image references. Use **Options → Chapter illustrations** to select an image. Search includes alternative text. Returning to an illustrated page restores its position and bookmarks. Encrypted publications are unsupported.

Local, USB and downloaded PDF files use a packaged PDFium module. The console renders one page at a time on a worker thread with a 3840-pixel long edge. PDF pages support the image controls, bookmarks, jumps and resume. Text search applies to reflowed books. Circle cancels loading and retains the last displayed page. The interpreter limits memory to 256 MiB and meters execution per page. It exposes no host files or network. PDFs over 160 MiB or 10,000 pages are rejected. A complex page can exceed the memory or execution budget even in a smaller document.

Komga and OPDS accept either a password or the appropriate token over HTTPS. Komga also has library, series, collection and ordered reading-list views. A local position takes precedence over the server's initial position. To change it, use **Options → Resume from Komga**. **Save to Komga** explicitly sends the displayed page and marks the book complete on its last page. Closing the reader only saves locally.

The console folders are `Music`, `Audiobooks`, `Books`, `Comics` and `Magazines` under the currently displayed storage root. Open a shelf once to create its local folder. The reader uses the EPUB spine for text, sorts comic pages numerically and reads JPEG, PNG, BMP and WebP images. The console uses unarr for RAR4 and 7z and libarchive for RAR5. Encrypted archives and large solid blocks remain unsupported. Use the Linux edition for unsupported providers or documents outside the native reader limits.

In Multiview, use Triangle to switch between side by side and floating. Tap the touchpad to fill the screen with the selected pane while the others stay connected. Circle returns to the previous layout. Cross opens the regular player at the selected pane’s current position for seekable media and closes the other streams. Home, Find Your Next and title details pass the provider’s resume point to Multiview. Other selections use local playback history when available. Explicitly live sources, streams without a finite duration and non-seekable streams stay on their own timeline. In side-by-side mode L3 swaps the focused pane with the next one. In floating mode use R1 to move the insets between corners or press L3 to adjust the stack. Move it with the D-pad, resize with L1 or R1 and press Cross to finish. Audio-only sources show their waveform when audible.

Sound follows focus. Square pins one pane. Move to a second pane and press L1 to hear both. Press L1 again on either to remove the second source, or Square to follow focus again. L2 and R2 change the focused pane's volume in 10% steps. R3 mutes the mix. Options saves a layout of Plex, Jellyfin or Emby media IDs and closes the view. Choose Restore layout, then Watch together to reconnect. The console saves provider references, pane order, placement, audio selections and volume levels. Direct URLs, resolved streams and game credentials are excluded. Forget saved layout removes the snapshot.

To watch or listen while reading, select one to three sources in Multiview, open a book, comic, magazine or PDF, then choose **Options → Read with Multiview**. L3 cycles the selected pane, R3 mutes and Touchpad switches the media between the left and right side. Page turns, zoom, search and bookmarks remain available. Circle closes the streams first and leaves the publication open. The reading menu also has layout, audio pinning and mixing controls. L2 and R2 adjust volume.

With a game active, hold Touchpad and press Square for layout, Up to move the insets, Right to lock the sound, Left to mix, L2 or R2 to change volume, or Down to mute. Hold Touchpad while using L3, the D-pad and L1 or R1 to position the floating panes. Press Touchpad and Cross to finish. Release local controls before using those buttons or triggers in the game again.

Multiview tries the native decoder for eligible seekable UHD feeds. It can reopen the stream through FFmpeg at the last playback position if the native decoder fails. Each pane keeps the source dimensions through 4096 × 2160.

The grid uses SDR textures. Each pane pairs its own Profile 7 enhancement pictures by timestamp and clears pending pairs on seek. A matched FEL picture uses its residual and RPU colour matrices. MEL and Profile 8 can use the single-layer mapping. Without a usable RPU, a compatible base retains its own transfer (PQ, HLG or SDR). The renderer maps PQ and HLG to linear light, converts wide gamut to Rec. 709 primaries, applies a luminance shoulder and encodes sRGB before quantization. This is a local SDR preview. It makes no Dolby HDMI mode request. Press Cross to use the main player's display path.

Check the four combinations of native and software decoding with FEL enabled and disabled. Include split tracks, missing RPUs, an HLG clip, an SDR-compatible clip and a seek while an enhancement frame is pending. Compare the first displayed frame after the seek to a fresh open at that position.

The UI uploads a source-size RGBA texture per video or game and fits each texture directly into its final pane. Each stream reuses up to four textures after the GPU retirement interval. The renderer requests dedicated GPU memory for RGBA textures of 2 MiB or more to leave room for menus and text in the shared pool. Four 1080p feeds can occupy 128 MiB in mapped textures and four 4K feeds can occupy 512 MiB, excluding the decoders and CPU frames. The alternate image renderer composites at the active display size. Grid, floating and book layouts share the same feeds. The logical layout uses 1920 × 1080 coordinates. The panel and runtime determine the physical output. Each stream follows its own clock, converts the next picture during display and skips late pictures to catch up. At normal end of file, the decoder drains delayed frames before reporting completion. Inactive tracks keep their audio decoder history warm. The audio port mixes up to two selected stereo sources at 48 kHz using separate queues and per-pane levels. The provider resolves each saved reference at playback time and ranks compatible direct renditions by pixel count, then considers server fallbacks. Plex Direct Play previews use the provider token for verified HTTPS requests to a known-size library part. Each pane requests up to 2 MiB at a time. The server must support byte ranges. Redirects, external media references and nested playlists are disabled for these files. Other previews accept a user agent and skip choices requiring extra headers, a nested resolver or a new login. The main player retains its own decode and display path. Four simultaneous streams and audio sync need console measurements.

The Pleazyng session and Seerr key are held in memory. A game client switch drops them. Use **Sign out** before switching to revoke a Pleazyng session on the server. Authenticated requests require a trusted certificate and refuse redirects. The library file stores the Seerr address, public subscriptions, file paths and reader positions. Existing player history may contain playback links. Use public addresses for subscriptions and direct streams.

### Native and Linux scope

The native build follows the sidebar order from `lib/ng/tv/shell/ng_rail_entries.dart`, validates routes and startup choices against `lib/navigation/navigation_tabs.dart` and pulls colors, geometry, focus and motion constants from the TV app's NgObsidian and NgTokens. Home combines recents and saved picks with Plex, Jellyfin and Emby shelves. The spotlight follows focus and uses the TV app’s idle delay, rotation interval and cycle count. Catalogs display two rows of eight cards, with playback progress, watched and favorite badges. Only visible cards request HTTPS artwork, with at most two requests in flight. The gallery retains the supplied pixel dimensions up to 12 megapixels and 6 MiB of encoded data per image. Title pages show available server metadata, live listings, resume progress and selected HTTPS artwork. Watched status and favorite changes are sent to the source only when it advertises those actions. Square opens the rail over library pages and Right restores the previous cursor. Settings → Home and sidebar → Startup section selects the initial destination. Home starts with the rail collapsed. Multiview and account shortcuts precede Settings. The renderer and media engine are console-specific. The Linux edition runs the Flutter interface, libmpv and desktop media tools. Test the two editions separately.

Find your next interleaves Next Up, Continue Watching, Recently Added and Favorites with audio and reading files directly inside the console’s managed folders. The deck keeps the current title selected when a server completes a request. Hidden and skipped items remain excluded until restored. Saved picks, filters and decisions are local to this console. Browser search and USB folders remain available through Libraries.

New Plex media references include the server identifier and rating key. During verification, reverse the order of two servers with overlapping keys and confirm that a restored Multiview layout still opens the original items. Test a cold restore before visiting Home. Older numeric references remain readable but carry no server identity. Recreate those saved layouts if the server order changes.

Plex uses the account’s discovered servers for search and the Continue Watching, On Deck and Recently Added feeds. The media and playback parsers request XML. Test a title with several editions and confirm that the highest resolution appears first. Test scrobble and unscrobble on a disposable library item. Verify a second server can fail without removing the first server’s results. Plex artwork requests use the matching server’s authorization header only on its HTTPS metadata path. Jellyfin and Emby artwork requests omit server rescaling parameters. JPEG, PNG, BMP and WebP artwork uses the same decode limits.

The native Main10 and FFmpeg software paths both accept single-track HEVC packets with type 63 enhancement NAL units. Each pairs decoded frames by timestamp, maps the base layer using polynomial or MMR metadata, applies the linear dead-zone residual and passes 10-bit PQ data to the player. Missing, corrupt or incompatible frames use the base layer. The demuxer also joins a separate full-size or half-size HEVC track when it is explicitly flagged as a Profile 7 enhancement layer with RPU, the base track is unambiguous and timestamps match exactly. It preserves the original base decode order, limits lookahead to 12 packets per layer with a 32 MiB read-ahead threshold, and clears pending pairs on seeks. Untagged second tracks and multi-program inputs stay separate. Confirm real-disc compatibility, sustained frame rate and HDMI signalling on hardware.

Choose **Motion smoothing → Neural** in player settings to enable interpolation. The default is Off. Both the native and FFmpeg decoders interpolate after Profile 7 processing. At roughly 20–30 fps the player accepts 8-bit and 10-bit 4:2:0 planar or semiplanar frames through 4096 × 2160. The size limit describes accepted input. Sustained throughput depends on the console, decoder and stream. The player retains the original precision and transfer function and skips midpoints when the Dolby colour transform or peak metadata changes. A trained confidence network weights each block against stationary prediction.

**ANVIL-S** and **ANVIL-M** add 36 and 46 convolution layers respectively to the SDR path on AVX2/FMA3 CPUs. Both run at source resolution with reflective edge padding and cropping. The filter advances in 64-row batches across the full width, using a single batch for graphs up to 256 × 160. Each layer evaluates each row once. A per-layer ring retains live results across batches until every convolution and skip connection has read them. Zero padding applies only at feature boundaries. Both S and M models produce one correction per source pixel. The player applies bounded residuals at the source bit depth. Full-model CPU inference can take seconds per frame without a deadline. During playback the filter checks the source-frame budget between rows and layers, keeps the confidence midpoint when it stops early and waits 24 eligible midpoints before trying that model again. Allocation, an active row and applying the finished correction can still exceed the budget. Choose Neural for the confidence network alone. PQ, HLG and BT.2020 use the confidence network to keep the original transfer and gamut. The embedded player includes the pinned OpenAGC runtime and direct Prospero compute queue for ANVIL-S, ANVIL-M and ANVIL-Compact; Fast mode remains available for S and M. The packaged game app does not use payload-CRT kernel helpers or change process credentials; opening `/dev/gc` is the runtime capability check, and failure keeps CPU inference active. One process-wide pthread compatibility mutex serializes OpenAGC memory and Prospero-driver operations around the VM calls. The PS5 and PS5 Pro Linux cross-build and staged package verification passed in [private build run 53051477910](https://github.com/snapetech-org/pleazyng/actions/runs/53051477910). Physical PS5 shader output and sustained timing remain unqualified.

**ANVIL-S Fast** and **ANVIL-M Fast** are separate saved choices. They use the same weights on smaller, motion-aligned images. On a 3840 × 2160 SDR source, the player computes motion at source resolution, starts with a 240 × 144 padded graph and expands its correction over the 4K midpoint. After a deadline miss, it halves both inference dimensions, down to 64 × 48 after padding, to reduce inference cost while retaining full-resolution motion. After 120 timely applied corrections it restores one size step. Lower inference sizes can lose more fine detail. Playback diagnostics report source and model sizes separately. Fast also waits after a missed deadline; repeated misses double the wait up to 24 eligible midpoints.

**ANVIL-Compact** is a separate full-resolution choice built from the upstream D-unet-s-nomv capacity-sweep checkpoint (129K parameters). It appears in PS5 Settings → Video and HDR → Motion smoothing, keeps source-resolution inference and does not use the Fast downscaling path. Its basic-prealignment checkpoint differs from the smoothed-prealignment S/M checkpoints, so matching quality is not claimed. CPU references, GPU layout coverage and generic host command validation are included; its 4K timing and physical PS5 behavior remain unqualified.

Settings → Playback shows generated midpoints and the subset refined by the selected ANVIL model. Missing weights or an allocation failure leave the confidence prediction intact. Sustained overruns of the confidence path temporarily suspend interpolation. Test counts, cadence and A/V sync on a console. Scene cuts, discontinuities and unsupported frames skip interpolation. The build checks all three pinned ONNX graphs and packed weights, checks the row schedule at every padded height through 2160, compares output to independent 1080p and 4K reference values and includes all representations in the source archive. Regenerate the confidence weights with `python3 ps5/train_motion.py` using NumPy and scikit-learn on the development host.

### Sony OS 4K HDMI test bars

Open Settings → Playback → Advanced → Playback diagnostics → 4K HDMI test bars.
Use fixed 2160p24 or 2160p60 in SDR, full RGB8, with refresh matching and
ALLM off. The connected display must advertise Standard Dolby Vision.
Choose **Show for 30 seconds**. Circle cancels. Save the diagnostic report.
The console sends a packed test picture. It supplies no Dolby vendor
InfoFrame. With a direct TV connection expect a distorted image.
A retired flip or a TV mode badge alone cannot verify pixel integrity.

On a separate measurement host, use Python 3.10+ to check lossless active
video (3840 × 2160 RGB24, top row first, no blanking or stride padding).
This is the fixed pattern only. A matching steady picture is required.
For a downstream capture, optionally include both measured InfoFrames
from a matching refresh as hex, including headers and checksums.

```sh
python3 -B scripts/ps5_hdmi_capture.py --capture bars.rgb
python3 -B scripts/ps5_hdmi_capture.py --capture bars.rgb --avi "$AVI" --vsif "$VSIF"
```

For a finite stream, pipe the analyzer output into the same command with
`--capture -`. End at a frame boundary. The checker keeps one raster.
To compare the video against the Sony OS export, let the timer end and
save measurements. Include both initial and steady pictures. Supply
the measured input AVI alone when the inline adapter is absent.

```sh
python3 -B scripts/ps5_hdmi_capture.py --capture bars.rgb --report pleazyng-playback.json --avi "$AVI"
```

Check that the exported timing, both pre-tiling CRCs and completed
test agree with the capture. Repeated refreshes can outnumber retired
flips. Verify packet continuity and display mode separately.

#### Optional inline packet test

An external HDMI instrument can supply the missing packet for a short
fixed-pattern experiment. The serial commands follow the original
[Vertex](https://www.hdfury.com/docs/HDfuryVertex.pdf#page=48) and
[Integral 2](https://www.hdfury.com/docs/HDfuryIntegral2.pdf#page=51)
manuals. This path has been exercised against a serial emulator only.
It does not enable movie output. Leave scaling, colour conversion, OSD,
packet overrides and suppression off. Check for conflicting HDR and
vendor packets independently. Keep the controls within reach. An
override may persist through a power cycle if communication is lost.

1. Connect a lossless analyzer upstream of the instrument and the TV
   downstream. On a POSIX host, verify the instrument and its existing
   settings with the read-only command below. An unknown reply stops the
   test. Use the same unit throughout.
2. Set `AVI` to the measured input AVI hex. Start a live analyzer feed
   through a named pipe, here `/tmp/ps5-live.rgb`. The capture must be
   fresh, frame-aligned and unbuffered, include the first scene-reset
   picture and deliver at least two samples per second. Never replay a
   file into the live controller. A pipe cannot prove sample provenance.
3. Run the second command, wait for “Waiting for 4K HDMI test bars” and
   select **Show for 30 seconds** within 45 seconds. Leave the pattern up
   until the host confirms restoration. To stop early, press Ctrl+C on
   the host first. The controller checks the reset picture, three steady
   samples, unchanged settings and a fourth steady sample before enabling
   the custom packet for about six seconds.
4. Record the downstream AVI, Dolby VSIF, raw RGB and TV mode during
   the test and after restoration. Verify that the eight steps are neutral
   and the display returns to normal. A successful serial readback only
   confirms instrument settings. Check every refresh for continuity.

```sh
python3 -B scripts/ps5_hdmi_capture.py --inspect --port /dev/ttyUSB0
python3 -B scripts/ps5_hdmi_capture.py --run-bars --port /dev/ttyUSB0 --avi "$AVI" < /tmp/ps5-live.rgb
```

If restoration is unconfirmed, turn Custom VSI off on the instrument.
Keep `ps5-vsi-recovery.json`. Reconnect the same unit and run the
following from the original directory. Recheck the saved string and
ensure Custom VSI is off before normal use.

```sh
python3 -B scripts/ps5_hdmi_capture.py --recover --port /dev/ttyUSB0
```

### Embedded game sessions

Open **Games → Connect to Sunshine** and enter the hostname or IPv4 address of your PC. Include the HTTP port if it differs from 47989. Enter the displayed PIN in Sunshine. Select an app or resume the running one. Pleazyng leaves any other running app alone. A changed certificate stops the connection. Check the PC before pairing again.

For Steam, enable Remote Play, open **Games → Connect to Steam** and select a discovered PC. Enter the displayed code in Steam if prompted. The Steam and Sunshine clients use the same Pleazyng renderer and audio queue as other embedded streams. New setups request 3840 × 2160 at 60 fps with HEVC or H.264 and 48 kHz stereo Opus. Games offers 2160p, 1440p, 1080p and 720p plus separate 30, 60 and 120 fps requests and an AVC-only option. Older saved quality settings carry forward. The host can send a different size or rate. The overlay reports the delivered dimensions and active decoder. Both direct clients try the player's native AVC and HEVC decoder for compatible Annex B streams. Game sessions present the next available surface immediately. Movies retain their normal presentation order. If the codec slot is busy or unsupported, FFmpeg handles the same negotiated stream. On a native decoding error or a prolonged stall, the client requests a new keyframe for software recovery without renegotiating size or frame rate. Host tests exercise simulated NV12 and planar surfaces and real 4K software recovery. Actual decoder availability, sustained throughput, controller latency and host negotiation require paired hardware tests. Both direct clients map sticks, buttons, triggers, two touch contacts, requested motion samples, vibration and light bar commands. Touchpad combinations are reserved for local Multiview and exit controls. Adaptive trigger effects remain outside this path.

The server name and quality preference are saved with the library. Protect the device pairing material in the private game-hosts folder under the Pleazyng data directory. A direct session needs no gateway. Press Circle during setup to cancel. Touchpad and Options disconnect from a running game and keep Pleazyng open.

#### Optional gateway

Use the paired Pleazyng `server/cmd/steam-player` gateway with a trusted HTTPS origin, `STEAM_PLAYER_ROKU_FFMPEG` and the worker for the chosen protocol. Enter the server origin and 64-character gateway key on the console. The client exchanges the key for a temporary session and negotiates H.264, analog sticks, triggers and optional 48 kHz stereo. With the matching gateway, Pleazyng decodes the host's Annex B stream on console at source size through 4096 × 2160. The gateway sends up to six consecutive access units per response, retains at most 24 unacknowledged units or 16 MiB, and stops a stalled stream before losing reference pictures. Only the newest decoded image in a batch is displayed. If the server cannot send the original bitstream, the console ends the session. **Legacy gateway fallback** explicitly allows lower-resolution JPEG for older servers until app exit. Roku retains its existing resolution. The streaming credentials stay in memory. No live gateway was deployed as part of this build.

Press Touchpad and Options together to end the game. In game multiview, hold Touchpad and press Triangle to switch between fullscreen and the grid. Hold Touchpad and press L1 or R1 to change focus. Audio follows focus unless pinned. The game keeps the controller. Test input latency, audio timing, session cleanup and reconnection with a paired host. The gateway route adds network and encoding latency. The bundled direct clients remain available without a gateway.

## PS5 Linux

For pre-release testing, [the Linux validation workflow](https://github.com/snapetech-org/pleazyng/actions/workflows/ps5-linux.yml) builds the portable x64 client and runs the layout checks in separate desktop and console sessions. Extract the outer `ps5-linux` workflow ZIP and check the tarball against `SHA256SUMS.txt`. The console archive excludes the Intel GPU and NPU plugins and NVIDIA-specific GStreamer components. CPU inference, WebGPU, software video and the full Linux media tools stay available. Packaging compares every retained file with the desktop build and preserves shared libraries as hard links. The regular desktop x64 tarball stays unchanged.

Extract `pleazyng-ps5-linux-x64.tar.xz`. Start `./pleazyng-ps5.sh` in that folder from your graphical Linux session. It selects the TV home layout and fullscreen for that launch while retaining Linux rendering and gamepad handling. The normal `./pleazyng.sh` entry point keeps the user's desktop preferences. No additional runtime download is required. This tarball runs inside Linux, outside the PS5 home screen.

### PS5 Linux HDMI test

Use the PS5 Linux archive with a [supported HDMI kernel](../../ps5/hdmi/README.md)
and a Wayland compositor that offers the console output for DRM leasing.
The main desktop display often has no lease offer. A TV listing Dolby Vision
in its EDID alone is insufficient. Run from the extracted folder.

```sh
./pleazyng-ps5.sh --check-dolby-vision
```

This reads the compositor's actual offers and checks the driver and sink
without requesting the display. Look for `PS5_HDMI_DV_STANDARD` or the
PS5 Pro `DVBRIDGE_DV_STANDARD_LAB` path. If there are multiple candidates,
set `PLEAZYNG_STANDARD_DV_CONNECTOR` to the exact offered name for both
commands. Duplicate names are ambiguous. Forced SDR disables the test.

With an eligible display, start your HDMI capture if available, then run

```sh
./pleazyng-ps5.sh --test-dolby-vision
```

This command takes a temporary lease, selects an advertised 3840 × 2160
timing for 23.976 fps and submits a silent Standard DV test pattern. It uses
the app's carrier packer and atomic HDMI presenter independently of media
decoding. Look for the TV's Dolby Vision indicator and eight stationary
grey bars from dark to light. The second picture clears the scene refresh.
After a 12-second hold the app checks a third flip, disables output and
releases the lease. Ctrl+C requests early cleanup.

Exit 0 means discovery succeeded for the first command, or all three kernel
confirmations and cleanup succeeded for the second. Exit 2 indicates a
discovery or selection problem. Exit 3 indicates a failed lease, interrupted
test, presentation or cleanup error. Record the TV mode separately. A driver
confirmation cannot verify VSIF transmission, pixel integrity or movie playback.
For the Sony OS package use [Playback diagnostics](../../ps5/hdmi/vendor-path.md#test-a-single-carrier-on-sony-os).

#### PS5 Linux with one TV

If your only TV is never offered, log out of the graphical desktop and
use a local text console as your normal user. Install labwc with the
`--session` option and DRM support (0.8.3 or later) and GNU coreutils.
This [compositor offers desktop outputs for leasing](https://github.com/labwc/labwc/blob/master/src/output.c).
Run the test first, then launch the full app separately.

```sh
./pleazyng-ps5.sh --console-dolby-vision
./pleazyng-ps5.sh --console-player
```

The first command starts a temporary labwc session, checks the display,
shows the bars only on successful discovery and prints the log on exit.
The second runs the regular full-screen player until you quit. Its normal
HDR settings and fallback still apply. Each session has its own temporary
configuration. The player still needs the PS5 driver, TV support and a
granted display lease. Do not run these options through SSH or sudo.

The signal test can also run without Flutter. With C and C++17 compilers,
pkg-config and development files for libdrm and Wayland, build the checker
in an empty directory next to a copy of the launcher.

```sh
kit=$(mktemp -d)
linux/packaging/build-ps5-check.sh "$kit/pleazyng-ps5-check"
install -m755 linux/packaging/pleazyng-ps5.sh "$kit/"
"$kit/pleazyng-ps5.sh" --console-dolby-vision
```

## Building and verification

Use Linux x86-64 with Docker, Git, Python 3.11 or newer, Node.js 20 or newer, g++, curl, ImageMagick, pkg-config, FFmpeg and development headers for zlib, libxml2, libavcodec, libavformat, libavutil, libswresample and libswscale. Use a clean checkout. Run from the repository root.

```sh
bash ps5/test.sh
version=$(python3 scripts/pubspec_version.py pubspec.yaml)
bash ps5/build.sh "${version%%+*}" "$PWD/ps5/build"
python3 ps5/release.py verify ps5/build "${version%%+*}" "$(git rev-parse HEAD)"
```

The standalone workflow runs for native source changes on main and supports manual dispatch. It builds with read-only repository permission. The full release workflow uses the validated product commit and version. It downloads this run's packages, rechecks the build record and required content, attests each output and includes the files in the global checksum and size manifests. A failed or absent native build blocks fresh publication. Apple-only append operations leave an existing published release intact.

The source distribution includes the prepared player tree. From the extracted source root, run `python3 -B pleazyng/ps5/streaming.py player` to stage the exact client releases. Use the prepared player's Dockerfile and the same FFmpeg and app-module commands as `pleazyng/ps5/build.sh` on a Linux host matching the container's user ID. Network access is needed for pinned dependencies. The source archives for both streaming clients are in `streaming/`. The player tree is already patched. Reapplying the patch is unnecessary.

### Console acceptance

Record the package SHA-256, console model, firmware, launcher, display and receiver for every run. An outstanding row stays unverified.

| Check | Pass condition |
| --- | --- |
| Base and Pro | Tile launches, focus moves correctly, exit and relaunch succeed. |
| Persistence | Sign in, relaunch, disconnect and sign out. Separate app data and existing EVO installs stay intact. |
| Library | Each shortcut opens the correct setup or server. Triangle switches both ways. Resume, removal, next episode and server progress agree. |
| Streams | Validate 1080p AVC, 4K HEVC Main 10, HDR10, unsupported codec fallback, seek, A/V sync, subtitles and track changes. Record the actual output. |
| Subtitle timing | On a local file, try embedded and external subtitle tracks, Auto-Sync progress and cancellation, and manual delay/rate correction after an uncertain match. Reopen the title and verify the selected track and correction. Confirm network playback reports the local-file restriction. |
| TV and network | Test M3U, Xtream, guide loading, channel changes, dropped connections, local storage and network shares. |
| Multiview | Switch between independent feeds with distinguishable sound, close during connection, reopen, resume an in-progress title and promote it to fullscreen. Confirm live channels stay live and seekable titles continue from the selected pane. Check audio sync and memory. |
| Games | Test each client from both ZIP and image installations. Pair, stream video and audio, record the delivered dimensions and decoder, use the controller, quit and relaunch Pleazyng. Retry with the native slot busy and compare frame dimensions on FFmpeg. Confirm the single title and its data remain intact. |
| Books and audio | Navigate a multi-chapter EPUB, multi-page PDF, large CBZ and TXT book, save on exit, relaunch, resume an M4B and play a podcast episode. |
| Account and Seerr | Verify keyboard privacy, sign-in, access status and sign-out. Cancel and then confirm one test request. Confirm bad credentials and redirects are refused. |
| Parental controls | Enable with a PIN; verify unrated and above-limit local and server videos require it, allowed ratings and audio do not, and settings changes require a PIN. Lock an IPTV, Xtream, Jellyfin and Emby channel; verify tuning from its detail page, Multiview, saved picks, recent playback and Watch Together requires the PIN. Verify wrong PIN and cancellation do not tune, lock state survives relaunch, disabling rating controls retains locked-channel protection, and Lock now clears both access windows. |
| Settings backup | Export to USB, change several display/Home/stream settings, restore and verify they return. Confirm malformed, oversized, unsupported-version and symbolic-link files are rejected without changing current settings. Check account, parental, history and media data are unchanged. |
| Updates | Check cancelled and damaged downloads preserve the old image. Confirm a valid update retains settings. |
| Linux | Test TV focus and fullscreen, controller mapping, HDMI audio and actual libmpv hardware decoding. Confirm a later desktop launch retains existing preferences. |

## Upstream sources

- [@edde746](https://github.com/edde746) contributed the upstream [Plezy settings page and reset workflow](https://github.com/edde746/plezy/commit/19ab6a21b9b92b4c0d866a0e88c35277bf46df7f). Pleazyng independently adapted the confirmed reset for native PS5 Hub and embedded-player preferences while preserving sign-ins, parental controls and personal media data. The source record is in [`UPSTREAM_ATTRIBUTION.md`](../../UPSTREAM_ATTRIBUTION.md).
- [@enigmaticrex](https://github.com/enigmaticrex) authored the upstream [EVO Player v0.14.5 release commit](https://github.com/sainsaji/EVO-PLAYER-PS5/commit/3d7804bf9cd7b08857f9b75057950193ef70df48) in [@sainsaji's project](https://github.com/sainsaji/EVO-PLAYER-PS5). The pinned engine supplies the redacted report writer, previous-run report and local phone report endpoint. Pleazyng independently surfaced these through native Help and kept report saving and sharing user-directed. EVO Player identifies [ProsperoPlayer by @KINGDKAK](https://github.com/KINGDKAK/ProsperoPlayer) as its upstream basis; Pleazyng does not claim a separate direct import.
- [@enigmaticrex](https://github.com/enigmaticrex) authored the pinned [PS5 Homebrew UI revision](https://github.com/sainsaji/ps5-homebrew-ui/commit/47f4b9868c33264716b2e92922b0d2c9d0f2ab0f). Pleazyng independently integrated its reusable components and retains the original notices in [`ps5/NOTICE`](../../ps5/NOTICE).
- [@NihilDigit](https://github.com/NihilDigit) contributed the upstream [ANVIL reproduction code](https://github.com/NihilDigit/anvil/commit/f701fd9b01b9fbb20822637b5d82cac626079e5f) and pinned [ANVIL model revision](https://huggingface.co/NihilDigit/anvil/commit/fa97e30f6aabe897bd4f6f82d971ad607f5d61fa). Pleazyng independently integrated ANVIL-S, ANVIL-M and the D-unet-s-nomv capacity-sweep model for the PS5 neural motion experiment and verifies the packaged graphs and weights against reference samples. The compact checkpoint uses basic prealignment while S/M use smoothed prealignment. Hardware acceleration and real-time performance on PS5 remain unverified. See [`UPSTREAM_ATTRIBUTION.md`](../../UPSTREAM_ATTRIBUTION.md); no direct contribution to or endorsement of Pleazyng is implied.
- [@bizkut](https://github.com/bizkut) authored the pinned [OpenAGC runtime revision](https://github.com/OpenAGC/OpenAGC/commit/3c7e8072f0d7684e930454794fd5c02056946d73). Pleazyng independently integrated its runtime API and direct Prospero backend into the embedded ANVIL path, with per-decoder bindings and CPU fallback. Physical PS5 output and deadline performance remain unqualified. The source record is in [`UPSTREAM_ATTRIBUTION.md`](../../UPSTREAM_ATTRIBUTION.md); no direct contribution to or endorsement of Pleazyng is implied.
- [@BlackBearRevived](https://github.com/BlackBearRevived) authored the pinned [ProsperoLight 1.000.380 release](https://github.com/BlackBearRevived/ProsperoLight/commit/2264c2279f58a78533b785382e526e35c774e01f). Pleazyng independently integrated its GameStream, host pairing and Moonlight libraries into native PS5 playback and multiview. The original standalone client is also available.
- [@jmelovich](https://github.com/jmelovich) authored the pinned [Steam Link PS5 v1.2.0 release](https://github.com/jmelovich/Steam-Link-PS5/commit/731424c62377493dfa7fed24c94b69d3247a05fb). Pleazyng independently integrated its patched ihslib, controller report handling and POSIX thread implementation and retains the standalone client, corresponding source and license.

The source lock, patches and package notices are recorded in [`ps5/lock.json`](../../ps5/lock.json), [`ps5/player.patch`](../../ps5/player.patch) and [`ps5/NOTICE`](../../ps5/NOTICE). Both game clients use the player's runtime. Their source archives, license and third-party notices are in the PS5 source package. Their runtime compatibility and launch behavior still require console testing. See [`UPSTREAM_ATTRIBUTION.md`](../../UPSTREAM_ATTRIBUTION.md) for the reviewed records. No direct contribution to or endorsement of Pleazyng is implied.
