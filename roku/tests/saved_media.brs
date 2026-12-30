' brs -r roku/tests roku/components/{SavedMedia,ApiTask}.brs roku/tests/saved_media.brs
sub Main()
    if SavedMediaKind("https://example.org/music.m3u") <> "playlist" then FailMedia()
    if SavedMediaKind("https://example.org/show.m3u8") <> "video" then FailMedia()
    if SavedMediaKind("https://example.org/m.mp3?token=secret") <> "" then FailMedia()
    if SavedMediaKind("https://a:b@example.org/m.mp4") <> "" then FailMedia()
    if SavedMediaKind("http://example.org/feed") <> "" then FailMedia()
    row = {title:"News",url:"https://example.org/live",favorite:true}
    items = DecodeSavedMedia(FormatJson([row]))
    if items = invalid or items.Count() <> 1 or items[0].favorite <> true then FailMedia()
    if DecodeSavedMedia(FormatJson([row,{}])) <> invalid then FailMedia()
    nl = Chr(10)
    source = "#EXTM3U" + nl + "#EXTINF:-1,Radio" + nl + "https://example.org/song.mp3?time=1" + nl
    source += "http://example.org/a.mp4" + nl + "https://example.org/movie.m3u8" + nl + "file://test.mp4"
    tracks = MediaPlaylist(source)
    if tracks.Count() <> 2 then FailMedia()
    if tracks[0].title <> "Radio" or tracks[0].action <> "audioEpisode" then FailMedia()
    if tracks[1].format <> "hls" or tracks[1].action <> "channelVideo" then FailMedia()
    if MediaPlaylist("#EXT-X-VERSION:4" + nl + source).Count() > 0 then FailMedia()
    safeUrl = CreateObject("roRegex", "^https://", "i")
    link = {rel:"alternate",href:"https://example.org/test.m4a",type:"audio/mp4"}
    if PodcastLink(link,true,safeUrl) <> invalid then FailMedia()
    link.rel = "enclosure"
    episode = PodcastLink(link,true,safeUrl)
    if episode = invalid then FailMedia()
    if episode.format <> "mp4" or episode.url <> link.href then FailMedia()
    if PodcastLink({url:"http://example.org/unsafe.mp3",type:"audio/mpeg"},false,safeUrl) <> invalid then FailMedia()
    if PodcastLink({url:"https://example.org/clip.mp3",type:"audio/mpeg"},false,safeUrl).format <> "mp3" then FailMedia()
    print "Saved media and playlist checks passed"
end sub

sub FailMedia()
    print "Unexpected source or playlist result"
    invalidResult = invalid
    invalidResult.fail()
end sub
