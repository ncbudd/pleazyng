' SPDX-License-Identifier: GPL-3.0-or-later
sub CheckRoom(ok as boolean, label as string)
    if not ok
        print "FAILED " + label
        stop
    end if
end sub

function JoinFixture(owner as boolean) as object
    members = [{peerId:"user",host:owner,connected:true}]
    if not owner then members.Push({peerId:"host",host:true,connected:true})
    row = {code:"23A456",rev:1,epoch:1,participants:members,phase:"playing",positionMs:1000,atMs:1798648614521&,rate:1}
    media = {kind:"video",title:"Trailer",durationMs:60000}
    if owner
        row.epoch = 0
        row.phase = "idle"
        row.positionMs = 0
        media = invalid
    end if
    return {type:"joined",room:row,code:"23A456",you:{peerId:"user"},media:media}
end function

function StartRoomTest(owner as boolean, sample as object) as object
    plan = {name:"Test",title:"Trailer",code:"23A456",region:"",duration:60000}
    if owner
        plan.code = ""
        plan.region = "na"
    end if
    s = RoomSession(plan)
    CheckRoom(RoomTick(s,0,sample).messages[0].type = "ping", "ping")
    CheckRoom(RoomTick(s,20,sample,{type:"pong",id:2,serverTime:0}).messages.Count() = 0, "stale pong")
    hello = RoomTick(s,100,sample,{type:"pong",id:1,serverTime:1798648614521&}).messages[0]
    CheckRoom(hello.name = "Test" and hello.client = "Pleazyng-Roku/1", "hello")
    if owner
        CheckRoom(hello.type = "create" and hello.Count() = 3, "private create")
    else
        CheckRoom(hello.type = "join" and hello.Count() = 4 and hello.code = "23A456", "private join")
    end if
    return s
end function

sub Main()
    CheckRoom(RoomRelay("23A456","") = "wss://na.relay.openwatch.party/v1/ws", "NA")
    CheckRoom(RoomRelay("FA2345","") = "wss://eu.relay.openwatch.party/v1/ws", "EU")
    CheckRoom(RoomRelay("PZZZZZ","") = "wss://asia.relay.openwatch.party/v1/ws", "Asia")
    for each code in ["","123456","23L456","X23456","abcdef","23456","2345678",{},invalid]
        CheckRoom(RoomRelay(code,"") = "", "code rejection")
    end for
    CheckRoom(RoomText("An episode",120), "plain title")
    for each label in ["","https://server.com","one"+Chr(10)+"two","a"+Chr(8238),"twelve"]
        CheckRoom(not RoomText(label,5), "label rejection")
    end for
    CheckRoom(not RoomText("https://server.com",120), "URL")
    sample = {position:0,state:"paused"}
    s = StartRoomTest(false,sample)
    for each key in ["peer","owner","connected","duplicate","epoch","rev","rate","atMs","positionMs","title","durationMs","kind","code","media","phase"]
        msg = JoinFixture(false)
        if key = "peer" then msg.you.peerId = "other"
        if key = "owner" then msg.room.participants[1].host = false
        if key = "connected" then msg.room.participants[0].connected = false
        if key = "duplicate" then msg.room.participants.Push(msg.room.participants[0])
        if key = "epoch" then msg.room.epoch = -1
        if key = "rev" then msg.room.rev = 0
        if key = "rate" then msg.room.rate = 2
        if key = "atMs" then msg.room.atMs = "0"
        if key = "positionMs" then msg.room.positionMs = 60001
        if key = "title" then msg.media.title = "Other"
        if key = "durationMs" then msg.media.durationMs = 61501
        if key = "kind" then msg.media.kind = "audio"
        if key = "code" then msg.room.code = "23A455"
        if key = "media" then msg.Delete("media")
        if key = "phase" then msg.room.phase = "idle"
        CheckRoom(RoomTick(s,120,sample,msg).failure <> invalid, key)
    end for
    msg = JoinFixture(false)
    msg.media.durationMs = 61500
    result = RoomTick(s,150,sample,msg)
    CheckRoom(result.messages[0].match.deltaMs = -1500 and result.messages[0].player = "ready", "match tolerance")
    CheckRoom(result.playing and result.seek = 1100, "64-bit clock")
    row = msg.room
    row.type = "room"
    row.positionMs = 55555
    CheckRoom(RoomTick(s,200,sample,row).seek = invalid, "stale revision")
    row.rev = 2
    row.positionMs = 4000
    row.phase = "paused"
    result = RoomTick(s,300,{position:1000,state:"playing"},row)
    CheckRoom(result.playing = false and result.seek = 4000, "guest pause")
    result = RoomTick(s,400,{position:1200,state:"buffering"})
    CheckRoom(result.messages[0].player = "buffering" and result.seek = invalid, "buffer")
    result = RoomTick(s,2000,{position:20000,state:"playing"})
    CheckRoom(result.seek = 4000 and not result.playing and result.messages.Count() = 1, "guest follows")
    row.rev = 3
    row.phase = "playing"
    row.atMs = 1798648617521&
    CheckRoom(RoomTick(s,2500,{position:4000,state:"paused"},row).playing = invalid, "scheduled wait")
    CheckRoom(RoomTick(s,3100,{position:4000,state:"paused"}).playing = true, "scheduled resume")
    CheckRoom(RoomTick(s,3200,sample,{type:"closed"}).failure <> invalid, "closed")
    CheckRoom(RoomTick(s,15300,sample).failure <> invalid, "timeout")

    s = StartRoomTest(true,sample)
    msg = JoinFixture(true)
    result = RoomTick(s,150,sample,ParseJson(FormatJson(msg)))
    published = result.messages[0]
    CheckRoom(published.type = "setMedia" and published.media.title = "Trailer", "publish")
    CheckRoom(published.media.Count() = 3 and published.media.durationMs = 60000, "metadata privacy")
    row = msg.room
    row.rev = 2
    row.epoch = 1
    row.phase = "paused"
    row.type = "room"
    row.media = {title:"Trailer",kind:"video",durationMs:60000}
    result = RoomTick(s,200,sample,row)
    CheckRoom(result.messages[0].player = "ready", "host ready")
    sample.state = "playing"
    result = RoomTick(s,350,sample)
    CheckRoom(result.messages[0].type = "play", "host play")
    CheckRoom(RoomTick(s,500,sample).messages.Count() = 0, "no echo")
    row.rev = 3
    row.phase = "playing"
    row.atMs = 1798648615071&
    result = RoomTick(s,600,sample,row)
    sample.position = 12000
    result = RoomTick(s,900,sample)
    CheckRoom(result.messages[0].type = "seek" and result.messages[0].positionMs = 12000, "host seek")
    row.rev = 4
    row.positionMs = 12000
    row.atMs = 1798648615471&
    result = RoomTick(s,1000,sample,row)
    sample.state = "paused"
    CheckRoom(RoomTick(s,1200,sample).messages[0].type = "pause", "host pause")
    row.rev = 5
    row.epoch = 2
    row.media = invalid
    row.positionMs = 0
    row.phase = "idle"
    CheckRoom(RoomTick(s,1300,sample,row).failure <> invalid, "media cleared")
    print "Roku Watch Together host, guest, privacy, timing and rejection checks passed"
end sub
