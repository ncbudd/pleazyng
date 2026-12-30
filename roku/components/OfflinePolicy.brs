' SPDX-License-Identifier: GPL-3.0-or-later
' Only explicit public media is eligible. Do not copy playback sessions,
' authenticated resources, podcast enclosures, HLS fragments or playlists.
function OfflineMinutes(value as string, minimum as integer, maximum as integer) as integer
    if not CreateObject("roRegex", "^[0-9]{1,4}$", "").IsMatch(value) then return -1
    minutes = Int(Val(value))
    if minutes < minimum or minutes > maximum then return -1
    return minutes
end function

function OfflineExtension(url as dynamic) as string
    if GetInterface(url, "ifString") = invalid then return ""
    if Len(url) > 340 then return ""
    if not CreateObject("roRegex", "^https://[a-z0-9.-]+(:[0-9]{1,5})?/[a-z0-9._~/-]*[.](mp4|mp3|m4a|m4b)$", "i").IsMatch(url) then return ""
    return LCase(Right(url, 3))
end function

function OfflineLength(headers as dynamic, ext as string) as integer
    if Type(headers) <> "roAssociativeArray" then return 0
    if headers["transfer-encoding"] <> invalid then return 0
    if headers["content-encoding"] <> invalid and headers["content-encoding"] <> "identity" then return 0
    raw = headers["content-length"]
    if GetInterface(raw, "ifString") = invalid then return 0
    if not CreateObject("roRegex", "^[1-9][0-9]{0,6}$", "").IsMatch(raw) then return 0
    size = Val(raw)
    if size < 12 or size > 8388608 then return 0
    value = headers["content-type"]
    if GetInterface(value, "ifString") = invalid then return 0
    mime = LCase(value)
    separator = Instr(1, mime, ";")
    if separator > 0 then mime = Left(mime, separator - 1)
    mime = mime.Trim()
    if mime = "application/octet-stream" then return size
    if ext = "ts" and (mime = "video/mp2t" or mime = "video/mpeg") then return size
    if ext = "mp4" and mime = "video/mp4" then return size
    if ext = "mp3" and (mime = "audio/mpeg" or mime = "audio/mp3") then return size
    if (ext = "m4a" or ext = "m4b") and (mime = "audio/mp4" or mime = "audio/x-m4a") then return size
    return 0
end function

function OfflineSignature(bytes as object, ext as string) as boolean
    if bytes.Count() < 12 then return false
    if ext = "ts" then return bytes[0] = 71 and bytes[1] < 128 and bytes[3] < 64
    if ext = "mp3"
        if bytes[0] = 73 and bytes[1] = 68 and bytes[2] = 51 then return true
        return bytes[0] = 255 and (bytes[1] and 224) = 224 and (bytes[1] and 6) = 2
    end if
    return bytes[4] = 102 and bytes[5] = 116 and bytes[6] = 121 and bytes[7] = 112
end function

function OfflineMetadata(item as dynamic) as boolean
    if Type(item) <> "roAssociativeArray" then return false
    if GetInterface(item.title, "ifString") = invalid or GetInterface(item.ext, "ifString") = invalid then return false
    if Len(item.title) > 64 or item.title.Trim() = "" or Instr(1, item.title, "://") > 0 then return false
    if item.ext <> "mp4" and item.ext <> "mp3" and item.ext <> "m4a" and item.ext <> "m4b" and item.ext <> "ts" then return false
    if Type(item.size) <> "Integer" and Type(item.size) <> "roInt" then return false
    if GetInterface(item.id, "ifString") = invalid then return false
    if not CreateObject("roRegex", "^[a-f0-9-]{36}$", "i").IsMatch(item.id) then return false
    return item.size >= 12 and item.size <= 8388608
end function

function OfflineSlot(rows as object, size as integer) as integer
    if size < 12 or size > 8388608 then return -1
    free = [true, true, true, true]
    total = size
    for each row in rows
        total = total + row.size
        free[row.slot] = false
    end for
    if total > 16777216 then return -1
    for slot = 0 to 3
        if free[slot] then return slot
    end for
    return -1
end function
