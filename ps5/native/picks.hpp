// SPDX-License-Identifier: GPL-3.0-or-later
// Local, explicit picks are independent of server favorites. Never store
// playback locations or authenticated image URLs in the console library.
    struct Pick {string ref,title;};
    vector<Pick> picks;
    static string pickRef(const TitlePtr& t){return "evo://"+t->provider+"/"+t->id;}
    bool picked(const string& ref)const{
        return std::any_of(picks.begin(),picks.end(),[&](const Pick& p){return p.ref==ref;});
    }
    void writePicks(cJSON *state){
        auto *list=cJSON_CreateArray();
        cJSON_AddItemToObject(state,"picks",list);
        for(auto &p:picks){
            auto *row=cJSON_CreateObject();
            cJSON_AddStringToObject(row,"ref",p.ref.c_str());
            cJSON_AddStringToObject(row,"title",p.title.c_str());
            cJSON_AddItemToArray(list,row);
        }
    }
    static bool validPick(const string& ref,const string& title){
        return restorable(ref) && !title.empty() && title.size()<=384 &&
               title.find("://")==string::npos && title.find_first_of("\r\n")==string::npos;
    }
    void readPicks(cJSON *state){
        auto *list=prop(state,"picks");
        if(!cJSON_IsArray(list))return;
        for(auto *r=list->child;r && picks.size()<128;r=r->next){
            auto ref=str(r,"ref"),title=str(r,"title");
            if(validPick(ref,title) && !picked(ref))picks.push_back({ref,title});
        }
    }
    bool setPick(const string& ref,const string& title,bool keep){
        if(!validPick(ref,title))return false;
        if(keep && !picked(ref)){
            if(picks.size()>=128){page.hint="Remove a saved pick to make room.";return false;}
            picks.insert(picks.begin(),{ref,title});
        }else if(!keep){
            picks.erase(std::remove_if(picks.begin(),picks.end(),[&](const Pick& p){return p.ref==ref;}),picks.end());
        }
        if(dashboard)syncHomePicks();
        save();return true;
    }
    void pickAction(const TitlePtr& item){
        auto ref=pickRef(item);
        if(item->live || item->folder || !validPick(ref,item->title))return;
        add(picked(ref)?"Remove from picks":"Save for later","Saved picks on this console","",[this,ref,item]{
            bool keep=!picked(ref);
            if(setPick(ref,item->title,keep))
                page.rows[page.pos].label=keep?"Remove from picks":"Save for later";
        });
    }
    void savedPicks(bool remember=true){
        show("Saved picks",picks.empty()?"Choose Save for later on a library title.":"Saved on this console",remember);
        for(auto p:picks){
            string provider,id;
            if(!splitSource(p.ref,provider,id))continue;
            add(p.title,provider,"",[this,p,provider,id]{
                auto *src=evo_provider_find(provider.c_str());
                show(p.title,provider);
                if(src && src->is_configured && src->is_configured()){
                    double at=recent_lookup(p.ref.c_str());
                    if(at>0)add("Resume","Continue watching","",[this,p,at]{
                        if(!ProviderHostScreen::launchRecent(p.ref.c_str(),p.title.c_str(),at))page.hint="Reconnect the source.";
                    });
                    add("Play","From the beginning","",[this,p]{
                        if(!ProviderHostScreen::launchRecent(p.ref.c_str(),p.title.c_str(),0))page.hint="Reconnect the source.";
                    });
                    add("Add to Multiview","Keep this pick","",[this,p]{
                        if(pin(p.ref,p.title))paneMenu();else page.hint="Already selected or no room.";
                    });
                    if(src->list_catalog && id.find("i:")==0)add("More like this","Related titles","",[this,provider,id,p]{
                        singleCatalog("More like "+p.title,provider,"","sim:"+id,0);
                    });
                }else add("Reconnect","Sign in to the original library","",[this,provider]{openSource(provider.c_str());});
                add("Remove from picks","Keep the original in your library","",[this,p]{
                    if(setPick(p.ref,p.title,false)){back();savedPicks(false);}
                });
            });
        }
        if(picks.empty())add("Explore","Browse your libraries","",[this]{explore();});
    }
    void findNext(){
        show("Find your next","Browse suggestions from your connected libraries");
        for(auto *p:connected(false)){
            string provider=p->id,name=p->name?p->name:p->id;
            if(provider=="emby" || provider=="jellyfin"){
                add("Next up",name,"",[this,provider]{singleCatalog("Next up",provider,"","v:nextup",0);});
                add("Recently added",name,"",[this,provider]{singleCatalog("Recently added",provider,"","v:latest",0);});
                int n=0;
                for(auto &pick:picks){
                    string key,id;
                    if(n>=6 || !splitSource(pick.ref,key,id) || provider!=key || id.find("i:")!=0)continue;
                    auto label="Because you saved "+pick.title;
                    add(label,name,"",[this,label,provider,id]{singleCatalog(label,provider,"","sim:"+id,0);});
                    ++n;
                }
            }else add(name,"Browse for a title","",[this,name,provider]{singleCatalog(name,provider,"","",0);});
        }
        add("Trending","Discover movies and shows on Seerr","",[this]{
            if(apiKey.empty())seerr();else discover("",1);
        });
        add("Saved picks","Return to your watchlist","",[this]{savedPicks();});
        add("Search","Find something across libraries","",[this]{search();});
    }
