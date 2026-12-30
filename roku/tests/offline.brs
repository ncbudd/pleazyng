' SPDX-License-Identifier: GPL-3.0-or-later
sub CheckCopy(ok as boolean, label as string)
    if not ok
        print "FAILED " + label
        stop
    end if
end sub

sub Main()
    CheckCopy(OfflineMinutes("0",0,1440) = 0 and OfflineMinutes("1440",0,1440) = 1440, "timer range")
    for each value in ["-1","1.5","1e2","1441",""]
        CheckCopy(OfflineMinutes(value,0,1440) = -1, "invalid timer")
    end for
    CheckCopy(OfflineMinutes("0",1,30) = -1 and OfflineMinutes("31",1,30) = -1, "clip length")
    CheckCopy(OfflineExtension("https://m.example:443/file.M4B") = "m4b", "M4B")
    for each url in ["https://a:b@media.org/m.mp4","http://media.org/m.mp4","https://media.org/a.m3u8","https://media.org/file.mp3?k=x","https://media.org/stream.ts","https://media.org/m.mp4#x",invalid,{}]
        CheckCopy(OfflineExtension(url) = "", "unsafe source")
    end for
    headers = {"content-length":"8388608","content-type":"audio/mpeg; charset=binary"}
    CheckCopy(OfflineLength(headers,"mp3") = 8388608, "maximum")
    CheckCopy(OfflineLength(headers,"mp4") = 0, "wrong media")
    for each value in ["0","-1","4","1e6","2048x","8388609","9999999999",[],invalid]
        headers["content-length"] = value
        CheckCopy(OfflineLength(headers,"mp3") = 0, "length")
    end for
    headers["content-length"] = "1024"
    headers["transfer-encoding"] = "chunked"
    CheckCopy(OfflineLength(headers,"mp3") = 0, "chunked")
    headers.Delete("transfer-encoding")
    headers["content-encoding"] = "gzip"
    CheckCopy(OfflineLength(headers,"mp3") = 0, "compression")
    CheckCopy(OfflineSignature([0,0,0,24,102,116,121,112,0,0,0,0],"mp4"), "ftyp")
    CheckCopy(OfflineSignature([73,68,51,0,0,0,0,0,0,0,0,0],"mp3"), "ID3")
    CheckCopy(OfflineSignature([255,251,192,0,0,0,0,0,0,0,0,0],"mp3"), "MPEG")
    CheckCopy(not OfflineSignature([60,104,116,109,108,62,0,0,0,0,0,0],"mp4"), "HTML")
    item = {id:"737ba7a7-0487-471e-b770-aec4c9257ad1",title:"Audio",size:130,ext:"m4a"}
    CheckCopy(OfflineMetadata(ParseJson(FormatJson(item))), "metadata round trip")
    item.ext = "../../private"
    CheckCopy(not OfflineMetadata(item), "traversal")
    item.ext = "mp3"
    item.title = "https://host/"
    CheckCopy(not OfflineMetadata(item), "link")
    CheckCopy(not OfflineMetadata({}) and not OfflineMetadata(invalid), "evicted index")
    rows = [{slot:2,size:8388608},{slot:0,size:4194304}]
    CheckCopy(OfflineSlot(rows,4194304) = 1, "empty slot")
    CheckCopy(OfflineSlot(rows,4194305) = -1, "total limit")
    rows.Push({slot:1,size:100})
    rows.Push({slot:3,size:100})
    CheckCopy(OfflineSlot(rows,100) = -1, "full")
    print "Roku offline source, size, type, signature and quota checks passed"
end sub
