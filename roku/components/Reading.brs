' SPDX-License-Identifier: GPL-3.0-or-later
function PublicDocument(url as string, captions as boolean) as boolean
    if Len(url) > 500 then return false
    suffix = "txt"
    if captions then suffix = "(srt|ttml|dfxp)"
    return CreateObject("roRegex", "^https://[a-z0-9.-]+(:[0-9]{1,5})?/[a-z0-9._~/-]*[.]"+suffix+"$", "i").IsMatch(url)
end function

function CaptionList(url as string, token as string, mapped as boolean, row as integer) as dynamic
    if token <> "" or mapped or row >= 0 or not PublicDocument(url,true) then return invalid
    return [{Language:"und",Description:"External subtitles",TrackName:url}]
end function

function BookPosition(data as dynamic, id as string, count as integer) as integer
    if Type(data)<>"roArray" then return 0
    for each item in data
        if Type(item)="roAssociativeArray"
            if item.id=id and GetInterface(item.page,"ifInt")<>invalid
                if item.page>=0 and item.page<count then return item.page
            end if
        end if
    end for
    return 0
end function

sub BookOpen(data as dynamic)
    if data=invalid
        ShowHome("Cannot open the text. Check the HTTPS address and 2 MiB size limit.")
        return
    end if
    pages=data.pages
    if pages.Count()=0
        ShowHome("No readable text found.")
        return
    end if
    if m.audioCurrent<>invalid then LeaveAudio("")
    m.status.text=""
    m.bookStore=CreateObject("roRegistrySection","Reading")
    marks=[]
    if m.bookStore.Exists("pages") then marks=ParseJson(m.bookStore.Read("pages"))
    if Type(marks)<>"roArray" then marks=[]
    m.bookMarks=marks
    m.bookId=data.id
    m.readingPages=pages
    m.bookPanel=m.top.FindNode("bookPanel")
    m.bookPanel.visible=true
    BookTurn(BookPosition(marks,data.id,pages.Count()))
end sub

sub BookTurn(index as integer)
    if index<0 or index>=m.readingPages.Count() then return
    m.bookPage=index
    m.top.FindNode("bookPage").text=(index+1).ToStr()+" / "+m.readingPages.Count().ToStr()+"     Left / Right   Page     Up / Down   Scroll     Back   Close"
    if m.bookText<>invalid then m.bookPanel.RemoveChild(m.bookText)
    m.bookText=CreateObject("roSGNode","ScrollableText")
    m.bookText.width=1590
    m.bookText.height=820
    m.bookText.translation=[156,86]
    m.bookText.text=m.readingPages[index]
    m.bookPanel.AppendChild(m.bookText)
    m.bookText.SetFocus(true)
end sub

function BookKey(key as string, press as boolean) as boolean
    if not press then return false
    if key="left"
        BookTurn(m.bookPage-1)
    else if key="right"
        BookTurn(m.bookPage+1)
    else if key="back"
        marks=[{id:m.bookId,page:m.bookPage}]
        for each mark in m.bookMarks
            if Type(mark)="roAssociativeArray" and marks.Count()<8
                if GetInterface(mark.id,"ifString")<>invalid and GetInterface(mark.page,"ifInt")<>invalid
                    if mark.id<>m.bookId and Len(mark.id)=64 then marks.Push({id:mark.id,page:mark.page})
                end if
            end if
        end for
        ok=m.bookStore.Write("pages",FormatJson(marks)) and m.bookStore.Flush()
        m.bookPanel.visible=false
        m.bookPanel.RemoveChild(m.bookText)
        m.bookText=invalid
        m.readingPages=invalid
        m.menu.SetFocus(true)
        if not ok then m.status.text="Reading position could not be saved."
    else
        return false
    end if
    return true
end function
