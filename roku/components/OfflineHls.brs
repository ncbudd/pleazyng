' SPDX-License-Identifier: GPL-3.0-or-later
' Record one public, clear MPEG-TS rendition. A playlist cannot redirect
' the recorder to another origin or introduce credentials or key requests.
function CaptureList(url as string, body as string) as dynamic
    if Len(url) > 340 or Len(body) > 65536 then return invalid
    parts = CreateObject("roRegex", "^(https://[a-zA-Z0-9.-]+(:[0-9]{1,5})?)(/[a-zA-Z0-9._~/-]*/|/)[a-zA-Z0-9._~-]+[.]m3u8$", "i").Match(url)
    if parts.Count() < 4 then return invalid
    origin = parts[1]
    base = origin + parts[3]
    if CreateObject("roRegex", "(^|/)[.][.]?/", "").IsMatch(parts[3]) then return invalid
    safe = CreateObject("roRegex", "^/?[a-zA-Z0-9_~-][a-zA-Z0-9._~/-]*[.]ts$", "i")
    sequence = CreateObject("roRegex", "^#EXT-X-MEDIA-SEQUENCE:([0-9]{1,10})$", "")
    header = false
    number = -1
    duration = 0
    durations = []
    extinf = CreateObject("roRegex", "^#EXTINF:([0-9]{1,2}([.][0-9]+)?),", "")
    finished = false
    paths = []
    refresh = 2000
    for each raw in body.Split(Chr(10))
        line = raw.Trim()
        if line <> ""
            if not header
                if line <> "#EXTM3U" then return invalid
                header = true
            else if finished
                return invalid
            else if Left(line, 8) = "#EXTINF:"
                matchTime = extinf.Match(line)
                if duration <> 0 or matchTime.Count() < 2 then return invalid
                ' Never let a partial millisecond round below the timer cost.
                pieces = matchTime[1].Split(".")
                duration = Int(Val(pieces[0])) * 1000
                if pieces.Count() > 1
                    duration = duration + Int(Val(Left(pieces[1] + "000", 3)))
                    if Len(pieces[1]) > 3
                        if CreateObject("roRegex", "[1-9]", "").IsMatch(Mid(pieces[1], 4)) then duration = duration + 1
                    end if
                end if
                if duration < 1 or duration > 60000 then return invalid
            else if line = "#EXT-X-ENDLIST"
                finished = true
            else if Left(line, 22) = "#EXT-X-MEDIA-SEQUENCE:"
                seq = sequence.Match(line)
                if seq.Count() <> 2 or number <> -1 or paths.Count() > 0 then return invalid
                ' Val without an integer conversion can lose consecutive
                ' sequence numbers in a long-running channel.
                digits = seq[1]
                if Len(digits) = 10 and digits > "2147483000" then return invalid
                number = 0
                for n = 1 to Len(digits)
                    number = number * 10 + Asc(Mid(digits,n,1)) - 48
                end for
            else if Left(line, 22) = "#EXT-X-TARGETDURATION:"
                seconds = Val(Mid(line,23))
                if seconds < 1 or seconds > 60 then return invalid
                refresh = Int(seconds * 500)
            else if Left(line, 7) = "#EXT-X-"
                ' Refuse unknown media directives, including keys, gaps,
                ' discontinuities, maps, byte ranges and master playlists.
                if Left(line, 15) <> "#EXT-X-VERSION:" and Left(line, 21) <> "#EXT-X-PLAYLIST-TYPE:" and line <> "#EXT-X-INDEPENDENT-SEGMENTS" and Left(line, 25) <> "#EXT-X-PROGRAM-DATE-TIME:" then return invalid
            else if Left(line, 1) <> "#"
                if duration = 0 or paths.Count() >= 256 or Len(line) > 480 then return invalid
                if Left(line, Len(origin)+1) = origin + "/" then line = Mid(line,Len(origin)+1)
                if not safe.IsMatch(line) or Instr(1,line,"/../") <> 0 or Instr(1,line,"/./") <> 0 then return invalid
                if Left(line,1) = "/" then line = origin + line else line = base + line
                paths.Push(line)
                durations.Push(duration)
                duration = 0
            end if
        end if
    end for
    if number < 0 and finished then number = 0
    if number < 0 or duration <> 0 or paths.Count() = 0 then return invalid
    return {first:number, paths:paths, durations:durations, finished:finished, refresh:refresh}
end function

function CaptureRemaining(startAt as integer, endAt as integer, now as integer) as integer
    if now < startAt then return -1
    if now >= endAt then return 0
    return (endAt - now) * 1000
end function

function CaptureIndex(playlist as object, wanted as integer) as integer
    if wanted < 0
        if playlist.finished or playlist.paths.Count() <= 3 then return 0
        return playlist.paths.Count() - 3
    end if
    index = wanted - playlist.first
    if index < 0 or index > playlist.paths.Count() then return -1
    return index
end function

function CapturePackets(data as object) as boolean
    if data.Count() = 0 or data.Count() mod 188 <> 0 then return false
    for i = 0 to data.Count() - 1 step 188
        if data[i] <> 71 or data[i+1] >= 128 or data[i+3] >= 64 then return false
        flags = data[i+3] and 48
        if flags = 0 then return false
        if flags = 32 and data[i+4] <> 183 then return false
        if flags = 48 and data[i+4] > 182 then return false
    end for
    return true
end function
