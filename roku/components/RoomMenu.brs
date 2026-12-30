' SPDX-License-Identifier: GPL-3.0-or-later
sub RoomInit()
    m.roomTask = invalid
    m.roomSerial = 0
    m.roomPlan = invalid
    m.roomDraft = invalid
    m.roomBanner = m.top.FindNode("roomBanner")
    m.roomText = m.top.FindNode("roomText")
    m.roomTimer = m.top.FindNode("roomTimer")
    m.roomTimer.ObserveField("fire", "RoomPoll")
    m.roomHide = m.top.FindNode("roomHide")
    m.roomHide.ObserveField("fire", "RoomHideNotice")
end sub

sub SelectRoom(entry as object)
    if entry.action = "roomMenu"
        if Val(CreateObject("roDeviceInfo").GetOSVersion().major) < 16
            m.status.text = "Watch Together requires Roku OS 16 or later."
            return
        end if
        entries = [{title:"Join with a room code", action:"roomJoin"}]
        entries.Push({title:"Host in North America", action:"roomHost", region:"na"})
        entries.Push({title:"Host in Europe", action:"roomHost", region:"eu"})
        entries.Push({title:"Host in Asia", action:"roomHost", region:"asia"})
        entries.Push({title:"Home", action:"roomHome"})
        ShowMenu("Watch Together", "The public relay gets your display name, shared title, video duration and playback status. Everyone opens their own copy. Choose a library video or MP4.", entries, "room")
    else if entry.action = "roomHost"
        m.roomDraft = {region:entry.region, code:""}
        Prompt("roomName", "Your display name in the room")
    else if entry.action = "roomJoin"
        m.roomDraft = {region:"", code:""}
        Prompt("roomCode", "Six-character room code")
    else
        m.roomDraft = invalid
        m.roomPlan = invalid
        ShowHome("")
    end if
end sub

sub RoomPrompt(field as string, value as string)
    if m.roomDraft = invalid then return
    if field = "roomCode"
        code = UCase(CreateObject("roRegex", "[-\s]", "g").ReplaceAll(value, ""))
        if RoomRelay(code, "") = ""
            m.status.text = "Check the six-character code and try joining again."
            return
        end if
        m.roomDraft.code = code
        Prompt("roomName", "Your display name in the room")
    else if field = "roomName"
        if not RoomText(value, 32)
            m.status.text = "Use 1 to 32 characters without links for your display name."
            return
        end if
        m.roomDraft.name = value
        Prompt("roomTitle", "Shared title agreed with the host")
    else if field = "roomTitle"
        if not RoomText(value, 120)
            m.status.text = "Use 1 to 120 characters without links for the shared title."
            return
        end if
        m.roomDraft.title = value
        m.roomPlan = m.roomDraft
        m.roomDraft = invalid
        ShowHome("Watch Together is ready for your next library video or MP4. Press Back during playback to leave.")
    end if
end sub

sub RoomNotice(message as string)
    m.roomText.text = message
    m.roomBanner.visible = true
    m.roomHide.control = "stop"
    m.roomHide.control = "start"
end sub

sub RoomHideNotice()
    m.roomBanner.visible = false
end sub

sub RoomEnd()
    if m.roomTask <> invalid
        m.roomTask.UnobserveField("decision")
        m.roomTask.cancel = true
        m.roomTask = invalid
        m.roomSerial = m.roomSerial + 1
        m.player.autoplayAfterSeek = m.roomAutoPlay
        m.player.notificationInterval = m.roomInterval
    end if
    m.roomTimer.control = "stop"
    m.roomHide.control = "stop"
    m.roomBanner.visible = false
end sub

sub RoomBegin(index as integer, format as string)
    if m.roomPlan = invalid then return
    plan = m.roomPlan
    m.roomPlan = invalid
    if m.screen = "channels" or (index < 0 and LCase(format) <> "mp4")
        RoomNotice("Room cancelled. Choose a library video or a direct MP4.")
        return
    end if
    m.roomSummary = ""
    m.roomTask = CreateObject("roSGNode", "RoomTask")
    m.roomSerial = m.roomSerial + 1
    plan.serial = m.roomSerial
    m.roomTask.plan = plan
    m.roomTask.ObserveField("decision", "OnRoomDecision")
    m.roomAutoPlay = m.player.autoplayAfterSeek
    m.roomInterval = m.player.notificationInterval
    m.player.notificationInterval = 0.25
    m.roomDuration = 0
    m.roomWait = 0
    m.roomTimer.control = "start"
    RoomNotice("Waiting for video duration…")
end sub

sub RoomPoll()
    if m.roomTask = invalid then return
    state = m.player.state
    duration = Int(m.player.duration * 1000 + 0.5)
    if m.roomDuration = 0
        m.roomWait = m.roomWait + 1
        if m.roomWait > 120 or duration > 604800000
            RoomEnd()
            RoomNotice("Room cancelled. Select a seekable video up to seven days long.")
            return
        end if
        if duration <= 0 or (state <> "playing" and state <> "paused") then return
        m.roomDuration = duration
        plan = m.roomTask.plan
        plan.duration = duration
        m.roomTask.plan = plan
        if state = "playing" then m.player.control = "pause"
        m.roomTask.sample = RoomSample("paused")
        m.roomTask.control = "run"
        RoomNotice("Connecting to the room…")
    else if duration > 0 and Abs(duration - m.roomDuration) > 1500
        RoomEnd()
        RoomNotice("Video duration changed. Left the room.")
    else
        m.roomTask.sample = RoomSample(state)
    end if
end sub

function RoomSample(state as string) as object
    position = Int(m.player.position * 1000 + 0.5)
    if position < 0 then position = 0
    if position > m.roomDuration then position = m.roomDuration
    return {state:state, position:position}
end function

sub OnRoomDecision(event as object)
    result = event.GetData()
    if m.roomTask = invalid or result.serial <> m.roomSerial then return
    if result.failure <> invalid
        RoomEnd()
        RoomNotice(result.failure)
        return
    end if
    if result.notice <> invalid
        m.roomSummary = result.notice + "  •  Back to leave"
        RoomNotice(m.roomSummary)
    end if
    if result.playing = invalid then return
    if not result.playing and m.player.state = "playing" then m.player.control = "pause"
    if result.seek <> invalid
        m.player.autoplayAfterSeek = result.playing
        m.player.seek = result.seek / 1000.0
    else if result.playing and m.player.state = "paused"
        m.player.control = "resume"
    end if
end sub
