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
        entries = [{title:"Stop and save", action:"cacheFinish"}, {title:"Discard recording", action:"cacheCancel"}]
        ShowMenu("Record HLS clip", "Waiting for a complete segment. Keep this screen open. Back discards the clip.", entries, "cacheBusy")
    else if job.action = "download"
        ShowMenu("Offline copies", "Downloading " + job.source.title + "…", [{title:"Cancel download", action:"cacheCancel"}], "cacheBusy")
    else
        ShowMenu("Offline copies", "Checking the Roku cache…", [], "cacheBusy")
    end if
    m.offlineTask = CreateObject("roSGNode", "OfflineTask")
    m.offlineTask.job = job
    m.offlineTask.ObserveField("progress", "OfflineProgress")
    m.offlineTask.ObserveField("result", "OfflineResult")
    m.offlineTask.control = "run"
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
