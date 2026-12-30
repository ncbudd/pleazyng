' SPDX-License-Identifier: GPL-3.0-or-later
' Only explicit, named public sources belong in the channel registry.
' Never persist an enclosure, redirect, server session or generated play URL.
function SavedMediaKind(url as string) as string
    if Len(url) > 340 then return ""
    if not CreateObject("roRegex", "^https://[a-z0-9.-]+(:[0-9]{1,5})?/[a-z0-9._~/-]*$", "i").IsMatch(url) then return ""
    ext = LCase(Right(url, 4))
    if ext = ".mp4" or Right(LCase(url), 5) = ".m3u8" then return "video"
    if ext = ".mp3" or ext = ".m4a" or ext = ".m4b" then return "audio"
    if ext = ".m3u" then return "playlist"
    return "podcast"
end function

function DecodeSavedMedia(data as string) as dynamic
    if data = "" then return []
    if Len(data) > 4096 then return invalid
    rows = ParseJson(data)
    if Type(rows) <> "roArray" then return invalid
    if rows.Count() > 16 then return invalid
    for each row in rows
        if Type(row) <> "roAssociativeArray" then return invalid
        if GetInterface(row.url, "ifString") = invalid or GetInterface(row.title, "ifString") = invalid then return invalid
        if SavedMediaKind(row.url) = "" or Len(row.title) > 64 or row.title.Trim() = "" or Instr(1, row.title, "://") > 0 then return invalid
        if row.favorite <> true and row.favorite <> false then return invalid
    end for
    return rows
end function

sub LoadSavedMedia()
    m.sourceStore = CreateObject("roRegistrySection", "PublicMedia")
    m.sourceFavorites = false
    m.sourceFilter = ""
    m.sources = []
    if m.sourceStore.Exists("v1") then m.sources = DecodeSavedMedia(m.sourceStore.Read("v1"))
end sub

sub CommitSavedMedia(rows as object)
    text = FormatJson(rows)
    if DecodeSavedMedia(text) = invalid
        ShowSavedMedia("Use a short name and a public HTTPS link. Remove a source if space is low.")
        return
    end if
    if not m.sourceStore.Write("v1", text) or not m.sourceStore.Flush()
        m.sourceStore.Write("v1", FormatJson(m.sources))
        m.sourceStore.Flush()
        ShowSavedMedia("Roku could not save your changes.")
        return
    end if
    m.sources = rows
    ShowSavedMedia("Saved media updated.")
end sub

sub ShowSavedMedia(message as string)
    entries = [{title:"Offline copies", action:"cacheList"}]
    if m.sources = invalid
        message = "Saved media could not be read. Existing entries have been preserved."
    else
        entries.Push({title:"Add a public source", action:"saveNew"})
        entries.Push({title:"Find a source", action:"saveFind"})
        if m.sourceFavorites or m.sourceFilter <> ""
            entries.Push({title:"Show all sources", action:"saveReset"})
        else
            entries.Push({title:"Show favorites", action:"saveStars"})
        end if
        for i = 0 to m.sources.Count() - 1
            row = m.sources[i]
            if (not m.sourceFavorites or row.favorite) and (m.sourceFilter = "" or Instr(1, LCase(row.title), m.sourceFilter) > 0)
                label = row.title
                if row.favorite then label = "★  " + label
                entries.Push({title:label, action:"saveDetails", slot:i})
            end if
        end for
        if message = "" then message = "Add public RSS or Atom feeds, M3U playlists, HLS, MP4, MP3, M4A or M4B. Saved addresses stay on this Roku."
    end if
    entries.Push({title:"Back to Pleazyng", action:"home"})
    ShowMenu("Saved media", message, entries, "saved")
end sub

sub SavedMediaPrompt(field as string, value as string)
    if field = "saveFind"
        m.sourceFilter = LCase(value)
        ShowSavedMedia("")
    else if field = "saveNew"
        if SavedMediaKind(value) = ""
            ShowSavedMedia("Enter a short public HTTPS address without credentials, spaces or query parameters.")
            return
        end if
        m.newSource = value
        Prompt("saveName", "Name for this public source")
    else if field = "saveName"
        url = m.newSource
        m.newSource = ""
        rows = ParseJson(FormatJson(m.sources))
        found = false
        for each row in rows
            if row.url = url
                row.title = value
                found = true
            end if
        end for
        if not found then rows.Push({title:value, url:url, favorite:false})
        m.sourceFavorites = false
        m.sourceFilter = ""
        CommitSavedMedia(rows)
    end if
end sub

sub SelectSavedMedia(entry as object)
    action = entry.action
    if action = "saved" or action = "saveReset" or action = "saveStars"
        m.sourceFavorites = (action = "saveStars")
        m.sourceFilter = ""
        ShowSavedMedia("")
    else if action = "saveNew"
        Prompt("saveNew", "Public HTTPS media or feed URL to store on this Roku")
    else if action = "saveFind"
        Prompt("saveFind", "Find saved media by name")
    else if action = "saveDetails"
        row = m.sources[entry.slot]
        favorite = "Add to favorites"
        if row.favorite then favorite = "Remove from favorites"
        entries = [{title:"Open", action:"saveOpen", slot:entry.slot}]
        if OfflineExtension(row.url) <> ""
            entries.Push({title:"Download to Roku cache", action:"cacheDownload", slot:entry.slot})
        else if Right(LCase(row.url),5) = ".m3u8"
            entries.Push({title:"Record HLS clip", action:"cacheRecord", slot:entry.slot})
            entries.Push({title:"Set HLS recording timer", action:"cacheTimer", slot:entry.slot})
        end if
        entries.Push({title:favorite, action:"saveStar", slot:entry.slot})
        entries.Push({title:"Remove from this Roku", action:"saveRemove", slot:entry.slot})
        entries.Push({title:"Back to saved media", action:"saveBack"})
        ShowMenu(row.title, SavedMediaKind(row.url), entries, "savedDetail")
    else if action = "saveStar" or action = "saveRemove"
        rows = ParseJson(FormatJson(m.sources))
        if action = "saveRemove"
            rows.Delete(entry.slot)
        else
            rows[entry.slot].favorite = not rows[entry.slot].favorite
        end if
        CommitSavedMedia(rows)
    else if action = "saveOpen"
        row = m.sources[entry.slot]
        kind = SavedMediaKind(row.url)
        if kind = "podcast" or kind = "playlist"
            SendRequest(kind, row.url, invalid, {})
        else if kind = "audio"
            format = "mp4"
            if Right(LCase(row.url), 4) = ".mp3" then format = "mp3"
            PlayAudio({title:row.title, url:row.url, format:format})
        else if kind = "video"
            format = "mp4"
            if Right(LCase(row.url), 5) = ".m3u8" then format = "hls"
            PlayVideo(row.url, format, "")
        end if
    else
        ShowSavedMedia("")
    end if
end sub
