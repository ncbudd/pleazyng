' SPDX-License-Identifier: GPL-3.0-or-later
' roEVPDigest.Process returns hexadecimal text.
function RokuSha256Hex(value as dynamic) as string
    if GetInterface(value,"ifString")=invalid then return ""
    if Len(value)<>64 then return ""
    if not CreateObject("roRegex","^[a-fA-F0-9]{64}$","").IsMatch(value) then return ""
    return LCase(value)
end function
