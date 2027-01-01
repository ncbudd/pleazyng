// SPDX-License-Identifier: GPL-3.0-or-later
// Local, explicit picks are independent of server favorites. Never store
// playback locations or authenticated image URLs in the console library.
    struct Pick {string ref,title;};
    vector<Pick> picks,watchlist;
    Pick removedBookmark;
    string watchlistQuery;
    int watchlistSort=0;
    struct SavedArt {string cover;int year;};
    std::map<string,SavedArt> savedArt;
    void rememberArt(const TitlePtr& title,const string& cover){
        if(!title || title->live)return;
        auto ref=pickRef(title);
        if(!validPick(ref,title->title))return;
        // Never persist image locations or share them between profiles.
        if(!savedArt.count(ref) && savedArt.size()>=512){
            auto it=std::find_if(savedArt.begin(),savedArt.end(),[this](const auto& pair){
                return !picked(pair.first) && !bookmarked(pair.first);
            });
            if(it==savedArt.end())return;
            savedArt.erase(it);
        }
        auto& item=savedArt[ref];
        if(!cover.empty() && cover.size()<=2048)item.cover=cover;
        if(title->year>0 && title->year<10000)item.year=title->year;
    }
    int savedYear(const Pick& p)const{
        auto it=savedArt.find(p.ref);return it==savedArt.end()?0:it->second.year;
    }
    void savedCard(const Pick& p,bool listed){
        string source=pickSource(p),provider,id;
        bool connected=true;
        if(splitSource(p.ref,provider,id)){
            auto *src=evo_provider_find(provider.c_str());
            connected=src && src->is_configured && src->is_configured() &&
                (!src->needs_sign_in || !src->needs_sign_in());
        }
        auto it=savedArt.find(p.ref);
        string cover=connected && it!=savedArt.end()?it->second.cover:"";
        add(p.title,source,connected?"":"Reconnect",[this,p,listed]{openPick(p,listed);},cover,nullptr,
            listed?"Watchlist":"Saved pick",savedYear(p),knownFinished(p.ref));
        page.rows.back().plexArt=provider=="plex";
    }
    void savedControls(const vector<Pick>& matches,bool listed){
        if(matches.empty())return;
        vector<Row> controls(page.rows.begin()+matches.size(),page.rows.end());
        page.rows.resize(matches.size());
        page.gallery=true;
        page.galleryHelp=listed?
            "Cross  Open     Hold Cross  Remove     Options  Filter, sort & undo     Touchpad  Search     Triangle  List":
            "Cross  Open     Hold Cross  Remove     Options  Compare, vote & undo     Touchpad  Search     Triangle  List";
        page.hint+="   ·   Options for actions";
        page.options=[this,controls=std::move(controls)]{
            show(page.title,page.hint);
            for(auto r:controls){
                auto fn=r.choose;r.choose=[this,fn]{back();fn();};
                page.rows.push_back(std::move(r));
            }
        };
        page.find=[this,listed]{
            prompt(listed?"Search Watchlist":"Search saved picks",[this,listed](string q){
                if(listed){watchlistQuery=q;showWatchlist(false);}
                else savedPicks(false,q);
            });
        };
        page.hold=[this,matches,listed]{
            if(size_t(page.pos)>=matches.size())return;
            auto p=matches[page.pos];
            show(listed?"Remove from Watchlist":"Remove from picks",p.title);
            add("Cancel","Keep this title","",[this]{back();});
            add("Remove","Keep the original in your library","",[this,p,listed]{
                if(listed?!setBookmark(p,false):!setPick(p.ref,p.title,false))return;
                back();int cursor=page.pos;
                if(listed)showWatchlist(false);
                else{lastRemoval=p;removalOwner=profileStore.activeId();savedPicks(false);}
                if(page.gallery)page.pos=std::min(cursor,int(page.rows.size())-1);
            });
        };
    }
    int watchlistType=0;
    static string pickRef(const TitlePtr& t){return "evo://"+t->provider+"/"+t->id;}
    bool picked(const string& ref)const{
        return std::any_of(picks.begin(),picks.end(),[&](const Pick& p){return p.ref==ref;});
    }
    bool persistPickCollections(const vector<Pick>& saved,const vector<Pick>& listed){
        if(!profileStoreReady)return true;
        std::vector<ProfilePick> scopedPicks,scopedWatchlist;
        for(const auto& p:saved)scopedPicks.push_back({p.ref,p.title});
        for(const auto& p:listed)scopedWatchlist.push_back({p.ref,p.title});
        return profileStore.setCollections(profileStore.activeId(),scopedPicks,scopedWatchlist);
    }
    bool writePicks(cJSON *state){
        writePickList(state,"picks",picks);
        writePickList(state,"watchlist",watchlist);
        return persistPickCollections(picks,watchlist);
    }
    static void writePickList(cJSON *state,const char *key,const vector<Pick>& items){
        auto *list=cJSON_CreateArray();
        cJSON_AddItemToObject(state,key,list);
        for(const auto &p:items){
            auto *row=cJSON_CreateObject();
            cJSON_AddStringToObject(row,"ref",p.ref.c_str());
            cJSON_AddStringToObject(row,"title",p.title.c_str());
            cJSON_AddItemToArray(list,row);
        }
    }
    static bool validPick(const string& ref,const string& title){
        return (restorable(ref) || seriesPick(ref) || !localPickPath(ref).empty()) && !title.empty() && title.size()<=384 &&
               title.find("://")==string::npos && title.find_first_of("\r\n")==string::npos;
    }
    // Keep passive bookmarks separate from Find Next decisions and votes.
    static bool validBookmark(const Pick& p){
        if(!validPick(p.ref,p.title))return false;
        if(seriesPick(p.ref))return true;
        string provider,id;
        return restorable(p.ref) && splitSource(p.ref,provider,id) &&
               (id.rfind("video:",0)==0 || id.rfind("i:",0)==0);
    }
    bool bookmarked(const string& ref)const{
        return std::any_of(watchlist.begin(),watchlist.end(),[&](const Pick& p){return p.ref==ref;});
    }
    void readPicks(cJSON *state){
        const auto* active=profileStoreReady?profileStore.active():nullptr;
        if(active && active->collectionsPresent){
            for(const auto& p:active->picks)
                if(validPick(p.ref,p.title) && !picked(p.ref))picks.push_back({p.ref,p.title});
            for(const auto& p:active->watchlist)
                if(validBookmark({p.ref,p.title}) && !bookmarked(p.ref))watchlist.push_back({p.ref,p.title});
            return;
        }
        auto *list=prop(state,"picks");
        if(cJSON_IsArray(list))for(auto *r=list->child;r && picks.size()<128;r=r->next){
            auto ref=str(r,"ref"),title=str(r,"title");
            if(validPick(ref,title) && !picked(ref))picks.push_back({ref,title});
        }
        list=prop(state,"watchlist");
        if(cJSON_IsArray(list))for(auto *r=list->child;r && watchlist.size()<128;r=r->next){
            Pick p{str(r,"ref"),str(r,"title")};
            if(validBookmark(p) && !bookmarked(p.ref))watchlist.push_back(p);
        }
        if(active){
            std::vector<ProfilePick> scopedPicks,scopedWatchlist;
            for(const auto& p:picks)scopedPicks.push_back({p.ref,p.title});
            for(const auto& p:watchlist)scopedWatchlist.push_back({p.ref,p.title});
            profileStore.setCollections(active->id,scopedPicks,scopedWatchlist);
        }
    }
    bool setBookmark(Pick pick,bool keep){
        if(!validBookmark(pick) || bookmarked(pick.ref)==keep)return false;
        const auto previous=watchlist;
        const auto previousRemoved=removedBookmark;
        if(keep){
            if(watchlist.size()>=128){page.hint="Remove a Watchlist title to make room.";return false;}
            watchlist.insert(watchlist.begin(),pick);
            if(removedBookmark.ref==pick.ref)removedBookmark={};
        }else{
            watchlist.erase(std::remove_if(watchlist.begin(),watchlist.end(),
                [&](const Pick& p){return p.ref==pick.ref;}),watchlist.end());
            removedBookmark=pick;
        }
        if(!save()){
            watchlist=previous;
            removedBookmark=previousRemoved;
            if(!persistPickCollections(picks,watchlist))
                page.hint="Could not restore the previous Watchlist after the save failed.";
            return false;
        }
        return true;
    }
    void watchlistAction(const TitlePtr& item){
        Pick p{pickRef(item),item->title};
        if(item->live || !validBookmark(p))return;
        add(bookmarked(p.ref)?"Remove from Watchlist":"Add to Watchlist","On this console","",[this,p]{
            bool keep=!bookmarked(p.ref);
            if(setBookmark(p,keep))page.rows[page.pos].label=i18n::text(keep?"Remove from Watchlist":"Add to Watchlist",appLanguage);
        });
        string title=item->series.empty()?item->title:item->series;
        if(!title.empty() && title.find("://")==string::npos && title.size()<=200)
            add("Service watchlists","Choose a service and confirm a matching movie or show","",[this,title,film=item->movie]{
                show("Service watchlists","Choose where to search for "+title);
                add("Search Plex Discover",title,"",[this,title]{loadTracking(false,title,0,true);});
                if(!traktAccess.empty())add("Search Trakt",title,"",[this,title]{loadTracking(true,title,0,true);});
                else add("Connect Trakt","Sign in with a device code","",[this]{traktConnect();});
                for(auto k:{Shelf::Simkl,Shelf::AniList,Shelf::Mal,Shelf::Mdb}){
                    if(shelves[size_t(k)].token.empty())continue;
                    add("Search "+string(shelfName(k)),title,"",[this,k,title,film]{
                        searchShelf(k,film?"movie":"tv",title);
                    });
                    if(k==Shelf::Simkl)add("Search Simkl anime",title,"",[this,title]{searchShelf(Shelf::Simkl,"anime",title);});
                }
            });
    }
    void showWatchlist(bool remember=true){
        if(needsCatalogPin()){catalogAction([this,remember]{showWatchlist(remember);});return;}
        if(remember){watchlistQuery.clear();watchlistType=0;}
        show("Watchlist",watchlist.empty()?"Choose Add to Watchlist beside Play on a library title.":
            watchlistQuery.empty()?"Saved on this console":"Matching "+watchlistQuery,remember);
        vector<Pick> matches;
        for(const auto& p:watchlist){
            if((watchlistType==1 && seriesPick(p.ref)) || (watchlistType==2 && !seriesPick(p.ref)) ||
               (watchlistType==3 && !knownFinished(p.ref)))continue;
            if(watchlistQuery.empty() || matchAt(p.title,watchlistQuery)!=string::npos)matches.push_back(p);
        }
        if(!watchlist.empty())page.hint=std::to_string(matches.size())+" of "+std::to_string(watchlist.size())+
            " saved titles"+(watchlistQuery.empty()?"":"   ·   "+watchlistQuery);
        if(watchlistSort)std::stable_sort(matches.begin(),matches.end(),[this](const Pick& a,const Pick& b){
            if(watchlistSort==1)return natural(a.title,b.title);
            int x=savedYear(a),y=savedYear(b);
            if(!x || !y)return x>y;
            return watchlistSort==2?x>y:x<y;
        });
        for(const auto& p:matches)savedCard(p,true);
        add("Watchlist sources","Plex Discover, Trakt and connected server favorites","",[this]{watchSources();});
        if(!removedBookmark.ref.empty())add("Undo removal",removedBookmark.title,"",[this]{
            if(setBookmark(removedBookmark,true))showWatchlist(false);
        });
        if(!watchlistQuery.empty())add("Clear search","Show all titles","",[this]{
            watchlistQuery.clear();showWatchlist(false);
        });
        if(watchlist.empty())add("Explore","Browse your libraries","",[this]{explore();});
        else{
            static const char* filters[]={"All titles","Videos","TV shows","Known watched"};
            add("Filter Watchlist","Watched status uses loaded sources and local history",filters[watchlistType],[this]{
                show("Filter Watchlist","Choose the titles to show.");
                for(int i=0;i<4;++i)add(filters[i],"",i==watchlistType?"Selected":"",[this,i]{
                    watchlistType=i;back();showWatchlist(false);
                });
                page.pos=watchlistType;
            });
            add("Search Watchlist","Find a saved title","",[this]{prompt("Search Watchlist",[this](string q){
                watchlistQuery=q;showWatchlist(false);
            });});
            if(watchlist.size()>1){
                static const char* orders[]={"Newest saved","Title A–Z","Newest release","Oldest release"};
                add("Sort Watchlist","Titles without a known year appear last",orders[watchlistSort],[this]{
                    show("Sort Watchlist","Choose an order.");
                    for(int i=0;i<4;++i)add(orders[i],"",i==watchlistSort?"Selected":"",[this,i]{
                        watchlistSort=i;back();showWatchlist(false);
                    });
                    page.pos=watchlistSort;
                });
            }
        }
        savedControls(matches,true);
    }
    bool setPick(const string& ref,const string& title,bool keep){
        if(!validPick(ref,title))return false;
        const auto previousPicks=picks;
        const auto previousDecisions=decisions;
        const auto previousSkips=skips;
        const bool previousDeckDirty=deckDirty;
        if(keep && !picked(ref)){
            if(picks.size()>=128){page.hint="Remove a saved pick to make room.";return false;}
            picks.insert(picks.begin(),{ref,title});
        }else if(!keep){
            picks.erase(std::remove_if(picks.begin(),picks.end(),[&](const Pick& p){return p.ref==ref;}),picks.end());
        }
        deckDirty=true;
        if(!keep)forgetDecision(ref);
        if(dashboard)syncHomePicks();
        if(!save()){
            picks=previousPicks;
            decisions=previousDecisions;
            skips=previousSkips;
            deckDirty=previousDeckDirty;
            if(dashboard)syncHomePicks();
            if(!persistPickCollections(picks,watchlist) || !persistActiveDiscovery())
                page.hint="Could not restore the previous saved picks and Find Next history after the save failed.";
            return false;
        }
        return true;
    }
    void pickAction(const TitlePtr& item){
        auto ref=pickRef(item);
        if(item->live || !validPick(ref,item->title))return;
        add(picked(ref)?"Remove from picks":"Save for later","Saved picks on this console","",[this,ref,item]{
            bool keep=!picked(ref);
            if(setPick(ref,item->title,keep))
                page.rows[page.pos].label=keep?"Remove from picks":"Save for later";
        });
    }
    string pickSource(const Pick& p)const{
        if(!localPickPath(p.ref).empty())return p.ref.substr(6,p.ref.find('/')-6);
        string provider,id;
        if(!splitSource(p.ref,provider,id))return {};
        auto *src=evo_provider_find(provider.c_str());
        return src && src->name?src->name:provider;
    }
    void openPick(Pick p,bool fromWatchlist=false){
        if(!localPickPath(p.ref).empty()){
            show(p.title,pickSource(p));
            add("Open","Continue from your saved position","",[this,p]{localOpen(p.ref,p.title);});
        }else{
            string provider,id;
            if(!splitSource(p.ref,provider,id))return;
            auto *src=evo_provider_find(provider.c_str());
            show(p.title,pickSource(p));
            if(src && src->is_configured && src->is_configured() && (!src->needs_sign_in || !src->needs_sign_in())){
                if(seriesPick(p.ref)){
                    add("Browse episodes",provider,"",[this,p,provider,id]{singleCatalog(p.title,provider,"",id,0);});
                }else{
                    double at=recent_lookup(p.ref.c_str());
                    if(at>0)add("Resume","Continue watching","",[this,p,at]{
                        parentalAuthorize(true,"",[this,p,at]{
                            if(!ProviderHostScreen::launchRecent(p.ref.c_str(),p.title.c_str(),at))
                                page.hint="Reconnect the source.";
                        },p.ref);
                    });
                    add("Play","From the beginning","",[this,p]{
                        parentalAuthorize(true,"",[this,p]{
                            if(!ProviderHostScreen::launchRecent(p.ref.c_str(),p.title.c_str(),0))
                                page.hint="Reconnect the source.";
                        },p.ref);
                    });
                    add("Add to Multiview","Keep this pick","",[this,p]{
                        parentalAuthorize(true,"",[this,p]{
                            if(pin(p.ref,p.title))paneMenu();else page.hint="Already selected or no room.";
                        },p.ref);
                    });
                }
                if(src->list_catalog && (id.find("i:")==0 || seriesPick(p.ref) || provider=="plex"))
                    add("More like this","Related titles","",[this,provider,id,p]{
                        singleCatalog("More like "+p.title,provider,"","sim:"+id,0);
                    });
            }else add("Reconnect","Sign in to the original library","",[this,provider]{openSource(provider.c_str());});
        }
        if(fromWatchlist){
            add("Remove from Watchlist","Keep the original in your library","",[this,p]{
                if(setBookmark(p,false)){back();showWatchlist(false);}
            });
            return;
        }
        add("Remove from picks","Keep the original in your library","",[this,p]{
            if(!setPick(p.ref,p.title,false))return;
            lastRemoval=p;removalOwner=profileStore.activeId();back();
            while(!history.empty() && page.route!=Route::SavedPicks && !page.homeFeed && !inDeck())back();
            if(page.route==Route::SavedPicks)savedPicks(false);
        });
    }
    Pick lastRemoval;
    string removalOwner;
    void savedPicks(bool remember=true,string filter={}){
        show("Saved picks",picks.empty()?"Choose Save for later on a library title.":
            filter.empty()?"Saved on this console":"Matching "+filter,remember,Route::SavedPicks);
        vector<Pick> matches;
        for(auto p:picks){
            auto same=[](unsigned char a,unsigned char b){return std::tolower(a)==std::tolower(b);};
            if(!filter.empty() && std::search(p.title.begin(),p.title.end(),filter.begin(),filter.end(),same)==p.title.end())continue;
            matches.push_back(p);
            savedCard(p,false);
        }
        if(removalOwner==profileStore.activeId() && !lastRemoval.ref.empty() && !picked(lastRemoval.ref)){
            add("Undo removal",lastRemoval.title,"",[this]{
                if(removalOwner==profileStore.activeId() && setPick(lastRemoval.ref,lastRemoval.title,true)){lastRemoval={};savedPicks(false);}
            });
        }
        if(!filter.empty())add("Clear search","Return to all saved picks","",[this]{savedPicks(false);});
        if(matches.size()>=2){
            add("Compare picks","Select two or three titles","",[this,matches]{shortlist(matches,{},false);});
            add("Choose together","Private vote for two to twelve titles","",[this,matches]{shortlist(matches,{},true);});
        }
        if(picks.empty())add("Explore","Browse your libraries","",[this]{explore();});
        else add("Search picks","Find a saved title","",[this]{prompt("Search saved picks",[this](string q){savedPicks(false,q);});});
        savedControls(matches,false);
    }

    struct Ballot {
        vector<Pick> list;
        int people=0,guest=0,index=0;
        std::array<int,12> totals{},minimum{};
        explicit Ballot(vector<Pick> items,int guests):list(std::move(items)),people(guests){minimum.fill(2);}
        void cast(int value){
            if(guest>=people || value<0 || value>2 || list.empty() || list.size()>minimum.size())return;
            totals[index]+=value;minimum[index]=std::min(minimum[index],value);
            if(++index==int(list.size())){index=0;++guest;}
        }
        int winner()const{
            if(guest!=people || !people)return -1;
            int best=-1;
            for(int i=0;i<int(list.size());i++){
                if(!minimum[i])continue;
                if(best<0 || minimum[i]>minimum[best] ||
                   (minimum[i]==minimum[best] && totals[i]>totals[best]))best=i;
            }
            return best;
        }
    };
    // Replace the current page on each ballot. No ballot, rating or voter
    // identity is attached to the history stack, preferences or server.
    void nextVote(const std::shared_ptr<Ballot>& b,bool handoff){
        if(b->guest==b->people){
            sensitive=false;int i=b->winner();
            show("Choose together",i<0?"No title worked for everyone.":"Everyone agreed on this pick.",false);
            if(i>=0){
                Pick winner=b->list[i];
                add(winner.title,pickSource(winner),"Open",[this,winner]{openPick(winner);});
            }
            add("Back to shortlist","Choose other titles","",[this]{back();});
            return;
        }
        sensitive=true;
        string guest="Guest "+std::to_string(b->guest+1)+" of "+std::to_string(b->people);
        if(handoff){
            show("Pass the controller",guest,false);
            add("Ready","Previous votes stay private","",[this,b]{nextVote(b,false);});
            return;
        }
        show(b->list[b->index].title,guest+"   ·   Pick "+std::to_string(b->index+1)+" of "+std::to_string(b->list.size()),false);
        for(int value=2;value>=0;--value)add(value==2?"Yes":value?"Maybe":"Not tonight",
            pickSource(b->list[b->index]),"",[this,b,value]{b->cast(value);nextVote(b,b->index==0);});
    }
    void comparePicks(const vector<Pick>& items){
        show("Compare picks","Select a title to open it.");
        for(auto &p:items){
            string info=pickSource(p),status;
            if(dashboard)for(auto &entry:dashboard->bands){
                for(auto &card:entry.second.cards)if(card.key==p.ref && card.row.item){
                    auto t=card.row.item;
                    info=t->name+"    "+t->facts;
                    if(t->duration>0)info+="   ·   "+std::to_string(t->duration/60)+" min";
                    status=t->played?"Watched":t->resume>0?"In progress":"";
                }
            }
            string file=localPickFile(p.ref);
            if(!file.empty()){
                info+="    "+extension(file);
                if(positions.count(file) || recent_lookup(file.c_str())>0)status="In progress";
            }
            add(p.title,info,status,[this,p]{openPick(p);},{},nullptr,"Saved pick",0,knownFinished(p.ref));
        }
        add("Choose together","Vote on these picks","",[this,items]{voteSetup(items);});
    }
    void voteSetup(const vector<Pick>& items){
        show("Choose together","How many people are voting? Votes stay on this screen.");
        for(int i=2;i<=8;i++)add(std::to_string(i)+" people","Pass the controller after each turn","",[this,items,i]{
            nextVote(std::make_shared<Ballot>(items,i),false);
        });
    }
    void shortlist(const vector<Pick>& available,vector<Pick> selected,bool vote,bool remember=true,int cursor=0){
        show(vote?"Choose together":"Compare picks",vote?"Select 2 to 12 titles":"Select 2 or 3 titles",remember);
        auto pool=std::make_shared<vector<Pick>>(available);
        add(vote?"Start voting":"Compare",std::to_string(selected.size())+" selected","",[this,selected,vote]{
            if(selected.size()<2){page.hint="Choose at least two titles.";return;}
            // The Flutter ballot uses the saved order for tied candidates,
            // independent of the order in which they were checked.
            vector<Pick> ordered;
            for(auto &p:picks)if(std::any_of(selected.begin(),selected.end(),[&](auto &v){return v.ref==p.ref;}))
                ordered.push_back(p);
            if(ordered.size()<2){page.hint="Choose at least two available titles.";return;}
            if(vote)voteSetup(ordered);else comparePicks(ordered);
        });
        for(auto &p:*pool){
            bool chosen=std::any_of(selected.begin(),selected.end(),[&](auto &v){return v.ref==p.ref;});
            add(p.title,pickSource(p),chosen?"Selected":"",[this,p,pool,selected,vote]()mutable{
                auto it=std::find_if(selected.begin(),selected.end(),[&](auto &v){return v.ref==p.ref;});
                if(it!=selected.end())selected.erase(it);
                else if(selected.size()<(vote?12u:3u))selected.push_back(p);
                else {page.hint=vote?"Choose up to twelve titles.":"Choose up to three titles.";return;}
                shortlist(*pool,std::move(selected),vote,false,page.pos);
            },{},nullptr,{},0,knownFinished(p.ref));
        }
        page.pos=std::clamp(cursor,0,int(page.rows.size())-1);
    }
    void findSources(){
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
            catalogAction([this]{if(apiKey.empty())seerr();else discover("",1);});
        });
        add("Saved picks","Return to your shortlist","",[this]{savedPicks();});
        add("Search","Find something across libraries","",[this]{search();});
    }
