// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Keep provider IDs opaque until a user chooses playback.
    static TitlePtr toTitle(const evo_provider_item_t& item,const string& provider,const string& name){
        string title=item.title,id=item.id;
        string facts=*item.facts?item.facts:item.subtitle;
        if(*item.rating)facts+="    Rating "+string(item.rating);
        if(*item.cert)facts+="    "+string(item.cert);
        string summary=item.overview;
        if(*item.now_title)summary="Now   "+string(item.now_title)+"\nNext   "+string(item.next_title);
        auto result=std::make_shared<TitleItem>(TitleItem{provider,name,id,title,facts,summary,
            *item.backdrop_url?item.backdrop_url:item.art_url,item.resume_pos_sec,item.duration_sec,
            !!item.played,!!item.favorite,!!item.is_folder,!!item.is_live,!!item.plz_movie,
            item.plz_series,item.plz_year,item.plz_season1-1,item.plz_episode1-1});
        result->videoHeight=item.plz_height;result->remaining=item.plz_remaining;
        if(*item.plz_logo){
            string base=*item.art_url?item.art_url:item.backdrop_url;
            auto at=base.find(provider=="plex"?"/library/":"/Items/");
            if(at!=string::npos && web(base) && !base.find("https://")){
                if(provider=="plex")result->logo=base.substr(0,at)+item.plz_logo;
                else if(provider=="jellyfin" || provider=="emby")
                    result->logo=base.substr(0,at)+"/Items/"+item.plz_logo+"/Images/Logo";
            }
        }
        result->rating=item.rating;result->entry=safeId(item.plz_entry);
        result->video=item.is_live || item.kind==EVO_MEDIA_VIDEO || item.detail==1 || item.detail==2;
        return result;
    }
    struct Catalog {
        Hub *owner;
        unsigned version;
        string provider,query,parent;
        int page;
    };
    int looking=0,errors=0;
    void catalogDone(bool ok){
        if(!ok)errors++;
        if(--looking==0){
            loading="Connecting";busy=false;
            page.hint=errors?"Some servers were unavailable. Check Media servers.":"Select a result to browse, play or add to Multiview.";
            if(page.plexServers){
                page.browse.reset();
                page.hint=errors?"Could not reach Plex. Try again.":page.rows.empty()?"No servers found.":
                    "You can add or switch servers later in Settings.";
                if(errors || page.rows.empty())add("Try again","","",[this]{
                    back();
                    if(auto p=evo_provider_find("plex"))openConnectedCatalog(p);
                },{},nullptr,"Action");
                if(auto p=evo_provider_find("plex")){
                    add("Add a server by address","","",[this,p]{back();plexAddress(p);},{},nullptr,"Action");
                    if(p->qc_start && p->qc_poll && p->qc_cancel)
                        add("Sign in with a different account","","",[this,p]{back();startPairing(p);},{},nullptr,"Action");
                }
                return;
            }
            if(page.browse){
                auto current=page.browse;
                current->errors=errors!=0;
                if(current->tab==0){
                    current->split=int(page.rows.size());
                    for(auto &row:current->ranked)page.rows.push_back(std::move(row));
                    current->ranked.clear();
                    if(page.rows.empty())current->split=-1;
                }
                if(current->errors && page.rows.empty())add("Retry","Try unavailable sources again","",[this]{retryBrowse();},{},nullptr,"Retry");
                finishBrowse();
                if(!current->focusEntry.empty()){
                    for(size_t i=0;i<page.rows.size();++i){
                        const auto& item=page.rows[i].item;
                        if(item && item->entry==current->focusEntry){page.pos=int(i);break;}
                    }
                    current->focusEntry.clear();
                }
                if(!current->library.empty() && current->number==0 && !page.rows.empty()){
                    const auto &anchor=current->anchors[current->tab];
                    page.pos=std::clamp(anchor.index,0,int(page.rows.size())-1);
                    if(!anchor.id.empty()){
                        int nearest=-1;
                        for(int i=0;i<int(page.rows.size());++i){
                            auto& r=page.rows[i];
                            if(r.item && r.item->id==anchor.id &&
                               (nearest<0 || std::abs(i-anchor.index)<std::abs(nearest-anchor.index)))nearest=i;
                        }
                        if(nearest>=0)page.pos=nearest;
                    }
                }
            }
        }
    }
    void catalog(const evo_provider_t *p,string query,string parent,int number){
        auto *request=new Catalog{this,generation,p->id,query,parent,number};
        auto cb=[](int ok,const evo_provider_item_t *items,int count,int more,void *arg){
            std::unique_ptr<Catalog> c(static_cast<Catalog*>(arg));
            auto &h=*c->owner;
            if(!h.visible || c->version!=h.generation)return;
            string provider=c->provider;
            const auto *src=evo_provider_find(provider.c_str());
            string name=src && src->name?src->name:provider;
            auto browse=h.page.browse;
            const bool shelves=browse && browse->tab==0;
            // Either network call may finish first. Keep the two shelf orders independent.
            const bool ranked=shelves && c->parent.rfind("plzview:rated:",0)==0;
            if(ranked)h.page.rows.swap(browse->ranked);
            if(ok && items)for(int i=0;i<count && i<(shelves?24:500);i++){
                auto &item=items[i];
                if(!*item.id || !*item.title)continue;
                string title=item.title,id=item.id,detail=item.subtitle;
                if(item.is_folder && item.detail!=2){
                    h.add(title,detail,name,[&h,title,provider,id,detail]{h.openLibrary(title,provider,id,detail);},item.art_url,nullptr,resultType(item),item.plz_year,item.played && !item.is_live);
                    h.page.rows.back().remaining=item.plz_remaining;
                    continue;
                }
                auto data=toTitle(item,provider,name);
                h.rememberArt(data,item.art_url);
                h.add(title,detail,name,[&h,data]{h.titleScreen(data);},*item.art_url?item.art_url:item.backdrop_url,data,resultType(item));
            }
            if(ranked)h.page.rows.swap(browse->ranked);
            if(!shelves && ok && more && c->page<1000){
                auto prev=*c;
                h.add("More from "+name,"Next page",name,[&h,prev,name]{
                    auto filters=h.page.browse;
                    if(filters && filters->receivedPage){filters->receivedPage(prev.page+1);return;}
                    h.singleCatalog(name,prev.provider,prev.query,prev.parent,prev.page+1);
                    h.inheritFilters(filters);
                },{},nullptr,"Next page");
            }
            h.catalogDone(ok);
        };
        int rc=-1;
        if(!query.empty() && p->search)rc=p->search(request->query.c_str(),number,cb,request);
        if(query.empty() && p->list_catalog)rc=p->list_catalog(request->parent.c_str(),number,cb,request);
        if(rc<0){delete request;catalogDone(false);}
    }
    void inheritFilters(const std::shared_ptr<Browse>& old){
        if(!old || !page.browse || old==page.browse)return;
        auto& b=*page.browse;
        b.library=old->library;b.libraryName=old->libraryName;b.tab=old->tab;
        b.anchors=old->anchors;
        if(!b.library.empty())page.title=b.libraryName;
        b.kind=old->kind;b.source=old->source;b.state=old->state;b.term=old->term;b.sort=old->sort;
        if(!busy)applyBrowse();
    }
    void retryBrowse(int requestedPage=-1,string focusEntry={}){
        auto old=page.browse;
        if(!old)return;
        if(old->receivedPage){old->receivedPage(old->number);return;}
        if(old->tab==0){openLibraryTab(old->libraryName,old->provider,old->library,0,"",false);return;}
        const string name=page.title;
        const bool split=page.splitSearch;
        if(!history.empty())back();
        if(!old->provider.empty()){
            singleCatalog(name,old->provider,old->query,old->parent,
                          requestedPage<0?old->number:requestedPage,std::move(focusEntry));
        }
        else if(!old->query.empty())submitSearch(old->query,split);
        inheritFilters(old);
    }
    inline static const char* libraryTabs[]={"Recommended","Browse","Collections","Playlists","Genres","Search","Sort and filter","More"};
    void openLibraryTab(string title,string provider,string library,int tab,string term,bool remember){
        static const char* views[]={"recent","","collections","playlists","genres","search"};
        auto *p=evo_provider_find(provider.c_str());
        if(!p || !p->list_catalog || tab<0 || tab>5){page.hint="Server is unavailable";return;}
        string arg=encode(term);
        if(arg.size()>398){page.hint="Search is too long";return;}
        string parent=tab==1?library:"plzview:"+string(views[tab])+":"+arg+":"+library;
        std::array<Browse::Anchor,6> anchors{};
        if(auto old=page.browse;!remember && old && old->library==library && old->provider==provider){
            anchors=old->anchors;
            if(old->tab>=0 && old->tab<5 && size_t(page.pos)<page.rows.size()){
                auto& row=page.rows[page.pos];
                anchors[old->tab]={row.item?row.item->id:"",page.pos};
            }
        }
        show(title,"Browsing "+provider,remember);
        page.gallery=true;
        auto b=page.browse=std::make_shared<Browse>();
        b->library=library;b->libraryName=title;b->provider=provider;b->parent=parent;b->tab=tab;
        b->control=tab;b->anchors=std::move(anchors);
        if(!term.empty())page.title=title+"   ·   "+term;
        looking=tab==0?2:1;errors=0;busy=true;
        const int previous=evo_provider_row_limit();
        if(tab==0)evo_provider_set_row_limit(24);
        catalog(p,"",parent,0);
        if(tab==0){
            catalog(p,"","plzview:rated::"+library,0);
            evo_provider_set_row_limit(previous);
        }
    }
    void settleLibraryTab(){
        auto b=page.browse;
        if(!b || b->settling<0)return;
        if(!visible || busy || overlay || submit || !page.gallery || b->control!=b->settling || evo_keyboard_is_open()){
            b->settling=-1;return;
        }
        if(HomeClock::now()<b->settleAt)return;
        int index=std::exchange(b->settling,-1);
        if(index!=b->tab && index<5)chooseLibraryControl(index);
    }
    void chooseLibraryControl(int index){
        auto b=page.browse;
        if(!b || b->library.empty())return;
        if(index==5){
            prompt("Search this library",[this,b](string q){
                if(b==page.browse && !q.empty())openLibraryTab(b->libraryName,b->provider,b->library,5,q,false);
            });
        }else if(index==6)browseMenu();
        else if(index==7)libraryMore();
        else if(index==b->tab && !page.rows.empty())b->control=-1;
        else openLibraryTab(b->libraryName,b->provider,b->library,index,"",false);
    }
    void libraryMore(){
        auto b=page.browse;
        show("Library",b->libraryName);
        for(int i=0;i<=6;++i)add(libraryTabs[i],i==3?"Server playlists":"",i==b->tab?"Selected":"",
            [this,b,i]{back();if(page.browse==b)chooseLibraryControl(i);});
        add("Refresh","Reload this view","",[this]{back();retryBrowse();});
        add("Appearance","Poster size and artwork","",[this]{appearanceMenu();});
        if(dashboard)add("Library layout","Order and visibility","",[this]{libraryLayout();});
        add("Switch library","Choose from the sidebar","",[this]{back();openDrawer();});
        page.pos=b->tab;
    }
    bool libraryShelves()const{
        auto b=page.browse;
        return b && b->tab==0 && b->split>=0 && b->sort==0 && b->kind.empty() &&
            b->state.empty() && b->term.empty() && b->source.empty() && hasGallery();
    }
    bool libraryInput(uint32_t keys){
        using namespace PadButtons;
        auto b=page.browse;
        if(!b || b->library.empty() || (hasGallery() && gallery.letter>=0))return false;
        if(keys&TouchPad){chooseLibraryControl(5);return true;}
        if(keys&Options){browseMenu();return true;}
        if(!hasGallery()){
            if((keys&Up) && page.pos==0){libraryMore();return true;}
            if((keys&Cross) && page.rows.empty()){libraryMore();return true;}
            return false;
        }
        int &control=b->control;
        if(control>=0){
            if(keys)b->settling=-1;
            if(keys&Circle)openDrawer();
            else if(keys&Down)control=-1;
            else if(keys&Left){if(control==0)openDrawer();else --control;}
            else if(keys&Right)control=std::min(7,control+1);
            else if(keys&Cross)chooseLibraryControl(control);
            else if(keys&Triangle){control=-1;return false;}
            if((keys&(Left|Right)) && !overlay && control>=0 && control<5 && control!=b->tab){
                b->settling=control;
                b->settleAt=HomeClock::now()+std::chrono::milliseconds(plztv::tabSettleMs);
            }
            return true;
        }
        if(keys&Circle){control=b->tab;return true;}
        if(libraryShelves()){
            int &pos=page.pos,split=b->split,n=int(page.rows.size());
            bool lower=pos>=split;
            if(keys&Up){
                if(lower && split)pos=std::min(pos-split,split-1);else control=b->tab;
            }else if(keys&Down){if(!lower && n>split)pos=std::min(n-1,split+pos);}
            else if(keys&(Left|L1)){
                if(pos==(lower?split:0) && (keys&Left))openDrawer();
                else pos=std::max(lower?split:0,pos-((keys&L1)?6:1));
            }else if(keys&(Right|R1))pos=std::min((lower?n:split)-1,pos+((keys&R1)?6:1));
            else return false;
            return true;
        }
        const int cols=plztv::GridLayout(appearance.scale()).columns;
        if((keys&Up) && page.pos<cols){
            control=page.pos<5?b->tab:std::min(7,page.pos);
            return true;
        }
        return false;
    }
    void singleCatalog(const string& title,const string& id,string query,string parent,int number,string focusEntry={},bool servers=false){
        auto *p=evo_provider_find(id.c_str());
        if(!p){page.hint="Server is unavailable";return;}
        show(title,"Browsing "+id);page.gallery=true;page.browse=std::make_shared<Browse>();page.browse->query=query;looking=1;errors=0;busy=true;
        page.browse->provider=id;page.browse->parent=parent;page.browse->number=number;
        page.plexServers=servers && id=="plex" && parent.empty() && query.empty();
        if(page.plexServers)page.gallery=false;
        page.browse->focusEntry=std::move(focusEntry);
        for(string op:{"artists","artist","albums","songs","mix","newmusic","popular","audiolists"})
            if(parent.rfind("plzview:"+op+":",0)==0)page.browse->musicView=true;
        if(!history.empty() && history.back().browse && history.back().browse->musicView &&
           (parent.rfind("fol:",0)==0 || parent.rfind("folder:",0)==0 || parent.rfind("plzplaylist:",0)==0))
            page.browse->musicView=true;
        if(parent.rfind("plzplaylist:",0)==0){
            ListTarget target{id,{},{}};
            if(id=="plex" && parent.rfind("plzplaylist:@",0)==0)
                target.machine=safeId(parent.substr(13,parent.rfind(':')-13));
            if(target.bind())page.browse->listScope=target.scope;
        }
        catalog(p,query,parent,number);
    }
    vector<const evo_provider_t*> connected(bool search){
        vector<const evo_provider_t*> servers;
        for(int i=0;i<evo_provider_count();i++){
            auto *p=evo_provider_at(i);
            if(!p || !p->id || !p->is_configured || !p->is_configured() || (p->needs_sign_in && p->needs_sign_in()))continue;
            if(search?((p->caps&EVO_PROVIDER_CAP_SEARCH) && p->search):
                      ((p->caps&EVO_PROVIDER_CAP_CATALOG) && p->list_catalog))
                servers.push_back(p);
        }
        return servers;
    }
    void explore(){
        if(needsCatalogPin()){catalogAction([this]{explore();});return;}
        show("Explore","Browse connected catalogs or discover titles through Seerr");
        for(auto *p:connected(false)){
            string name=p->name?p->name:p->id,id=p->id;
            add(name,"Browse library","",[this,id,name]{singleCatalog(name,id,"","",0);});
        }
        add("Seerr","Discover, search and request media","",[this]{seerr();});
        add("Media servers","Add or reconnect a server","",[this]{connectors();});
    }
    void search(){
        if(page.route==Route::Search){systemSearch();return;}
        searchEditor(page.browse?page.browse->query:string{});
    }
    bool rail()const{
        return visible && !busy && !reading && !mosaic.active && history.empty() && page.route==Route::Rail && !page.rows.empty();
    }
