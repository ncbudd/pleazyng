' SPDX-License-Identifier: GPL-3.0-or-later
' Open Watch Party v1. The room receives a manually chosen label and clock,
' never a ContentNode, media URL, credential or server-specific identifier.
function RoomText(value as dynamic, limit as integer) as boolean
    if GetInterface(value, "ifString") = invalid then return false
    if Len(value) = 0 or Len(value) > limit then return false
    return not CreateObject("roRegex", "[\x00-\x1f\x7f-" + Chr(159) + Chr(1564) + Chr(8206) + Chr(8207) + Chr(8234) + "-" + Chr(8238) + Chr(8294) + "-" + Chr(8297) + "]|://", "").IsMatch(value)
end function

function RoomRelay(code as dynamic, region as string) as string
    if GetInterface(code, "ifString") = invalid then return ""
    if code <> ""
        if not CreateObject("roRegex", "^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$", "").IsMatch(code) then return ""
        prefix = Left(code, 1)
        region = ""
        if Instr(1, "2345678", prefix) > 0 then region = "na"
        if Instr(1, "9ABCDEF", prefix) > 0 then region = "eu"
        if Instr(1, "GHJKMNP", prefix) > 0 then region = "asia"
    end if
    if region <> "na" and region <> "eu" and region <> "asia" then return ""
    return "wss://" + region + ".relay.openwatch.party/v1/ws"
end function

function RoomNumber(value as dynamic) as boolean
    kind = Type(value)
    if kind <> "Integer" and kind <> "roInt" and kind <> "LongInteger" and kind <> "roLongInteger" then return false
    return value >= 0 and value <= 9007199254740991&
end function

function RoomBool(value as dynamic) as boolean
    return Type(value) = "Boolean" or Type(value) = "roBoolean"
end function

function RoomPeer(value as dynamic) as boolean
    if GetInterface(value, "ifString") = invalid then return false
    return CreateObject("roRegex", "^[A-Za-z0-9_-]{1,16}$", "").IsMatch(value)
end function

function RoomSnapshot(msg as object, previous as dynamic, plan as object) as dynamic
    joining = msg.type = "joined"
    if joining <> (previous = invalid) then return invalid
    row = msg
    if joining then row = msg.room
    if Type(row) <> "roAssociativeArray" then return invalid
    if not RoomNumber(row.rev) or not RoomNumber(row.epoch) then return invalid
    if row.rev = 0 then return invalid
    if not joining
        if row.rev <= previous.rev or row.epoch < previous.epoch then return {stale:true}
    end if
    relay = RoomRelay(row.code, "")
    if relay = "" or relay <> RoomRelay(plan.code, plan.region) then return invalid
    if plan.code <> "" and row.code <> plan.code then return invalid
    if joining
        if Type(msg.you) <> "roAssociativeArray" then return invalid
        if GetInterface(msg.code, "ifString") = invalid then return invalid
        if msg.code <> row.code then return invalid
        peer = msg.you.peerId
    else
        if row.code <> previous.code then return invalid
        peer = previous.peer
    end if
    if not RoomPeer(peer) or Type(row.participants) <> "roArray" then return invalid
    if row.participants.Count() > 256 then return invalid
    ids = {}
    ids.SetModeCaseSensitive()
    hosts = 0
    online = 0
    owner = invalid
    for each member in row.participants
        if Type(member) <> "roAssociativeArray" then return invalid
        if not RoomPeer(member.peerId) or not RoomBool(member.host) or not RoomBool(member.connected) then return invalid
        if ids.DoesExist(member.peerId) then return invalid
        ids[member.peerId] = true
        if member.host then hosts = hosts + 1
        if member.connected
            online = online + 1
            if member.peerId = peer then owner = member.host
        end if
    end for
    if owner = invalid or hosts <> 1 then return invalid
    if joining and plan.code = "" and not owner then return invalid
    if GetInterface(row.phase, "ifString") = invalid then return invalid
    if row.phase <> "playing" and row.phase <> "paused" and row.phase <> "idle" and row.phase <> "waiting" then return invalid
    if not RoomNumber(row.positionMs) or not RoomNumber(row.atMs) then return invalid
    if not RoomNumber(row.rate) and Type(row.rate) <> "Float" and Type(row.rate) <> "Double" then return invalid
    if row.rate <> 1 then return invalid
    changed = joining
    if not joining then changed = row.epoch <> previous.epoch
    if changed
        if not msg.DoesExist("media") then return invalid
        duration = 0
        if msg.media <> invalid
            item = msg.media
            if Type(item) <> "roAssociativeArray" then return invalid
            if GetInterface(item.kind, "ifString") = invalid or GetInterface(item.title, "ifString") = invalid then return invalid
            if item.kind <> "movie" and item.kind <> "episode" and item.kind <> "video" then return invalid
            if item.title <> plan.title or not RoomNumber(item.durationMs) then return invalid
            duration = item.durationMs
            if duration < 1 or duration > 604800000 then return invalid
            if Abs(plan.duration - duration) > 1500 then return invalid
        end if
    else
        duration = previous.duration
    end if
    if (duration = 0) <> (row.phase = "idle") or row.positionMs > duration then return invalid
    return {peer:peer, host:owner, code:row.code, count:online, rev:row.rev, epoch:row.epoch, duration:duration, phase:row.phase, position:row.positionMs, atMs:row.atMs}
end function

function RoomSession(plan as object) as object
    return {plan:plan, room:invalid, ping:0, sent:-5000, pong:0, requested:false, shift:0, hold:0, following:true, status:"", lastStatus:0}
end function

' Return actions for the socket and the Video node separately so that a
' relay cannot name a player field, action, URL or command to execute.
function RoomTick(s as object, nowMs as integer, sample as object, msg = invalid as dynamic) as object
    out = {messages:[]}
    if nowMs - s.pong > 15000 or (s.room = invalid and nowMs > 20000) then return {failure:"Room timed out. Rejoin to retry."}
    if nowMs - s.sent >= 5000
        s.sent = nowMs
        s.ping = s.ping + 1
        out.messages.Push({type:"ping", id:s.ping})
    end if
    plan = s.plan
    bad = {failure:"Check the room code, shared title, duration and normal playback speed."}
    if msg <> invalid
        if Type(msg) <> "roAssociativeArray" then return bad
        if GetInterface(msg.type, "ifString") = invalid then return bad
        if msg.type = "pong"
            if not RoomNumber(msg.id) or not RoomNumber(msg.serverTime) then return bad
            if msg.id = s.ping and nowMs - s.sent <= 1500
                s.pong = nowMs
                s.shift = msg.serverTime - Int((nowMs + s.sent) / 2)
                if not s.requested
                    hello = {type:"create", name:plan.name, client:"Pleazyng-Roku/1"}
                    if plan.code <> ""
                        hello.type = "join"
                        hello.code = plan.code
                    end if
                    out.messages.Push(hello)
                    s.requested = true
                end if
            end if
        else if msg.type = "closed" or msg.type = "error"
            return {failure:"Room closed or request declined."}
        else if msg.type = "joined" or msg.type = "room"
            if not s.requested then return bad
            room = RoomSnapshot(msg, s.room, plan)
            if room = invalid then return bad
            if room.stale = true then return out
            if s.room <> invalid
                if s.room.duration > 0 and room.duration = 0 then return {failure:"The host cleared the video."}
                if s.room.epoch <> room.epoch then s.status = ""
            end if
            if msg.type = "joined" and plan.code = ""
                media = {kind:"video", title:plan.title, durationMs:plan.duration}
                out.messages.Push({type:"setMedia", media:media, positionMs:sample.position})
            end if
            if s.room = invalid or s.summary <> RoomSummary(room) then out.notice = RoomSummary(room)
            s.summary = RoomSummary(room)
            s.room = room
            s.following = true
            s.hold = 0
        end if
    end if
    room = s.room
    if room = invalid then return out
    state = "ready"
    if sample.state <> "playing" and sample.state <> "paused" then state = "buffering"
    if room.duration = 0 then state = "idle"
    if state <> s.status or nowMs - s.lastStatus >= 10000
        match = invalid
        if room.duration > 0 then match = {state:"matched", deltaMs:plan.duration - room.duration}
        out.messages.Push({type:"status", epoch:room.epoch, player:state, offsetMs:0, match:match})
        s.status = state
        s.lastStatus = nowMs
    end if
    if state <> "ready" or nowMs < s.hold then return out
    elapsed = (s.shift + nowMs) - room.atMs
    playing = room.phase = "playing" and elapsed >= 0
    target = room.position
    if playing then target = target + elapsed
    if target > room.duration then target = room.duration
    if target > plan.duration then target = plan.duration
    here = sample.position
    if here > room.duration then here = room.duration
    drift = Abs(here - target)
    running = sample.state = "playing"
    if room.host and not s.following and elapsed >= 0 and room.phase <> "waiting" and (running <> playing or drift > 1600)
        if running = playing
            out.messages.Push({type:"seek", positionMs:here})
        else if running
            out.messages.Push({type:"play"})
        else
            out.messages.Push({type:"pause", positionMs:here})
        end if
        s.hold = nowMs + 1000
        s.following = true
        return out
    end if
    if drift > 900 then out.seek = target
    if running <> playing or drift > 900
        out.playing = playing
        s.hold = nowMs + 1000
    else if room.phase <> "playing" or playing
        s.following = false
    end if
    return out
end function

function RoomSummary(room as object) as string
    role = "Following host"
    if room.host then role = "Hosting"
    return room.code + "  •  " + role + "  •  " + room.count.ToStr() + " connected"
end function
