' SPDX-License-Identifier: GPL-3.0-or-later
' Read one segment at a time and publish only concatenated whole segments.
function CaptureManifest(url as string) as dynamic
    scratch = "cachefs:/pleazyng-hls-list.part"
    if m.fs.Exists(scratch) then m.fs.Delete(scratch)
    headers = OfflineFetch(url, scratch, 65536)
    playlist = invalid
    size = OfflineSize(scratch)
    if headers <> invalid and size > 0 and size <= 65536
        playlist = CaptureList(url, ReadAsciiFile(scratch))
    end if
    if m.fs.Exists(scratch) then m.fs.Delete(scratch)
    return playlist
end function

function CaptureAppend(source as string, target as string, size as integer, previous as integer) as boolean
    if size < 1880 or size mod 188 <> 0 then return false
    offset = 0
    while offset < size and not m.top.cancel
        amount = size - offset
        if amount > 96256 then amount = 96256
        block = CreateObject("roByteArray")
        if not block.ReadFile(source, offset, amount) then return false
        if block.Count() <> amount or not CapturePackets(block) then return false
        if previous + offset = 0
            if not block.WriteFile(target) then return false
        else
            if not block.AppendFile(target) then return false
        end if
        offset = offset + amount
    end while
    return not m.top.cancel and OfflineSize(target) = previous + size
end function

function CaptureTimed(job as object, rows as object) as string
    if job.startAt = invalid then return CaptureRun(job.source, rows, -1)
    while not m.top.cancel
        now = CreateObject("roDateTime").AsSeconds()
        remaining = CaptureRemaining(job.startAt, job.endAt, now)
        if remaining = 0 then return "Recording time has passed. No clip saved."
        if remaining > 0
            m.top.countdown = 0
            m.clipClock = CreateObject("roTimespan")
            m.clipClock.Mark()
            m.clipLimit = remaining
            return CaptureRun(job.source, rows, remaining)
        end if
        m.top.countdown = job.startAt - now
        Sleep(250)
    end while
    return "Timer cancelled."
end function

function CaptureFinished() as boolean
    if m.top.saveClip then return true
    if m.clipClock = invalid then return false
    return m.clipClock.TotalMilliseconds() >= m.clipLimit
end function

function CaptureRun(source as object, rows as object, remaining as integer) as string
    failed = "Use a public, unencrypted HLS media playlist with same-site TS segments and known segment sizes."
    if OfflineSlot(rows, 1880) < 0 then return "Remove an offline copy to make room."
    if not CreateObject("roRegex", "^https://[a-z0-9.-]+(:[0-9]{1,5})?/[a-z0-9._~/-]*[.]m3u8$", "i").IsMatch(source.url) then return failed
    stage = "cachefs:/pleazyng-copy-v1.part"
    segment = "cachefs:/pleazyng-hls-segment.part"
    if m.fs.Exists(stage) then return "No staging space is available."
    total = 0
    wanted = -1
    complete = false
    clock = CreateObject("roTimespan")
    clock.Mark()
    while not complete and not m.top.cancel and not CaptureFinished()
        playlist = CaptureManifest(source.url)
        if CaptureFinished() then exit while
        if playlist = invalid then return failed
        first = CaptureIndex(playlist, wanted)
        if first < 0 then return "The live sequence changed. Recording discarded."
        for i = first to playlist.paths.Count() - 1
            if CaptureFinished() or m.top.cancel then exit for
            if remaining >= 0 and playlist.durations[i] > remaining
                complete = true
                exit for
            end if
            url = playlist.paths[i]
            size = OfflineLength(OfflineFetch(url, "", 0), "ts")
            if CaptureFinished() then exit for
            if size < 1880 or size mod 188 <> 0 then return failed
            if OfflineSlot(rows, total + size) < 0
                complete = true
                exit for
            end if
            if m.fs.Exists(segment) then m.fs.Delete(segment)
            fetched = OfflineLength(OfflineFetch(url, segment, size), "ts")
            if CaptureFinished() then exit for
            if fetched <> size or OfflineSize(segment) <> size then return failed
            if not CaptureAppend(segment, stage, size, total) then return failed
            m.fs.Delete(segment)
            total = total + size
            if remaining >= 0 then remaining = remaining - playlist.durations[i]
            if remaining = 0
                m.top.progress = total
                complete = true
                exit for
            end if
            wanted = playlist.first + i + 1
            m.top.progress = total
            clock.Mark()
        end for
        if playlist.finished or complete or CaptureFinished() then exit while
        if clock.TotalMilliseconds() > 120000 then return "No new segments arrived. Recording discarded."
        for i = 1 to Int(playlist.refresh / 100)
            if m.top.cancel or CaptureFinished() then exit for
            Sleep(100)
        end for
    end while
    if m.top.cancel or total = 0 then return "No complete segment was saved."
    return OfflinePublish(source.title, "ts", total, rows)
end function
