# What Plezy needs before Pleazyng can disappear

**Last checked: December 28, 2026.**

Pleazyng is a fork of [Plezy](https://github.com/edde746/plezy), an excellent client for Plex, Jellyfin, and Emby. The
fork exists because we wanted one app for everything else too: books, comics,
podcasts, IPTV, games, and files that don't sit behind a media server. That is a
much larger app than Plezy set out to be.

Plezy doesn't have to become that app. If separate, supported apps covered these
needs, that would count.

## How this was checked

We compared Pleazyng [`72a2665`](https://github.com/snapetech-org/pleazyng/commit/72a26652c312) with Plezy
[`b3d4e66`](https://github.com/edde746/plezy/commit/b3d4e66da12e), which includes everything up to release 2.26.0 and
later work. We searched both apps' source for each feature and compared their
screens, services, and build targets. This was a code comparison, not a test on
devices. "Experimental" and "partial" limits for Pleazyng's own features are in
the [README comparison](../README.md#feature-comparison).

## The gates

| What a replacement must provide                                                                                                                | Does Plezy have it?                                                                                                                                                                                                           |
| ---------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Books and comics.** Read EPUB, PDF, and CBZ, with OPDS, Komga, Audiobookshelf, and Hardcover.                                                | **No.** No reader and none of these services.                                                                                                                                                                                 |
| **Podcasts,** with feeds, chapters, and downloads.                                                                                             | **No.** Nothing beyond comments that mention other podcast apps.                                                                                                                                                              |
| **Files without a media server,** from local folders, SMB, SFTP, WebDAV, and cloud storage.                                                    | **No.** It needs Plex, Jellyfin, or Emby.                                                                                                                                                                                     |
| **IPTV and add-on sources:** M3U, XMLTV, Xtream, Stremio, and debrid services.                                                                 | **No.** Live TV works through a media server only.                                                                                                                                                                            |
| **Subsonic music servers.**                                                                                                                    | **No.** Music comes from the media server.                                                                                                                                                                                    |
| **Game streaming and RomM.**                                                                                                                   | **No.** Not present.                                                                                                                                                                                                          |
| **Karaoke and side-by-side viewing.**                                                                                                          | **No.** Not present.                                                                                                                                                                                                          |
| **Subtitle tools:** two at once, plus speech-to-text, translation, and timing repair.                                                          | **Partly.** Two subtitles at once are supported. The other tools are not.                                                                                                                                                     |
| **Motion smoothing** and an adjustable equalizer.                                                                                              | **No.** It has shader and loudness controls, but neither of these. Its "equalizer" is an animated icon.                                                                                                                       |
| **Google Cast.**                                                                                                                               | **No.** Not present.                                                                                                                                                                                                          |
| **In the car:** CarPlay and Android Auto browsing.                                                                                             | **No.** It adjusts playback on car systems but has no car browser.                                                                                                                                                            |
| **LG and Samsung TVs,** plus the other TV platforms Pleazyng builds for.                                                                       | **No.** It builds for Android, iOS, tvOS, Windows, macOS, and Linux.                                                                                                                                                          |
| **Download quality rules and delete protection.**                                                                                              | **No.** Closed as not planned: [#1145](https://github.com/edde746/plezy/issues/1145) and [#1924](https://github.com/edde746/plezy/issues/1924).                                                                               |
| **Security changes we offered** in [#2833](https://github.com/edde746/plezy/pull/2833) to [#2839](https://github.com/edde746/plezy/pull/2839). | **Partly.** We closed all seven ourselves, unmerged. Plezy has since updated its Go version, which covers #2839. We did not find the companion pairing code, system-stored vault keys, or longer log IDs in its current code. |
| **Settings move over,** with encrypted sync for reading and listening progress.                                                                | **Partly.** Plezy can import and export settings. It has nowhere to store book, podcast, or IPTV data.                                                                                                                        |

## Languages

This one goes both ways: Pleazyng offers more languages, and Plezy's are more
complete.

| December 28, 2026                 | Plezy        | Pleazyng               |
| --------------------------------- | ------------ | ---------------------- |
| English messages                  | 2,342        | 7,038                  |
| Languages besides English         | 22           | 36                     |
| Languages at least 90% translated | 22           | 0                      |
| Languages at least 50% translated | 22           | 32                     |
| Typical (median) language         | 95%          | 56%                    |
| Most complete                     | Turkish, 96% | Spanish and Uzbek, 58% |

Pleazyng adds Arabic, Bengali, Czech, Hebrew, Hindi, Indonesian, Malay, Persian,
Thai, Ukrainian, and Vietnamese, plus regional Spanish, French, and Brazilian
Portuguese. Those three regional versions hold only deliberate differences from the main
language, so their low scores are expected. Untranslated messages appear in English.

A message counts as translated when it exists and differs from the English. **For
the 22 languages both apps share, Pleazyng is the one with catching up to do.**

## Keeping this page current

Check each gate against the parent's current code or release before changing its
answer, and update the date, revision, and language counts at the same time.
