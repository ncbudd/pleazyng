' SPDX-License-Identifier: GPL-3.0-or-later
' Jellyfin and Emby expose UTC instants. Keep the original values for POST.
function DvrUtc(value as dynamic) as string
    if GetInterface(value, "ifString") = invalid then return ""
    if not CreateObject("roRegex", "^[0-9]{4}-(0[1-9]|1[012])-(0[1-9]|[12][0-9]|3[01])T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]([.][0-9]{1,7})?(Z|[+]00:00)$", "").IsMatch(value) then return ""
    return Left(value, 19)
end function

function DvrItem(row as dynamic, timers as boolean) as dynamic
    if Type(row) <> "roAssociativeArray" then return invalid
    if not RokuID(row.Id, 120) or not RokuID(row.ChannelId, 120) then return invalid
    if GetInterface(row.Name, "ifString") = invalid or DvrUtc(row.StartDate) = "" then return invalid
    channel = row.ChannelId
    if GetInterface(row.ChannelName, "ifString") <> invalid then channel = row.ChannelName
    label = Left(row.StartDate, 10) + " " + Mid(row.StartDate, 12, 5) + " UTC • " + Left(channel, 32) + " • " + Left(row.Name, 100)
    action = "dvrReview"
    if not timers and (RokuID(row.TimerId, 120) or RokuID(row.SeriesTimerId, 120))
        action = "dvrScheduled"
        label = "Scheduled • " + label
    end if
    return {title:label, action:action, program:row}
end function

function DvrMatches(row as object, plan as dynamic) as boolean
    if Type(plan) <> "roAssociativeArray" then return false
    if not RokuID(plan.ProgramId, 120) or not RokuID(plan.ChannelId, 120) then return false
    if plan.ProgramId <> row.Id or plan.ChannelId <> row.ChannelId then return false
    start = DvrUtc(plan.StartDate)
    return start <> "" and start = DvrUtc(row.StartDate) and DvrUtc(plan.EndDate) > start
end function

function DvrPage(data as dynamic, timers as boolean, offset as integer) as dynamic
    if Type(data) <> "roAssociativeArray" or offset < 0 or offset > 1000000 then return invalid
    if Type(data.Items) <> "roArray" then return invalid
    first = 0
    more = data.Items.Count() >= 40
    if timers
        first = offset
        more = data.Items.Count() > offset + 40
    else if Type(data.TotalRecordCount) = "Integer" or Type(data.TotalRecordCount) = "roInt"
        more = data.TotalRecordCount > offset + 40
    end if
    entries = []
    if offset > 0 then entries.Push({title:"Previous",action:"dvrPage",offset:offset-40})
    for i = first to first + 39
        if i >= data.Items.Count() then exit for
        item = DvrItem(data.Items[i], timers)
        if item <> invalid then entries.Push(item)
    end for
    if more and offset < 1000000 then entries.Push({title:"Next",action:"dvrPage",offset:offset+40})
    entries.Push({title:"Home",action:"dvrHome"})
    return entries
end function

sub DvrLoad(timers as boolean, offset as integer)
    if not RokuID(m.mediaUserId, 120) or offset < 0 or offset > 1000000 then return
    path = "/LiveTv/Timers"
    if not timers then path = "/LiveTv/Programs?UserId=" + m.mediaUserId + "&HasAired=false&SortBy=StartDate&SortOrder=Ascending&Limit=40&StartIndex=" + offset.ToStr()
    m.dvr = {timers:timers, offset:offset}
    ShowMenu("Live TV", "Loading…", [{title:"Home", action:"dvrHome"}], "dvr")
    SendRequest("dvrList", m.server + path, invalid, MediaHeaders(m.mediaToken))
end sub

sub DvrConfirm(plan as dynamic)
    m.dvr.plan = plan
    heading = "Record on server?"
    action = "Record with server defaults"
    if m.dvr.timers
        heading = "Cancel this recording?"
        action = "Cancel recording"
    end if
    ShowMenu(heading, m.dvr.item.title, [{title:"Go back",action:"dvrReturn"}, {title:action,action:"dvrConfirm"}], "dvrReview")
end sub

sub SelectDvr(entry as object)
    if m.mediaToken = "" or m.mediaSource = "plex" then return
    action = entry.action
    if action = "dvrGuide" or action = "dvrTimers"
        DvrLoad(action = "dvrTimers", 0)
    else if action = "dvrHome"
        ShowHome("")
    else if m.dvr <> invalid
        if action = "dvrPage"
            DvrLoad(m.dvr.timers, entry.offset)
        else if action = "dvrReturn"
            DvrLoad(m.dvr.timers, m.dvr.offset)
        else if action = "dvrScheduled"
            m.status.text = "This program is already scheduled."
        else if action = "dvrReview" and m.screen = "dvr"
            m.dvr.item = entry
            if m.dvr.timers
                DvrConfirm(invalid)
            else
                SendRequest("dvrDefaults", m.server + "/LiveTv/Timers/Defaults?ProgramId=" + entry.program.Id, invalid, MediaHeaders(m.mediaToken))
            end if
        else if action = "dvrConfirm" and m.screen = "dvrReview"
            row = m.dvr.item.program
            ShowMenu("Live TV", "Submitting…", [{title:"Home",action:"dvrHome"}], "dvrSubmitting")
            if m.dvr.timers and RokuID(row.Id, 120)
                SendRequest("dvrCancel", m.server + "/LiveTv/Timers/" + row.Id, invalid, MediaHeaders(m.mediaToken))
            else if not m.dvr.timers and DvrMatches(row, m.dvr.plan)
                SendRequest("dvrCreate", m.server + "/LiveTv/Timers", m.dvr.plan, MediaHeaders(m.mediaToken))
            else
                ShowHome("The program changed. Refresh the TV guide.")
            end if
        end if
    end if
end sub

sub DvrResponse(result as object)
    if m.dvr = invalid or m.mediaToken = "" or Left(m.screen, 3) <> "dvr" then return
    op = result.operation
    if op = "dvrCreate" or op = "dvrCancel"
        if result.status = 200 or result.status = 201 or result.status = 204
            ShowHome("Recording schedule updated on the server.")
        else
            ShowHome("No confirmation received. Check Scheduled recordings before retrying.")
        end if
    else if result.status <> 200
        ShowHome("Check the server guide, tuner and recording permission.")
    else if op = "dvrDefaults"
        if DvrMatches(m.dvr.item.program, result.data)
            DvrConfirm(result.data)
        else
            ShowHome("The program changed. Refresh the TV guide.")
        end if
    else if op = "dvrList"
        entries = DvrPage(result.data, m.dvr.timers, m.dvr.offset)
        if entries = invalid
            ShowHome("The server did not send a usable schedule.")
            return
        end if
        heading = "TV guide"
        message = "Select a program to review the recording."
        if m.dvr.timers
            heading = "Scheduled recordings"
            message = "Select a recording to review cancellation."
        end if
        if entries.Count() = 1 then message = "No entries found."
        ShowMenu(heading, message, entries, "dvr")
    end if
end sub
