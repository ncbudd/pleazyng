sub Main()
    if RokuSha256Hex(String(64,"A"))<>String(64,"a") then BadRead()
    if RokuSha256Hex(String(32,"a"))<>"" then BadRead()
    if RokuSha256Hex(String(64,"z"))<>"" then BadRead()
    if RokuSha256Hex(invalid)<>"" then BadRead()
    videoCaption="https://example.org/captions.srt"
    if not PublicDocument("https://example.org:8068/text.txt",false) then BadRead()
    if PublicDocument("https://example.org/text.txt?token=x",false) then BadRead()
    if PublicDocument("https://u:p@example.org/text.txt",false) then BadRead()
    if PublicDocument("https://example.org/text.txt",true) then BadRead()
    if PublicDocument("http://example.org/a.srt",true) then BadRead()
    if CaptionList(videoCaption,"token",false,-1)<>invalid then BadRead()
    if CaptionList(videoCaption,"",true,-1)<>invalid then BadRead()
    if CaptionList(videoCaption,"",false,2)<>invalid then BadRead()
    tracks=CaptionList(videoCaption,"",false,-1)
    if tracks.Count()<>1 or tracks[0].TrackName<>videoCaption then BadRead()
    text=String(940,"a")+Chr(10)+String(1320,"b")+" end"
    pages=BookPages(text)
    if pages.Count()<>3 or pages.Join("")<>text then BadRead()
    if Len(pages[0])<>941 then BadRead()
    marks=[{id:"first",page:2},{id:"other",page:3}]
    if BookPosition(marks,"first",3)<>2 then BadRead()
    if BookPosition(marks,"other",3)<>0 then BadRead()
    if BookPosition(marks,"missing",3)<>0 then BadRead()
    print "Roku text pagination, resume, caption metadata and credential isolation passed"
end sub

sub BadRead()
    print "Unexpected caption or text result"
    missing=invalid
    missing.fail()
end sub
