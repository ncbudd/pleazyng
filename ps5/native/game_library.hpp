// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Keep each local profile's game titles separate from pairing keys.
    string savedGameQuery,pcTarget;
    PlzGame pcShortcut{};
    int savedGameFilter=0;
    static string gameFile(const string& id){
        return evo_data_path(("games-"+id+".txt").c_str());
    }
    std::unique_ptr<PlzShelf> readGames(){
        if(!profileStoreReady||!profileStore.active())return {};
        auto list=std::make_unique<PlzShelf>();
        if(!plz_shelf_load(list.get(),gameFile(profileStore.activeId()).c_str()))return {};
        return list;
    }
    bool writeGames(const PlzShelf& list){
        return profileStoreReady&&profileStore.active()&&plz_shelf_save(&list,gameFile(profileStore.activeId()).c_str());
    }
    void markGamePlayed(){
        if(!pcShortcut.title[0])return;
        auto list=readGames();
        int i=list?plz_game_find(list.get(),&pcShortcut):-1;
        if(i>=0){
            list->rows[i].opened=std::time(nullptr);
            if(!writeGames(*list))page.hint="Playing. Could not update recent games.";
        }
    }
    static string appLabel(string name){
        return name.rfind("Resume   ",0)==0?name.substr(9):name;
    }
    void cacheSunshine(const vector<std::pair<int,string>>& apps){
        auto list=readGames();
        if(!list){page.hint="Cannot read this profile’s games.";return;}
        int saved=0;
        for(auto& [number,name]:apps){
            PlzGame item{};
            if(number<=0||!plz_game_make(&item,pcTarget.c_str(),1,number,appLabel(name).c_str()))continue;
            int i=plz_game_find(list.get(),&item);
            if(i>=0) {
                if(strcmp(list->rows[i].title,item.title))continue;
                item=list->rows[i];
            }
            if(plz_game_put(list.get(),item))++saved;
        }
        page.hint=writeGames(*list)?std::to_string(saved)+" of "+std::to_string(apps.size())+
            " apps saved. Remove obsolete entries before importing changed IDs.":"Could not save the app list.";
    }
    void editSavedGame(PlzGame entry,int operation){
        auto list=readGames();
        int i=list?plz_game_find(list.get(),&entry):-1;
        if(i<0){page.hint="Game unavailable.";return;}
        if(operation)list->rows[i].favorite=!list->rows[i].favorite;
        else plz_game_remove(list.get(),i);
        if(!writeGames(*list)){page.hint="Could not update game library.";return;}
        back();savedGames(false);
    }
    void addSteamGame(){
        prompt("Steam app ID",[this](string input){
            uint64_t number=0;
            if(!plz_game_number(input.c_str(),&number)||!number||number>UINT32_MAX){
                page.hint="Enter a numeric Steam app ID.";return;
            }
            prompt("Game title",[this,number](string title){
                auto list=readGames();PlzGame item{};
                if(!list||!plz_game_make(&item,"Steam",0,number,title.c_str())){
                    page.hint="Cannot save this title.";return;
                }
                int i=plz_game_find(list.get(),&item);
                if(i>=0){item.favorite=list->rows[i].favorite;item.opened=list->rows[i].opened;}
                if(!plz_game_put(list.get(),item)||!writeGames(*list)){page.hint="Storage or game library full.";return;}
                savedGameFilter=0;savedGameQuery.clear();savedGames(false);
            });
        });
    }
    void featuredGames(){
        auto list=readGames();
        if(!list || !list->count)return;
        std::set<int> seen;
        for(int filter:{2,1}){
            int indices[PLZ_GAMES];
            const int count=plz_game_list(list.get(),indices,filter,"");
            for(int i=0;i<count && seen.size()<8;++i){
                if(!seen.insert(indices[i]).second)continue;
                PlzGame entry=list->rows[indices[i]];
                add(entry.title,entry.host,filter==2?"Recently played":"Favorite",[this,entry]{
                    show(entry.title,entry.moon?"Stream from Sunshine":"Stream from Steam");
                    add("Play","Connect to the streaming PC","",[this,entry]{connectPc(entry.moon?entry.host:"",false,entry);});
                    add("Saved games","Manage favorite games and shortcuts","",[this]{back();savedGames();});
                },{},nullptr,"Game");
            }
        }
    }
    void savedGames(bool remember=true){
        if(remember){savedGameQuery.clear();savedGameFilter=0;}
        show("Saved games","Select a game to play, favorite or remove.",remember);
        auto list=readGames();
        if(!list){add("Cannot read the game library","Check this profile's data folder.","Back",[this]{back();});return;}
        add("Add a Steam game","Enter the game's app ID and title. Pick a PC when playing.","Add",[this]{addSteamGame();});
        add("Search games",savedGameQuery,"Find",[this]{
            prompt("Title or host",[this](string value){savedGameQuery=value;savedGames(false);});
        });
        if(!savedGameQuery.empty())add("Clear search","","Reset",[this]{savedGameQuery.clear();savedGames(false);});
        add("Show games","Cycle through all, favorites and recently played",
            savedGameFilter==1?"Favorites":savedGameFilter==2?"Recent":"All",
            [this]{savedGameFilter=(savedGameFilter+1)%3;savedGames(false);});
        int indices[PLZ_GAMES];
        int n=plz_game_list(list.get(),indices,savedGameFilter,savedGameQuery.c_str());
        if(!n)page.hint="No matching games. Connect to Sunshine to save its app list, or add a Steam game.";
        for(int i=0;i<n;i++){
            PlzGame item=list->rows[indices[i]];
            add(item.title,item.host,item.favorite?"Favorite":item.moon?"Moonlight":"Steam",[this,item]{
                show(item.title,item.host);
                add("Play",item.moon?"Check the current Sunshine app list":"Select the PC running Steam","Start",
                    [this,item]{connectPc(item.moon?item.host:"",false,item);});
                add(item.favorite?"Unfavorite":"Favorite","Keep this game in your library","",
                    [this,item]{editSavedGame(item,1);});
                add("Remove from library","Only removes this profile's shortcut.","Remove",
                    [this,item]{editSavedGame(item,0);});
            });
        }
    }
