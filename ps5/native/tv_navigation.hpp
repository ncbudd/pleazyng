// SPDX-License-Identifier: GPL-3.0-or-later
// The rail can open over a library without tearing down the current screen.
    Page destinations;
    bool inList=false,overlay=false,startPending=false;
    int section=0,railCursor=0;
    string startup="discover";
    int tabIndex(const string& id)const{
        for(size_t i=0;i<std::size(pleazyng_tv_tabs);i++)
            if(pleazyng_tv_tabs[i]==id)return int(i);
        return 0;
    }
    void startupMenu(){
        show("Startup section","Choose where Pleazyng opens.");
        for(string id:plztv::startup){
            const Row& row=destinations.rows[tabIndex(id)];
            add(row.label,row.detail,id==startup?"Selected":"",[this,id]{
                startup=id;save();back();
            });
            if(id==startup)page.pos=int(page.rows.size())-1;
        }
    }
    void start(){
        home();
        startPending=true;
    }
    // Freeze the expanded menu until it closes. An arriving server must
    // never move a different command under the user's selection.
    vector<Row> libraryLinks;
    int selectedLibrary=-1;
    string activeLibraryKey()const{
        auto key=[](const Page& p)->string{
            if(p.browse && !p.browse->library.empty())return "evo://"+p.browse->provider+"/"+p.browse->library;
            return {};
        };
        if(auto id=key(page);!id.empty())return id;
        for(auto p=history.rbegin();p!=history.rend() && p->section==section;++p){
            if(auto id=key(*p);!id.empty())return id;
            if(p->sectionRoot)break;
        }
        return {};
    }
    int selectedRoute()const{
        return overlay && selectedLibrary>=0?selectedLibrary:drawerPosition(section);
    }
    bool groupByServer=true;
    std::set<string> collapsedServers;
    static string libraryServer(const string& id){
        // Jellyfin and Emby have one configured origin apiece. Plex can
        // expose several servers, including servers with matching names.
        if(id.rfind("evo://plex/lib:@",0)==0)return id.substr(0,id.rfind(':'));
        return id.substr(0,id.find('/',6));
    }
    int firstLibrary()const{return tabIndex("libraries")+1;}
    // The full launcher and startup preferences keep stable route indices.
    // Only the overlay folds unconfigured secondary destinations under More.
    vector<int> drawerTabs,secondaryTabs;
    vector<Row> shelfLinks;
    const Row& routeRow(int tab)const{
        int base=int(destinations.rows.size());
        return tab<base?destinations.rows[tab]:shelfLinks[tab-base];
    }
    static bool shelfConfigured(const string& name){
        // Never probe USB storage or create an empty folder to build the rail.
        DIR *dir=opendir(evo_data_path(name.c_str()));
        if(!dir)return false;
        bool found=false;
        while(auto *item=readdir(dir)){
            if(item->d_name[0]!='.'){found=true;break;}
        }
        closedir(dir);
        return found;
    }
    Row moreRow{"More","","icon_folder",{}};
    int moreIndex=-1;
    bool moreShown=false;
    void arrangeDrawer(){
        drawerTabs.clear();
        secondaryTabs.clear();
        shelfLinks.clear();
        moreIndex=-1;
        moreShown=false;
        const auto gamesList=readGames();
        const bool games=!sunshine.empty() || (gamesList && gamesList->count);
        const bool sources=games || !feeds.empty() || !server.empty() || !connected(false).empty();
        const int saved=tabIndex("saved-picks"),play=tabIndex("games"),links=tabIndex("connectors");
        const int downloads=tabIndex("downloads");
        for(int i=0;i<int(destinations.rows.size());++i){
            if(i==saved || i==play || i==links)continue;
            if(i==downloads){
                auto place=[&](int route,bool configured){
                    if(route<int(destinations.rows.size()) && foldedTabs.count(pleazyng_tv_tabs[route]))configured=false;
                    (configured?drawerTabs:secondaryTabs).push_back(route);
                };
                bool files=false;
                for(string name:{"Files","Audiobooks","Books","Comics","Magazines","Podcasts"}){
                    const int key=int(destinations.rows.size()+shelfLinks.size());
                    const bool configured=name=="Podcasts"?!feeds.empty():shelfConfigured(name);
                    files|=configured;
                    shelfLinks.push_back({name,"",name=="Podcasts"?"icon_speaker":"icon_folder",[this,name]{
                        if(name=="Podcasts")podcasts();
                        else shelf(name,name=="Audiobooks",name=="Files");
                    }});
                    place(key,configured);
                }
                place(saved,!picks.empty());
                place(play,games);
                place(links,sources || files);
            }
            if(foldedTabs.count(pleazyng_tv_tabs[i]))secondaryTabs.push_back(i);
            else drawerTabs.push_back(i);
            if(i==downloads && (!secondaryTabs.empty() || foldedTabs.count("multiview"))){
                moreIndex=int(drawerTabs.size());
                drawerTabs.push_back(-1);
                moreRow.label="More";
            }
        }
    }
    int drawerPosition(int tab)const{
        if(!overlay)return tab<int(destinations.rows.size())?tab:tabIndex("libraries");
        auto it=std::find(drawerTabs.begin(),drawerTabs.end(),tab);
        const int index=it==drawerTabs.end()?moreIndex:int(it-drawerTabs.begin());
        return index+(index>=firstLibrary()?int(libraryLinks.size()):0);
    }
    int drawerCount()const{
        return overlay?int(drawerTabs.size()+libraryLinks.size()):int(destinations.rows.size());
    }
    const Row &drawerRow(int index)const{
        if(!overlay)return destinations.rows[index];
        const int i=index-firstLibrary();
        if(i>=0 && i<int(libraryLinks.size()))return libraryLinks[i];
        int tab=drawerTabs[i<0?index:index-int(libraryLinks.size())];
        return tab<0?moreRow:routeRow(tab);
    }
    void openDrawer(bool expanded=false){
        libraryLinks.clear();selectedLibrary=-1;
        auto current=activeLibraryKey();
        if(dashboard && !hiddenBands.count("libraries")){
            auto shortcut=[&](auto& card){
                if(card.key==current)selectedLibrary=firstLibrary()+int(libraryLinks.size());
                Row link=card.row;
                link.label+="  ·  "+link.badge;
                link.badge="icon_folder_tree";
                libraryLinks.push_back(std::move(link));
            };
            int hidden=0;
            vector<string> servers;
            std::map<string,vector<size_t>> groups;
            auto& cards=dashboard->libraries;
            for(size_t n=0;n<cards.size();++n){
                if(hiddenLibraries.count(cards[n].key)){++hidden;continue;}
                auto id=libraryServer(cards[n].key);
                if(!groups.count(id))servers.push_back(id);
                groups[id].push_back(n);
            }
            if(groupByServer && servers.size()>1){
                for(auto &id:servers){
                    auto &indices=groups[id];
                    int toggle=firstLibrary()+int(libraryLinks.size());
                    bool closed=collapsedServers.count(id);
                    if(closed && !current.empty() && libraryServer(current)==id)selectedLibrary=toggle;
                    auto name=cards[indices.front()].row.badge;
                    libraryLinks.push_back({name+(closed?"  +":"  −"),"","icon_folder_tree",
                        [this,id,expanded,toggle,prior=section]{
                            if(!collapsedServers.erase(id))collapsedServers.insert(id);
                            section=prior;openDrawer(expanded);railCursor=std::min(toggle,drawerCount()-1);
                        }});
                    if(!closed)for(auto n:indices)shortcut(cards[n]);
                }
            }else for(auto& c:cards)if(!hiddenLibraries.count(c.key))shortcut(c);
            if(hidden){
                int toggle=firstLibrary()+int(libraryLinks.size());
                libraryLinks.push_back({(expanded?"Collapse hidden libraries":"Hidden libraries  ·  "+std::to_string(hidden)),
                    "","icon_folder_tree",[this,expanded,toggle,prior=section]{
                        section=prior;openDrawer(!expanded);railCursor=std::min(toggle,drawerCount()-1);
                    }});
                if(expanded)for(auto& card:dashboard->libraries)if(hiddenLibraries.count(card.key))shortcut(card);
            }
        }
        if(dashboard && dashboard->errors)libraryLinks.push_back({"Reconnect libraries","","icon_link",[this]{
            show("Reconnect libraries","Some library requests failed");
            add("Retry","Refresh all connected sources","",[this]{back();openHome(!page.homeFeed);});
            add("Manage connections","Sign in or change server settings","",[this]{connectors();});
        }});
        if(music.bound && music.index<music.queue.size())
            libraryLinks.push_back({"Now playing  ·  "+music.queue[music.index].title,"","icon_speaker",[this]{
                section=tabIndex("music");trackList("");
            }});
        arrangeDrawer();
        overlay=true;railCursor=selectedRoute();
    }
    void selectDestination(int i,bool replaceStack){
        const bool catalog=i==tabIndex("explore") || i==tabIndex("watchlist") || i==tabIndex("requests");
        auto select=[this,i,catalog,replaceStack]{
            if(!catalog)catalogGrant.clear();
            if(replaceStack){
                if(dashboard)dropHomeArt();
                remoteAuth.clear();remoteBase.clear();remotePages.clear();
                ++generation;history.clear();page=destinations;
            }
            overlay=false;
            if(page.route==Route::Rail)page.pos=i;
            section=i;
            if(i==tabIndex("settings"))settingsMenu();
            else{
                Action fn=destinations.rows[i].choose;
                fn();
            }
            if(page.section==i && page.route!=Route::Rail)page.sectionRoot=true;
        };
        if(catalog)catalogAction(select);
        else if(i==tabIndex("settings"))activeProfileAction(select);
        else select();
    }
    void activateTab(int i){
        if(overlay && i>=firstLibrary()){
            if(i<firstLibrary()+int(libraryLinks.size())){
                Action fn=drawerRow(i).choose;
                catalogGrant.clear();overlay=false;section=tabIndex("libraries");fn();return;
            }
            i-=int(libraryLinks.size());
            if(i>=int(drawerTabs.size()))return;
            if(i==moreIndex){
                auto first=drawerTabs.begin()+moreIndex+1;
                if(moreShown)drawerTabs.erase(first,first+secondaryTabs.size());
                else drawerTabs.insert(first,secondaryTabs.begin(),secondaryTabs.end());
                moreShown=!moreShown;
                moreRow.label=moreShown?"Show less":"More";
                return;
            }
            i=drawerTabs[i];
            if(i>=int(destinations.rows.size())){
                if(section==i && page.sectionRoot){overlay=false;return;}
                Action fn=routeRow(i).choose;
                catalogGrant.clear();overlay=false;section=i;fn();
                if(page.section==i)page.sectionRoot=true;
                return;
            }
        }
        if(i<0 || i>=int(destinations.rows.size()))return;
        // Reselecting a nested route returns to its destination root. Search
        // is transient so cancelling the editor restores the previous route.
        if(overlay && section==i && (page.sectionRoot || page.homeFeed) && selectedLibrary<0){
            overlay=false;return;
        }
        selectDestination(i,overlay && i!=tabIndex("search"));
    }
    bool railInput(uint32_t keys){
        using namespace PadButtons;
        if(!overlay && !rail()){
            if(!busy && !game.live() && !pcMenu && !sensitive && !reading && !mosaic.active &&
                !destinations.rows.empty() && (keys&Square)){
                openDrawer();return true;
            }
            return false;
        }
        int& pos=overlay?railCursor:page.pos;
        if(keys&(Circle|Right|Square)){
            if(overlay)overlay=false;
            else if(keys&Circle)back();
            else activateTab(tabIndex("discover"));
            return true;
        }
        if(keys&Triangle){if(overlay)overlay=false;search();return true;}
        int end=drawerCount()-1;
        if((keys&Options) && pos==drawerPosition(tabIndex("search"))){
            overlay=false;historyMenu();return true;
        }
        if(keys&L1)pos=drawerPosition(tabIndex("discover"));
        if(keys&R1)pos=end;
        if(keys&Up)pos=std::max(0,pos-1);
        if(keys&Down)pos=std::min(end,pos+1);
        if(keys&Cross)activateTab(pos);
        return true;
    }
