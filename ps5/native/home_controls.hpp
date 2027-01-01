// SPDX-License-Identifier: GPL-3.0-or-later
// Included by Hub. Never intercept the directional pad, Back, confirm,
// the drawer, pairing, the software keyboard or a running game's input.
    string homeKeys="0123";
    std::set<string> foldedTabs;
    inline static const char* homeKeyNames[]={"Triangle","Options","L3","Touchpad"};
    inline static const char* homeCommands[]={"Search","Home options","Add to Multiview","Watchlist"};
    inline static constexpr uint32_t homeMasks[]={PadButtons::Triangle,PadButtons::Options,PadButtons::L3,PadButtons::TouchPad};
    string homeKeyLabel(int action)const{
        return homeKeyNames[homeKeys[action]-'0'];
    }
    uint32_t mapHomeButtons(uint32_t pressed)const{
        if(!page.homeFeed || overlay || busy || reading || game.live() || mosaic.active ||
           sensitive || pairing.provider || pcMenu || evo_keyboard_is_open())return pressed;
        uint32_t mapped=pressed;
        for(auto key:homeMasks)mapped&=~key;
        for(int i=0;i<4;++i)if(pressed&homeMasks[homeKeys[i]-'0'])mapped|=homeMasks[i];
        return mapped;
    }
    void saveHomeButtons(string next,int cursor){
        string old=homeKeys;homeKeys=next;
        if(!save()){
            homeKeys=old;
            page.hint="Unable to save these shortcuts.";
            return;
        }
        homeButtonMenu(false,cursor);
    }
    void homeButtonMenu(bool remember=true,int cursor=0){
        show("Home shortcuts","Choose an action to change its button on Home.",remember);
        for(int i=0;i<4;++i){
            add(homeCommands[i],"Home only",homeKeyLabel(i),[this,i]{
                show(homeCommands[i],"Choose a button. Each button can run one Home action.");
                for(int j=0;j<4;++j){
                    int other=int(homeKeys.find(char('0'+j)));
                    add(homeKeyNames[j],homeCommands[other],other==i?"Current":"Swap",[this,i,other]{
                        if(other==i){back();return;}
                        show("Swap buttons",string(homeCommands[i])+" and "+homeCommands[other]+" will exchange buttons.");
                        add("Cancel","Leave shortcuts unchanged","",[this]{back();});
                        add("Swap",homeKeyLabel(i)+" and "+homeKeyLabel(other),"",[this,i,other]{
                            string next=homeKeys;std::swap(next[i],next[other]);
                            back();back();saveHomeButtons(next,i);
                        });
                    });
                }
                page.pos=homeKeys[i]-'0';
            });
        }
        add("Reset shortcuts","Restore the original Home buttons","",[this]{resetHomeButtons();});
        add("Square","Open or close the navigation menu","",[this]{openDrawer();});
        add("Search from Home","Open the TV keyboard","",[this]{search();});
        add("Options","Manage a selected title or filter the current library","",[this]{help();});
        add("Multiview","Switch panes, move a picture and mix audio","",[this]{paneMenu();});
        add("Player settings","Adjust playback controls","",[this]{playerPreferences();});
        add("Companion remote","Control this console from another device","",[this]{companionSettings();});
        page.pos=cursor;
    }
    void resetHomeButtons(){
        show("Reset shortcuts","Reset only this profile's Home shortcuts.");
        add("Cancel","Keep these shortcuts","",[this]{back();});
        add("Reset","Use the original buttons","",[this]{back();saveHomeButtons("0123",0);});
    }
    void sidebarMenu(bool remember=true,int cursor=0){
        show("Sidebar shortcuts","Choose which destinations appear under More. Unconfigured sources also appear there.",remember);
        for(const auto& id:optionalSidebarTabs()){
            const auto& row=destinations.rows[tabIndex(id)];
            add(row.label,row.detail,foldedTabs.count(id)?"More":"Automatic",[this,id]{
                auto old=foldedTabs;
                if(!foldedTabs.erase(id))foldedTabs.insert(id);
                if(!save()){foldedTabs=std::move(old);page.hint="Unable to save the sidebar.";return;}
                sidebarMenu(false,page.pos);
            },{},nullptr,"Shortcut");
        }
        add("Restore sidebar","Return optional destinations to their default placement","",[this]{
            auto old=foldedTabs;foldedTabs.clear();
            if(!save()){foldedTabs=std::move(old);page.hint="Unable to save the sidebar.";return;}
            sidebarMenu(false);
        });
        page.pos=cursor;
    }
