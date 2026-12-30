' SPDX-License-Identifier: GPL-3.0-or-later
sub OfflineStart(job as object)
    if m.offlineTask <> invalid then return
    if job.action = "download" or job.action = "record"
        if RokuPrivateMapURL(m.privateProfile, job.source.url).matched
            m.status.text = "Choose a public source outside the private connection."
            return
        end if
    end if
    if job.action = "record"
        if job.startAt <> invalid and job.startAt > CreateObject("roDateTime").AsSeconds()
            ShowMenu("Record HLS clip", "Keep this screen open and the device awake.", [{title:"Cancel timer", action:"cacheCancel"}], "cacheBusy")
        else
            OfflineRecordingMenu()
        end if
    else if job.action = "download"
        ShowMenu("Offline copies", "Downloading " + job.source.title + "…", [{title:"Cancel download", action:"cacheCancel"}], "cacheBusy")
    else
        ShowMenu("Offline copies", "Checking the Roku cache…", [], "cacheBusy")
    end if
    m.offlineTask = CreateObject("roSGNode", "OfflineTask")
    m.offlineTask.job = job
    m.offlineTask.ObserveField("countdown", "OfflineCountdown")
    m.offlineTask.ObserveField("progress", "OfflineProgress")
    m.offlineTask.ObserveField("result", "OfflineResult")
    m.offlineTask.control = "run"
end sub

sub OfflineRecordingMenu()
    entries = [{title:"Stop and save", action:"cacheFinish"}, {title:"Discard recording", action:"cacheCancel"}]
    ShowMenu("Record HLS clip", "Waiting for a complete segment. Keep this screen open. Back discards the clip.", entries, "cacheBusy")
end sub

sub OfflineCountdown(event as object)
    if m.offlineTask = invalid or m.offlineTask.cancel then return
    seconds = event.GetData()
    if seconds = 0
        OfflineRecordingMenu()
    else
        m.status.text = "Recording in " + seconds.ToStr() + " seconds. Keep this screen open. Back cancels."
    end if
end sub

sub OfflinePrompt(field as string, value as string)
    if field = "clipDelay"
        m.clipDelay = OfflineMinutes(value, 0, 1440)
        if m.clipDelay < 0
            m.status.text = "Choose a delay between 0 and 1440 minutes."
            return
        end if
        Prompt("clipDuration", "Recording length in minutes (1 to 30)")
    else
        minutes = OfflineMinutes(value, 1, 30)
        if minutes < 1
            m.status.text = "Choose a duration between 1 and 30 minutes."
            return
        end if
        startAt = CreateObject("roDateTime").AsSeconds() + m.clipDelay * 60
        OfflineStart({action:"record", source:m.sources[m.clipSlot], startAt:startAt, endAt:startAt + minutes * 60})
    end if
end sub

sub OfflineProgress(event as object)
    if m.offlineTask = invalid then return
    m.status.text = "Recorded " + Int(event.GetData() / 1024).ToStr() + " KiB. Back discards the clip."
end sub

sub OfflineCancel()
    if m.offlineTask = invalid then return
    m.offlineTask.cancel = true
    m.status.text = "Stopping…"
end sub

sub SelectOffline(entry as object)
    if entry.action = "cacheCancel"
        OfflineCancel()
    else if entry.action = "cacheFinish"
        if m.offlineTask <> invalid then m.offlineTask.saveClip = true
    else if entry.action = "cacheTimer"
        m.clipSlot = entry.slot
        Prompt("clipDelay", "Start in minutes (0 for now, up to 1440)")
    else if entry.action = "cacheRecord"
        OfflineStart({action:"record", source:m.sources[entry.slot]})
    else if entry.action = "cacheDownload"
        OfflineStart({action:"download", source:m.sources[entry.slot]})
    else if entry.action = "cachePlay"
        OfflineStart({action:"play", slot:entry.slot, id:entry.id})
    else if entry.action = "cacheDelete"
        OfflineStart({action:"delete", slot:entry.slot, id:entry.id})
    else
        OfflineStart({action:"list"})
    end if
end sub

sub OfflineResult(event as object)
    result = event.GetData()
    m.offlineTask.UnobserveField("countdown")
    m.offlineTask.UnobserveField("progress")
    m.offlineTask.UnobserveField("result")
    m.offlineTask = invalid
    entries = []
    for each row in result.rows
        entries.Push({title:"Play " + row.title, action:"cachePlay", slot:row.slot, id:row.id})
        entries.Push({title:"Remove copy of " + row.title, action:"cacheDelete", slot:row.slot, id:row.id})
    end for
    entries.Push({title:"Back to saved media", action:"saved"})
    message = result.message
    if message = "" then message = "Up to four files, 8 MiB each and 16 MiB total. Roku can clear copies on restart or when memory is low."
    ShowMenu("Offline copies", message, entries, "cache")
    item = result.choice
    if item = invalid then return
    if item.ext = "mp4" or item.ext = "ts"
        PlayVideo(item.path, item.ext, "")
    else
        format = "mp4"
        if item.ext = "mp3" then format = "mp3"
        PlayAudio({title:item.title, url:item.path, format:format})
    end if
end sub
