' SPDX-License-Identifier: GPL-3.0-or-later
sub Init()
    m.top.functionName = "RunOffline"
end sub

function OfflinePrefix(slot as integer) as string
    return "cachefs:/pleazyng-copy-v1-" + slot.ToStr()
end function

function OfflineSize(path as string) as integer
    if not m.fs.Exists(path) then return -1
    info = m.fs.Stat(path)
    if Type(info) <> "roAssociativeArray" then return -1
    if info.type <> "file" or info.size = invalid then return -1
    return info.size
end function

function OfflineMatches(path as string, item as object) as boolean
    if OfflineSize(path) <> item.size then return false
    bytes = CreateObject("roByteArray")
    if not bytes.ReadFile(path, 0, 12) then return false
    return OfflineSignature(bytes, item.ext)
end function

sub OfflineClear(slot as integer)
    prefix = OfflinePrefix(slot)
    for each suffix in [".json", ".mp4", ".mp3", ".m4a", ".m4b", ".ts"]
        if m.fs.Exists(prefix + suffix) then m.fs.Delete(prefix + suffix)
    end for
end sub

' A fixed slot has at most one media file and one small index record.
' Validate both on every open. Either can have been evicted independently.
function OfflineRows() as object
    rows = []
    for slot = 0 to 3
        prefix = OfflinePrefix(slot)
        size = OfflineSize(prefix + ".json")
        valid = false
        if size > 0 and size <= 1024
            item = ParseJson(ReadAsciiFile(prefix + ".json"))
            if OfflineMetadata(item)
                path = prefix + "." + item.ext
                if OfflineMatches(path, item)
                    rows.Push({slot:slot, title:item.title, ext:item.ext, size:item.size, id:item.id, path:path})
                    valid = true
                end if
            end if
        end if
        if not valid then OfflineClear(slot)
    end for
    return rows
end function

function OfflineFetch(url as string, path as string, expected as integer) as dynamic
    port = CreateObject("roMessagePort")
    request = CreateObject("roUrlTransfer")
    request.SetMessagePort(port)
    request.SetCertificatesFile("common:/certs/ca-bundle.crt")
    request.EnablePeerVerification(true)
    request.EnableHostVerification(true)
    request.SetUrl(url)
    request.AddHeader("Accept-Encoding", "identity")
    request.SetMinimumTransferRate(1024, 15)
    clock = CreateObject("roTimespan")
    clock.Mark()
    if path = ""
        started = request.AsyncHead()
    else
        started = request.AsyncGetToFile(path)
    end if
    if not started then return invalid
    while not m.top.cancel and not CaptureFinished() and clock.TotalMilliseconds() < 120000
        event = Wait(50, port)
        if Type(event) = "roUrlEvent"
            if event.GetResponseCode() <> 200 then return invalid
            return event.GetResponseHeaders()
        end if
        if path <> ""
            if OfflineSize(path) > expected then exit while
        end if
    end while
    request.AsyncCancel()
    return invalid
end function

function OfflineSave(source as object, rows as object) as string
    ext = OfflineExtension(source.url)
    failed = "Use a public HTTPS MP3, M4A, M4B or MP4 up to 8 MiB with a known size."
    if ext = "" then return failed
    expected = OfflineLength(OfflineFetch(source.url, "", 0), ext)
    if expected = 0 or m.top.cancel then return failed
    slot = OfflineSlot(rows, expected)
    if slot < 0 then return "Remove a copy first. Pleazyng keeps up to four copies and 16 MiB combined."
    stage = "cachefs:/pleazyng-copy-v1.part"
    if m.fs.Exists(stage) then return "No temporary space is available."
    headers = OfflineFetch(source.url, stage, expected)
    if m.top.cancel or OfflineLength(headers, ext) <> expected then return failed
    return OfflinePublish(source.title, ext, expected, rows)
end function

function OfflinePublish(title as string, ext as string, expected as integer, rows as object) as string
    failed = "Storage was interrupted or the media file was invalid."
    slot = OfflineSlot(rows, expected)
    if slot < 0 or m.top.cancel then return failed
    item = {id:CreateObject("roDeviceInfo").GetRandomUUID(), title:title, size:expected, ext:ext}
    if not OfflineMetadata(item) then return failed
    prefix = OfflinePrefix(slot)
    path = prefix + "." + ext
    stage = "cachefs:/pleazyng-copy-v1.part"
    if not OfflineMatches(stage, item) then return failed
    if not m.fs.Rename(stage, path) then return "Could not save the file in the Roku cache."
    if m.top.cancel or not WriteAsciiFile(prefix + ".json", FormatJson(item))
        OfflineClear(slot)
        return "Could not save this copy."
    end if
    return "Saved to the Roku cache. A restart or low memory can remove cached copies."
end function

sub RunOffline()
    job = m.top.job
    m.top.job = {}
    rows = []
    message = ""
    choice = invalid
    stage = "cachefs:/pleazyng-copy-v1.part"
    try
        m.fs = CreateObject("roFileSystem")
        for each temporary in [stage, "cachefs:/pleazyng-hls-segment.part", "cachefs:/pleazyng-hls-list.part"]
            if m.fs.Exists(temporary) then m.fs.Delete(temporary)
        end for
        rows = OfflineRows()
        if job.action = "download"
            message = OfflineSave(job.source, rows)
        else if job.action = "record"
            message = CaptureTimed(job, rows)
        else if job.action = "delete" or job.action = "play"
            message = "That copy is no longer in the Roku cache."
            for each row in rows
                if row.slot = job.slot and row.id = job.id
                    if job.action = "play"
                        choice = row
                        message = ""
                    else
                        OfflineClear(row.slot)
                        message = "Removed the cached copy."
                        if m.fs.Exists(row.path) then message = "Could not remove this copy."
                    end if
                    exit for
                end if
            end for
        end if
        for each temporary in [stage, "cachefs:/pleazyng-hls-segment.part", "cachefs:/pleazyng-hls-list.part"]
            if m.fs.Exists(temporary) then m.fs.Delete(temporary)
        end for
        if job.action <> "play" then rows = OfflineRows()
    catch error
        message = "Roku storage is unavailable. Stream the original or try again."
        choice = invalid
    end try
    if m.top.cancel and job.action = "record" and Left(message, 5) <> "Saved"
        message = "Recording discarded."
        if m.top.countdown > 0 then message = "Timer cancelled."
    end if
    if m.top.cancel and job.action = "download" and Left(message, 5) <> "Saved" then message = "Download cancelled."
    m.top.result = {rows:rows, message:message, choice:choice}
end sub
