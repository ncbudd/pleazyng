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
    int firstLibrary()const{return tabIndex("libraries")+1;}
    int drawerPosition(int tab)const{
        return tab+((overlay && tab>=firstLibrary())?int(libraryLinks.size()):0);
    }
    int drawerCount()const{return drawerPosition(int(destinations.rows.size()));}
    const Row &drawerRow(int index)const{
        int i=index-firstLibrary();
        if(!overlay || i<0)return destinations.rows[index];
        if(i<int(libraryLinks.size()))return libraryLinks[i];
        return destinations.rows[index-libraryLinks.size()];
    }
    void openDrawer(){
        libraryLinks.clear();
        if(dashboard && !hiddenBands.count("libraries")){
            for(auto &card:dashboard->bands["libraries"].cards){
                if(card.key.rfind("evo://",0)!=0)continue;
                Row link=card.row;
                link.label+="  ·  "+link.badge;
                link.badge="icon_folder_tree";
                libraryLinks.push_back(std::move(link));
            }
        }
        overlay=true;railCursor=drawerPosition(section);
    }
    void activateTab(int i){
        if(overlay && i>=firstLibrary()){
            if(i<firstLibrary()+int(libraryLinks.size())){
                Action fn=drawerRow(i).choose;
                overlay=false;section=tabIndex("libraries");fn();return;
            }
            i-=int(libraryLinks.size());
        }
        if(i<0 || i>=int(destinations.rows.size()))return;
        if(overlay && section==i && (i!=tabIndex("discover") || page.homeFeed)){overlay=false;return;}
        if(overlay){
            if(dashboard)dropHomeArt();
            remoteAuth.clear();remoteBase.clear();remotePages.clear();
            ++generation;history.clear();page=destinations;overlay=false;
        }
        page.pos=section=i;
        Action fn=destinations.rows[i].choose;
        fn();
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
        if(keys&L1)pos=drawerPosition(tabIndex("discover"));
        if(keys&R1)pos=end;
        if(keys&Up)pos=std::max(0,pos-1);
        if(keys&Down)pos=std::min(end,pos+1);
        if(keys&Cross)activateTab(pos);
        return true;
    }
