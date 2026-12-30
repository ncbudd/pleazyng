' SPDX-License-Identifier: GPL-3.0-or-later
function BookPages(body as string) as object
    pages = []
    if Len(body)>2097152 or body.Trim()="" then return pages
    offset = 1
    while offset<=Len(body)
        chunk = Mid(body,offset,1200)
        n = Len(chunk)
        if n=1200
            for i = n to 850 step -1
                c = Mid(chunk,i,1)
                if c=" " or c=Chr(10)
                    n=i
                    exit for
                end if
            end for
        end if
        if n=0 then exit while
        pages.Push(Left(chunk,n))
        offset += n
    end while
    return pages
end function
