' SPDX-License-Identifier: GPL-3.0-or-later
sub CheckHls(ok as boolean, label as string)
    if not ok
        print "FAILED " + label
        stop
    end if
end sub

sub Main()
    nl = Chr(10)
    origin = "https://media.example:8443"
    url = origin + "/shows/tv.m3u8"
    head = "#EXTM3U" + nl + "#EXT-X-VERSION:3" + nl + "#EXT-X-MEDIA-SEQUENCE:1700123457" + nl + "#EXT-X-TARGETDURATION:6" + nl
    segment = "#EXTINF:5.50," + nl
    body = head + segment + "one.ts" + nl + segment + "/stream/two.ts" + nl + segment + origin + "/three.ts" + nl
    live = CaptureList(url,body)
    CheckHls(live <> invalid, "valid HLS")
    CheckHls(live.durations[1] = 5500, "segment duration in milliseconds")
    edge = CaptureList(url,head+"#EXTINF:2.0000001,"+nl+"a.ts"+nl+"#EXTINF:2.001000,"+nl+"b.ts")
    CheckHls(edge.durations[0] = 2001 and edge.durations[1] = 2001, "fractional millisecond budget")
    CheckHls(CaptureList(url,head+"#EXTINF:60.00001,"+nl+"a.ts") = invalid, "segment above maximum")
    CheckHls(CaptureRemaining(100,160,99) = -1, "pending")
    CheckHls(CaptureRemaining(100,160,100) = 60000, "due")
    CheckHls(CaptureRemaining(100,160,130) = 30000, "late start")
    CheckHls(CaptureRemaining(100,160,160) = 0, "expired")
    CheckHls(live.first = 1700123457 and live.refresh = 3000, "sequence and refresh")
    CheckHls(live.paths[0] = origin + "/shows/one.ts" and live.paths[1] = origin + "/stream/two.ts" and live.paths[2] = origin + "/three.ts", "absolute and relative paths")
    CheckHls(CaptureIndex(live,-1) = 0, "start live")
    longer = CaptureList(url,body + segment + "four.ts" + nl + segment + "five.ts" + nl)
    CheckHls(CaptureIndex(longer,-1) = 2, "start with three whole segments")
    CheckHls(CaptureIndex(live,1700123460) = 3, "wait")
    CheckHls(CaptureIndex(live,1700123455) = -1 and CaptureIndex(live,1700123461) = -1, "gap or rollback")
    vod = CaptureList(url,body + "#EXT-X-ENDLIST" + nl)
    CheckHls(vod.finished and CaptureIndex(vod,-1) = 0, "start VOD")
    for each tag in ["KEY:METHOD=AES-128","SESSION-KEY:METHOD=SAMPLE-AES","STREAM-INF:BANDWIDTH=1","MAP:URI=init","DISCONTINUITY","BYTERANGE:100","GAP","MEDIA-SEQUENCE:1"]
        CheckHls(CaptureList(url,head+"#EXT-X-"+tag+nl+segment+"a.ts") = invalid, "unsupported " + tag)
    end for
    for each bad in ["../a.ts","a/../b.ts","//evil.net/a.ts","https://evil.net/a.ts","https://media.example:8443.evil.net/a.ts","http://media.example:8443/a.ts","a.ts?token=1","a.ts#frag","a.mp4","a.key","%2e%2e/a.ts"]
        CheckHls(CaptureList(url,head+segment+bad) = invalid, "unsafe segment " + bad)
    end for
    data = []
    for i = 1 to 2
        data.Push(71)
        data.Push(64)
        data.Push(0)
        data.Push(16)
        for j = 1 to 184
            data.Push(0)
        end for
    end for
    CheckHls(CapturePackets(data), "transport packets")
    data[191] = 48
    data[192] = 183
    CheckHls(not CapturePackets(data), "invalid adaptation length")
    data[191] = 32
    CheckHls(CapturePackets(data), "adaptation only")
    data[191] = 144
    CheckHls(not CapturePackets(data), "scrambled")
    data[191] = 16
    data[188] = 0
    CheckHls(not CapturePackets(data), "sync loss")
    data[188] = 71
    data.Pop()
    CheckHls(not CapturePackets(data), "partial packet")
    print "Roku HLS capture, live sequence, origin, packet and encryption checks passed"
end sub
