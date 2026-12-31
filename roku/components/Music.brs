' Only accept paths belonging to the signed-in server. Never forward
' credentials to URLs supplied by catalog metadata.
function SafeOpenSubsonicValue(value as dynamic, maxLength as integer) as boolean
    if value = invalid or GetInterface(value, "ifString") = invalid then return false
    if Len(value) < 1 or Len(value) > maxLength then return false
    for index = 1 to Len(value)
        code = Asc(Mid(value, index, 1))
        if code < 32 or code = 127 then return false
    end for
    return true
end function

function OpenSubsonicPath(server as string, apiKey as string, method as string, params as dynamic) as string
    path = server + "/rest/" + method + ".view?apiKey=" + apiKey.EncodeUriComponent() + "&v=1.16.1&c=Pleazyng-Roku&f=json"
    if params <> invalid
        for each name in params
            value = params[name]
            if GetInterface(value, "ifToStr") <> invalid then path = path + "&" + name + "=" + value.ToStr().EncodeUriComponent()
        end for
    end if
    return path
end function

function OpenSubsonicSongs(data as dynamic) as object
    rows = []
    if data = invalid then return rows
    envelope = data.Lookup("subsonic-response")
    if GetInterface(envelope, "ifAssociativeArray") = invalid or envelope.status <> "ok" then return rows
    result = envelope.searchResult3
    if GetInterface(result, "ifAssociativeArray") = invalid then return rows
    songs = result.song
    if GetInterface(songs, "ifArray") <> invalid then return songs
    if GetInterface(songs, "ifAssociativeArray") <> invalid then rows.Push(songs)
    return rows
end function

function MusicTrack(row as dynamic, plex as boolean, openSubsonic as boolean) as dynamic
    if GetInterface(row, "ifAssociativeArray") = invalid then return invalid
    if openSubsonic
        if not SafeOpenSubsonicValue(row.id, 2048) then return invalid
        title = row.title
        artist = row.artist
        path = OpenSubsonicPath("", m.mediaToken, "stream", {id:row.id, format:"mp3"})
        format = "mp3"
    else if plex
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
    headers = {}
    if m.mediaSource <> "opensubsonic" then headers = MediaHeaders(m.mediaToken)
    if m.mediaSource = "opensubsonic"
        path = OpenSubsonicPath(m.server, m.mediaToken, "search3", {query:m.musicQuery, artistCount:"0", albumCount:"0", songCount:"24", songOffset:start})
        SendRequest("music", path, invalid, {"Accept":"application/json"})
        return
    else if m.mediaSource = "plex"
        headers["X-Plex-Container-Start"] = start
        headers["X-Plex-Container-Size"] = "24"
        path = "/library/sections/" + m.plexSection + "/all?type=10&sort=titleSort:asc"
    else
        path = "/Items?userId=" + m.mediaUserId + "&Recursive=true&IncludeItemTypes=Audio&SortBy=SortName&SortOrder=Ascending&Limit=24&StartIndex=" + start
    end if
    SendRequest("music", m.server + path, invalid, headers)
end sub

function MusicRows(data as dynamic, plex as boolean, page as integer, openSubsonic as boolean) as object
    entries = []
    if page > 0 then entries.Push({title:"Previous page", action:"musicPage", page:page - 1})
    if GetInterface(data, "ifAssociativeArray") <> invalid
        rows = invalid
        total = invalid
        if openSubsonic
            rows = OpenSubsonicSongs(data)
        else if plex and GetInterface(data.MediaContainer, "ifAssociativeArray") <> invalid
            rows = data.MediaContainer.Metadata
            total = data.MediaContainer.totalSize
        else if not plex
            rows = data.Items
            total = data.TotalRecordCount
        end if
        if GetInterface(rows, "ifArray") <> invalid
            for each row in rows
                entry = MusicTrack(row, plex, openSubsonic)
                if entry <> invalid then entries.Push(entry)
            end for
            more = rows.Count() = 24
            if Type(total) = "Integer" or Type(total) = "roInt" then more = rows.Count() > 0 and total > (page + 1) * 24
            if more then entries.Push({title:"Next page", action:"musicPage", page:page + 1})
        end if
    end if
    if openSubsonic
        entries.Push({title:"Search music", action:"musicSearch"})
        entries.Push({title:"Back to Pleazyng", action:"home"})
    else
        entries.Push({title:"Back to libraries", action:"library"})
    end if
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
    headers = {}
    if m.mediaSource <> "opensubsonic" then headers = MediaHeaders(m.mediaToken)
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
