// SPDX-License-Identifier: GPL-3.0-or-later
// Inside App. Keep each small entry in the Xbox account's app-local settings.
// Reopen the live host for every launch, including saved shortcuts.
    TextBox gameQuery,steamLabel;
    int gameFilter=0;
    PlzGame openingGame{};
    static auto gameValues() {
        return ApplicationData::Current().LocalSettings().CreateContainer(
            L"GamesV1",ApplicationDataCreateDisposition::Always).Values();
    }
    static hstring gameSlot(const PlzGame& item) {
        return to_hstring(std::string(item.moon?"M.":"S.")+item.host+"."+std::to_string(item.app));
    }
    static std::unique_ptr<PlzShelf> readGames() {
        auto list=std::make_unique<PlzShelf>();
        for(auto const& kv:gameValues()) {
            auto line=to_string(unbox_value_or<hstring>(kv.Value(),L""));
            PlzGame item{};
            if(line.size()>=PLZ_GAME_LINE||line.find('\0')!=std::string::npos||
               !plz_game_parse(&item,line.data())||gameSlot(item)!=kv.Key()||!plz_game_put(list.get(),item))
                throw hresult_invalid_argument();
        }
        return list;
    }
    static void storeGame(const PlzGame& item) {
        char line[PLZ_GAME_LINE];
        if(!plz_game_format(line,&item))throw hresult_invalid_argument();
        gameValues().Insert(gameSlot(item),box_value(to_hstring(line)));
    }
    void saveSteamTitle() {
        try {
            auto list=readGames();
            auto number=to_string(steamApp.Text()),host=to_string(computer.Text());
            uint64_t app=0;
            PlzGame item{};
            if(!plz_direct_address(host.c_str())||!plz_game_number(number.c_str(),&app)||!app||
               app>UINT32_MAX||!plz_game_make(&item,host.c_str(),0,app,to_string(steamLabel.Text()).c_str())) {
                status.Text(L"Enter a PC IPv4 address, numeric Steam ID and game title.");return;
            }
            auto i=plz_game_find(list.get(),&item);
            if(i>=0){item.favorite=list->rows[i].favorite;item.opened=list->rows[i].opened;}
            if(!plz_game_put(list.get(),item)){status.Text(L"Game library full. Remove a game first.");return;}
            storeGame(item);gameFilter=0;gameQuery.Text(L"");savedGames();
        }catch(...){status.Text(L"Could not save the Steam game.");}
    }
    void importApps(const std::string& host,const std::vector<PlzApp>& apps) {
        try {
            auto list=readGames();
            unsigned saved=0;
            for(auto& app:apps) {
                PlzGame item{};
                if(!plz_game_make(&item,host.c_str(),1,app.id,app.name))continue;
                int i=plz_game_find(list.get(),&item);
                if(i>=0) {
                    if(strcmp(list->rows[i].title,item.title))continue;
                } else {
                    if(!plz_game_put(list.get(),item))continue;
                    storeGame(item);
                }
                ++saved;
            }
            status.Text(std::to_wstring(saved)+L" of "+std::to_wstring(apps.size())+
                        L" saved. Remove obsolete entries before importing changed IDs.");
        }catch(...){status.Text(L"Could not save the entire PC list. Check saved games.");}
    }
    void gameDetails(PlzGame item) {
        clear(S(to_hstring(item.title)));
        button(L"‹  Saved games",[this]{savedGames();}).Focus(FocusState::Programmatic);
        append(label(S(item.moon?L"Moonlight   •   ":L"Steam   •   ")+S(to_hstring(item.host))+
                     L"   •   "+std::to_wstring(item.app)));
        button(L"Play",[this,item]{pairPC(item.moon!=0,item);});
        button(item.favorite?L"Remove favorite":L"Favorite",[this,item]() mutable {
            try {item.favorite=!item.favorite;storeGame(item);savedGames();}
            catch(...){status.Text(L"Could not update favorites.");}
        });
        button(L"Remove shortcut",[this,item]{
            try {gameValues().Remove(gameSlot(item));savedGames();}
            catch(...){status.Text(L"Could not remove shortcut.");}
        });
    }
    void savedGames() {
        cancelPair();++generation;
        clear(L"Saved games");
        button(L"‹  Game streaming",[this]{games();}).Focus(FocusState::Programmatic);
        try {
            auto list=readGames();
            gameQuery.PlaceholderText(L"Game title or PC address");append(gameQuery);
            button(L"Search",[this]{savedGames();});
            button(L"All games",[this]{gameFilter=0;gameQuery.Text(L"");savedGames();});
            button(L"Favorites",[this]{gameFilter=1;savedGames();});
            button(L"Recently played",[this]{gameFilter=2;savedGames();});
            int order[PLZ_GAMES];
            int count=plz_game_list(list.get(),order,gameFilter,to_string(gameQuery.Text()).c_str());
            if(!count)append(label(L"No matching games. Add a Steam title or save a Moonlight app list from Game streaming."));
            for(int i=0;i<count;i++) {
                auto item=list->rows[order[i]];
                button(S(item.favorite?L"★  ":L"")+S(to_hstring(item.title))+
                       (item.moon?L"   •   Moonlight   •   ":L"   •   Steam   •   ")+S(to_hstring(item.host)),
                       [this,item]{gameDetails(item);});
            }
        }catch(...){status.Text(L"Could not read the saved games for this Xbox account.");}
    }
    void rememberGame() {
        auto item=openingGame;openingGame={};
        if(!item.title[0])return;
        try {
            auto saved=readGames();
            int i=plz_game_find(saved.get(),&item);
            if(i>=0 && (!item.moon||!strcmp(saved->rows[i].title,item.title))){
                item=saved->rows[i];item.opened=std::time(nullptr);storeGame(item);
            }
        }catch(...){status.Text(L"Game launched. Recent games could not be updated.");}
    }
