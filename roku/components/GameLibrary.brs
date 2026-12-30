' SPDX-License-Identifier: GPL-3.0-or-later
' Keep invitation credentials in the scene only. The registry contains
' user labels, service names, favorites and recency (array order).
function GameTitleValid(value as dynamic) as boolean
    if GetInterface(value, "ifString") = invalid then return false
    if Len(value) > 48 or value.Trim() = "" then return false
    return not CreateObject("roRegex", "://|[#?&=]|[[:cntrl:]]|[A-Za-z0-9_-]{43}", "").IsMatch(value)
end function

function GameIdentity(row as object) as string
    return row.protocol + ":" + LCase(row.name)
end function

function DecodeGameRows(data as string) as dynamic
    if data = "" then return []
    if Len(data) > 4096 then return invalid
    rows = ParseJson(data)
    if Type(rows) <> "roArray" then return invalid
    if rows.Count() > 16 then return invalid
    seen = {}
    for each row in rows
        if Type(row) <> "roAssociativeArray" then return invalid
        if row.Count() <> 3 or not GameTitleValid(row.name) then return invalid
        if row.protocol <> "steam" and row.protocol <> "moonlight" then return invalid
        if row.favorite <> true and row.favorite <> false then return invalid
        id = GameIdentity(row)
        if seen.DoesExist(id) then return invalid
        seen[id] = true
    end for
    return rows
end function

function GameRecent(rows as object, game as object) as dynamic
    fresh = {name:game.name,protocol:game.protocol,favorite:false}
    nextRows = [fresh]
    for each row in rows
        if GameIdentity(row) = GameIdentity(game)
            fresh.favorite = row.favorite
        else
            nextRows.Push(row)
        end if
    end for
    if nextRows.Count() > 16 then return invalid
    return nextRows
end function

sub InitGames()
    m.gameRows = []
    if m.gameSettings.Exists("library") then m.gameRows = DecodeGameRows(m.gameSettings.Read("library"))
    m.gameSessions = {}
    m.gameFilter = ""
    m.gameFavorites = false
end sub

function WriteGames(rows as object) as boolean
    data = FormatJson(rows)
    if DecodeGameRows(data) = invalid then return false
    if not m.gameSettings.Write("library", data) then return false
    if not m.gameSettings.Flush() then return false
    m.gameRows = rows
    return true
end function

sub ShowGames(message as string)
    if m.gameRows = invalid
        ShowHome("Saved games could not be read. You can still use Play Steam or Play Moonlight.")
        return
    end if
    entries = [{title:"Add Steam game",action:"gamesAdd",protocol:"steam"},{title:"Add Moonlight game",action:"gamesAdd",protocol:"moonlight"}]
    entries.Push({title:"Search games",action:"gamesSearch"})
    if m.gameFilter <> "" then entries.Push({title:"Clear search",action:"gamesReset"})
    label = "Show favorites"
    if m.gameFavorites then label = "Show all games"
    entries.Push({title:label,action:"gamesFavorites"})
    for each row in m.gameRows
        if (not m.gameFavorites or row.favorite) and (m.gameFilter = "" or Instr(1,LCase(row.name),m.gameFilter)>0)
            provider = "Steam"
            if row.protocol = "moonlight" then provider = "Moonlight"
            if row.favorite then provider = provider + "  •  Favorite"
            entries.Push({title:row.name + "  •  " + provider,action:"gamesDetail",game:row})
        end if
    end for
    entries.Push({title:"Back to Pleazyng",action:"home"})
    if message = "" then message = "Recently opened first. Invitations last until you exit the channel."
    ShowMenu("Saved games",message,entries,"games")
end sub

sub SelectGameRow(entry as object)
    action = entry.action
    if action = "gamesHome"
        ShowGames("")
    else if action = "gamesAdd"
        m.pendingGame = {protocol:entry.protocol}
        Prompt("gamesName","Game name to save on this device")
    else if action = "gamesSearch"
        Prompt("gamesFilter","Search saved games")
    else if action = "gamesReset"
        m.gameFilter = ""
        ShowGames("")
    else if action = "gamesFavorites"
        m.gameFavorites = not m.gameFavorites
        ShowGames("")
    else if action = "gamesDetail"
        m.pendingGame = entry.game
        entries = []
        if m.gameSessions.DoesExist(GameIdentity(entry.game)) then entries.Push({title:"Play",action:"gamesPlay"})
        entries.Push({title:"Connect with invitation",action:"gamesLink"})
        label = "Add to favorites"
        if entry.game.favorite then label = "Remove from favorites"
        entries.Push({title:label,action:"gamesFavorite"})
        entries.Push({title:"Remove game",action:"gamesRemove"})
        entries.Push({title:"Back to saved games",action:"gamesHome"})
        ShowMenu(entry.game.name,"",entries,"gameDetail")
    else if action = "gamesLink"
        Prompt("gamesInvite","HTTPS gateway invitation")
    else if action = "gamesPlay"
        PlayNamedGame(m.gameSessions[GameIdentity(m.pendingGame)])
    else if action = "gamesFavorite" or action = "gamesRemove"
        rows = []
        id = GameIdentity(m.pendingGame)
        for each row in m.gameRows
            if GameIdentity(row) <> id
                rows.Push(row)
            else if action = "gamesFavorite"
                rows.Push({name:row.name,protocol:row.protocol,favorite:not row.favorite})
            end if
        end for
        if WriteGames(rows)
            if action = "gamesRemove" then m.gameSessions.Delete(id)
            ShowGames("")
        else
            ShowGames("The change could not be saved.")
        end if
    end if
end sub

sub GamePrompt(field as string, value as string)
    if field = "gamesFilter"
        m.gameFilter = LCase(value)
        ShowGames("")
    else if field = "gamesName"
        if not GameTitleValid(value)
            ShowGames("Use a name up to 48 characters without links or keys.")
            return
        end if
        m.pendingGame.name = value
        Prompt("gamesInvite","HTTPS gateway invitation")
    else if field = "gamesInvite"
        PlayNamedGame(value)
    end if
end sub

sub PlayNamedGame(link as string)
    if m.steamGame <> invalid then return
    row = m.pendingGame
    if GameLinkMatch(link,row.protocol) = invalid
        ShowGames("Check the invitation and service.")
        return
    end if
    rows = GameRecent(m.gameRows,row)
    if rows = invalid
        ShowGames("Remove a game before saving more than 16.")
        return
    end if
    if not WriteGames(rows)
        ShowGames("The game could not be saved. Open it from the home screen to play once.")
        return
    end if
    m.gameSessions[GameIdentity(row)] = link
    StartSteamGame(link,row.protocol)
end sub

function GameLinkMatch(invitation as string, mode as string) as dynamic
    if Len(invitation)>480 then return invalid
    match = CreateObject("roRegex", "^(https://[A-Za-z0-9.-]+(:[0-9]{1,5})?)(/moonlight|/)?#([A-Fa-f0-9]{64})$", "i").Match(invitation)
    if match.Count() <> 5 then return invalid
    if not IsServerOrigin(match[1]) then return invalid
    if mode = "steam" and LCase(match[3]) = "/moonlight" then return invalid
    if match[2] <> ""
        port = Val(Mid(match[2],2))
        if port < 1 or port > 65535 then return invalid
    end if
    return match
end function
