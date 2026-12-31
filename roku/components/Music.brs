' Only accept paths belonging to the signed-in server. Never forward
' credentials to URLs supplied by catalog metadata.
function MusicTrack(row as dynamic, plex as boolean) as dynamic
    if GetInterface(row, "ifAssociativeArray") = invalid then return invalid
    if plex
        if row.type <> "track" or GetInterface(row.Media, "ifArray") = invalid then return invalid
        title = row.title
        artist = row.grandparentTitle
        path = ""
        for each media in row.Media
            if GetInterface(media, "ifAssociativeArray") <> invalid and GetInterface(media.Part, "ifArray") <> invalid
                if media.Part.Count() = 1 and GetInterface(media.Part[0], "ifAssociativeArray") <> invalid
                    key = media.Part[0].key
                    if GetInterface(key, "ifString") <> invalid and CreateObject("roRegex", "^/library/parts/[0-9]+/[0-9]+/file[.](mp3|m4a|flac)$", "i").IsMatch(key)
                        path = key
                        exit for
                    end if
                end if
            end if
        end for
        if path = "" then return invalid
        format = LCase(Right(path, 3))
        if format = "lac" then format = "flac"
        if format = "m4a" then format = "mp4"
    else
        if row.Type <> "Audio" or not RokuID(row.Id, 64) then return invalid
        title = row.Name
        artist = row.AlbumArtist
        path = "/Audio/" + row.Id + "/stream.mp3?AudioCodec=mp3&AudioBitRate=320000"
        format = "mp3"
    end if
    if GetInterface(title, "ifString") = invalid or title.Trim() = "" then return invalid
    if GetInterface(artist, "ifString") <> invalid and artist.Trim() <> "" then title = artist + " — " + title
    return {title:title, action:"musicTrack", part:path, format:format}
end function

sub LoadMusic(page as integer)
    if m.mediaToken = "" or page < 0 or m.request <> invalid then return
    m.musicPage = page
    start = (page * 24).ToStr()
    headers = MediaHeaders(m.mediaToken)
    if m.mediaSource = "plex"
        headers["X-Plex-Container-Start"] = start
        headers["X-Plex-Container-Size"] = "24"
        path = "/library/sections/" + m.plexSection + "/all?type=10&sort=titleSort:asc"
    else
        path = "/Items?userId=" + m.mediaUserId + "&Recursive=true&IncludeItemTypes=Audio&SortBy=SortName&SortOrder=Ascending&Limit=24&StartIndex=" + start
    end if
    SendRequest("music", m.server + path, invalid, headers)
end sub

function MusicRows(data as dynamic, plex as boolean, page as integer) as object
    entries = []
    if page > 0 then entries.Push({title:"Previous page", action:"musicPage", page:page - 1})
    if GetInterface(data, "ifAssociativeArray") <> invalid
        rows = invalid
        total = invalid
        if plex and GetInterface(data.MediaContainer, "ifAssociativeArray") <> invalid
            rows = data.MediaContainer.Metadata
            total = data.MediaContainer.totalSize
        else if not plex
            rows = data.Items
            total = data.TotalRecordCount
        end if
        if GetInterface(rows, "ifArray") <> invalid
            for each row in rows
                entry = MusicTrack(row, plex)
                if entry <> invalid then entries.Push(entry)
            end for
            more = rows.Count() = 24
            if Type(total) = "Integer" or Type(total) = "roInt" then more = rows.Count() > 0 and total > (page + 1) * 24
            if more then entries.Push({title:"Next page", action:"musicPage", page:page + 1})
        end if
    end if
    entries.Push({title:"Back to libraries", action:"library"})
    return entries
end function

sub ShowMusic(message as string)
    ShowMenu("Music", message, m.musicRows, "music")
    m.menu.jumpToItem = m.musicIndex
end sub

sub StartMusic(index as integer)
    if m.mediaToken = "" or index < 0 or index >= m.musicRows.Count() then return
    track = m.musicRows[index]
    if track.action <> "musicTrack" then return
    m.musicIndex = index
    original = m.server + track.part
    mapped = RokuPrivateMapURL(m.privateProfile, original)
    certificate = "common:/certs/ca-bundle.crt"
    headers = MediaHeaders(m.mediaToken)
    url = original
    if mapped.matched
        certificate = RokuPrivateCertificatePath(m.privateProfile)
        if mapped.blocked or certificate = ""
            ShowMusic("Repair the private connection before playing music.")
            return
        end if
        url = mapped.url
        headers = RokuPrivateHeaders(headers, m.privateProfile, original)
    end if
    PlayAudio({title:track.title, url:url, format:track.format, musicHeaders:RokuPrivateHeaderArray(headers), certificate:certificate})
end sub
