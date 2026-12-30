' SPDX-License-Identifier: GPL-3.0-or-later
sub Init()
    m.top.functionName = "RunRoom"
end sub

sub RunRoom()
    plan = m.top.plan
    failure = "Watch Together requires a Roku with secure WebSocket support."
    try
        socket = CreateObject("roWebSocket")
        if socket <> invalid
            failure = "Could not connect to the room. Check your connection and rejoin."
            failure = RoomConnect(socket, plan, failure)
            socket.Close()
        end if
    catch error
        ' Keep playback available on older firmware and malformed replies.
    end try
    if not m.top.cancel then m.top.decision = {serial:plan.serial, failure:failure}
end sub

function RoomConnect(socket as object, plan as object, lost as string) as string
    port = CreateObject("roMessagePort")
    socket.SetMessagePort(port)
    socket.SetCertificatesFile("common:/certs/ca-bundle.crt")
    if not socket.EnableHostVerification(true) then return lost
    if not socket.EnablePeerVerification(true) then return lost
    url = RoomRelay(plan.code, plan.region)
    if url = "" then return lost
    if not socket.SetUrl(url) then return lost
    if not socket.Open() then return lost
    clock = CreateObject("roTimespan")
    clock.Mark()
    session = RoomSession(plan)
    opened = false
    tickAt = 0
    while not m.top.cancel
        event = Wait(100, port)
        nowMs = clock.TotalMilliseconds()
        msg = invalid
        if Type(event) = "roWebSocketEvent"
            kind = event.GetType()
            if kind = 2 or kind = 3 or kind = 6 then return lost
            if kind = 1 then opened = true
            if kind = 5
                data = event.GetInfo()
                if GetInterface(data.Text, "ifString") = invalid then return lost
                if Len(data.Text) > 65536 then return lost
                msg = ParseJson(data.Text)
                if Type(msg) <> "roAssociativeArray" then return lost
            end if
        end if
        if not opened and nowMs > 15000 then return lost
        if opened and (msg <> invalid or nowMs >= tickAt)
            tickAt = nowMs + 200
            output = RoomTick(session, nowMs, m.top.sample, msg)
            if output.failure <> invalid then return output.failure
            for each envelope in output.messages
                socket.Send(FormatJson(envelope))
            end for
            if output.notice <> invalid or output.playing <> invalid
                output.Delete("messages")
                output.serial = plan.serial
                m.top.decision = output
            end if
        end if
    end while
    if opened then socket.Send(FormatJson({type:"leave"}))
    return ""
end function
