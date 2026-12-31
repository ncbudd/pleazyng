' brs -r roku/tests roku/components/PleazyngScene.brs roku/components/Music.brs roku/tests/music.brs
sub Main()
    audio = {Type:"Audio", Id:"track-4", Name:"Track", AlbumArtist:"Artist"}
    page = MusicRows({Items:[audio, {Type:"Movie"}, {Type:"Audio", Id:"../evil", Name:"Wrong"}], TotalRecordCount:51}, false, 1)
    if page.Count() <> 4 or page[0].page <> 0 or page[2].page <> 2 then FailMusic("paging")
    if page[1].part <> "/Audio/track-4/stream.mp3?AudioCodec=mp3&AudioBitRate=320000" or page[1].title <> "Artist — Track" then FailMusic("Jellyfin or Emby")
    part = {key:"/library/parts/124/456/file.m4a"}
    track = {type:"track", title:"Example", Media:[{Part:[part]}]}
    rows = MusicRows({MediaContainer:{Metadata:[track], totalSize:1}}, true, 0)
    if rows.Count() <> 2 or rows[0].format <> "mp4" or rows[1].action <> "library" then FailMusic("Plex")
    for each ext in ["mp3", "flac"]
        part.key = "/library/parts/12/34/file." + ext
        if MusicTrack(track, true).format <> ext then FailMusic(ext)
    end for
    for each bad in ["https://example.org/a.mp3","/library/parts/1/2/file.mp3?token=x","/library/parts/../file.mp3","/library/parts/1/2/file.exe"]
        part.key = bad
        if MusicTrack(track, true) <> invalid then FailMusic("unsafe part")
    end for
    if MusicRows({}, true, 0).Count() <> 1 then FailMusic("empty library")
    print "Roku music library tests passed"
end sub

sub FailMusic(reason as string)
    print "Failed music test: " + reason
    broken = invalid
    broken.fail()
end sub
