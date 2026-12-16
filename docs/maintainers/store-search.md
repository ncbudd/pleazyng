# Pleazyng search and conversion baseline

On 16 December 2026, [Apple’s US lookup](https://itunes.apple.com/lookup?id=6826955231&country=us)
returned Pleazyng 3.0.52 in Entertainment, with zero US ratings. The first
priority is to show what someone can do with a media server. Keep the reader
visible as a reason to choose Pleazyng over a dedicated player.

## Discovery

Each cell gives Pleazyng's position / number of results returned by Apple's
public software search. A dash means absent from this sample. These are
observations of one endpoint, with no estimate of query volume, difficulty,
personalized device rank or downloads. US and Canadian searches used English.

| Query | US | Canada | First US result |
| --- | --- | --- | --- |
| pleazyng | 2/44 | 1/45 | mise - meal planner |
| plex player | —/47 | —/50 | Plex |
| jellyfin player | —/50 | —/50 | Serafin for Jellyfin |
| emby player | —/50 | —/49 | Watchy |
| plex jellyfin emby | —/50 | 36/49 | Reflix |
| personal media player | —/46 | —/46 | Video + |
| offline media player | —/46 | —/48 | Offline Music Player |
| nas video player | —/50 | —/50 | VideoNAS |
| audiobook player | —/50 | —/50 | BookPlayer |
| comic reader | —/47 | —/49 | Panels |
| opds reader | —/44 | —/44 | PocketBook Reader |
| iptv player | —/49 | —/48 | VU IPTV PLAYER |

1. Prioritize server playback. [Serafin](https://apps.apple.com/us/app/serafin-for-jellyfin/id6818960899)
   leads with watching a personal library. Reflix names three services.
   Pleazyng's [revised openings](store-listing-copy.md) put a concrete action
   and supported sources in the first paragraph. Preserve the brand spelling.
2. Test the repository subtitle candidate, “Video Player, Music & Reader”, when
   shared information is editable. A subsequent alternative is “Media Server
   Player & Reader” (28 characters). Compare server queries and reader queries
   separately. Keep NAS and SMB for Mac, offline for mobile, and live TV for TV.
   Avoid trading all of those terms for broad IPTV traffic.
3. The current keyword sets include third-party service names. Confirm rights
   before submission under [Apple's keyword guidance](https://developer.apple.com/app-store/product-page/).
   If unavailable, substitute “server,library” for “Plex,Jellyfin,Emby” in
   both keyword variants and revalidate. Keep compatibility accurate in prose.
4. Apple inspection showed en-US alone for the examined fields. Test French
   Canadian metadata after checking Canadian traffic by language. A candidate
   subtitle is “Lecteur vidéo, audio et BD”. The English sample cannot establish
   French demand.

## First screenshot experiment

The [US lookup](https://itunes.apple.com/lookup?id=6826955231&country=us) returned
one phone image and one tablet image. The [phone capture](https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/7d/6f/d8/7d6fd8a9-53ad-ff0a-1b7b-3cc41dd6dcc9/pleazyng-iphone-files-and-books.png/320x480bb.jpg)
shows an empty library. Compare that control with this sequence on each device.

| Order | Caption | What the capture must show |
| --- | --- | --- |
| 1 | Pick up where you left off | Connected library with a partially watched title and visible progress |
| 2 | Choose your subtitles | Player with the subtitle track menu open over owned footage |
| 3 | Read your books and comics | An imported comic open in the reader with page controls |

Use the matching signed build and rights-cleared personal files. Avoid third-party
artwork and any suggestion that Pleazyng supplies a catalog. Capture Apple TV
separately with visible remote focus. No new imagery has been uploaded.

## Measure the next release

Run `python3 scripts/stores/apple_search_snapshot.py` from the repo root weekly
and after release. Retain stdout as dated CSV outside the checkout. A nonzero
exit means incomplete coverage. Rerun affected terms as quoted arguments.
Track by app ID, country and query. A blank position is distinct from a failed
request. Start a fresh series if the endpoint, storefront or limit changes.

In App Store Connect compare equal 14-day windows before and after the metadata
release by territory and App Store Search source. Record impressions, product
page views, first-time downloads and conversion rate alongside version and
release date. Check whether more impressions yield more downloads. Record
promotions and overlapping releases. Run the screenshot test separately with
metadata fixed. Keep the control if results are inconclusive. No private
analytics or conversion lift is assumed here.
