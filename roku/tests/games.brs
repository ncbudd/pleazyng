sub Main()
    a = {name:"Volley",protocol:"steam",favorite:true}
    b = {name:"Volley",protocol:"moonlight",favorite:false}
    rows = DecodeGameRows(FormatJson([a,b]))
    if rows = invalid then BadGames()
    recent = GameRecent(rows,{name:"volley",protocol:"steam"})
    if recent.Count()<>2 or not recent[0].favorite then BadGames()
    if DecodeGameRows(FormatJson([a,{name:"Volley",protocol:"steam",favorite:true}])) <> invalid then BadGames()
    a.url = "private"
    if DecodeGameRows(FormatJson([a])) <> invalid then BadGames()
    if GameTitleValid("https://games.example/") then BadGames()
    secret = String(64,"a")
    if GameTitleValid(secret) then BadGames()
    if GameLinkMatch("https://game.example:1234/moonlight#"+secret,"moonlight") = invalid then BadGames()
    if GameLinkMatch("https://game.example/#"+secret,"steam") = invalid then BadGames()
    if GameLinkMatch("https://game.example/moonlight#"+secret,"steam") <> invalid then BadGames()
    if GameLinkMatch("https://game.example:99999/#"+secret,"steam") <> invalid then BadGames()
    if GameLinkMatch("https://game.example/#bad","steam") <> invalid then BadGames()
    print "Game library, invitation validation, identity and privacy checks passed"
end sub
sub BadGames()
    print "Unexpected game library result"
    missing = invalid
    missing.fail()
end sub
