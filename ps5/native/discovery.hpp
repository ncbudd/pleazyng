// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Keep provider IDs opaque until a user chooses playback.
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
            if(ok && items)for(int i=0;i<count && i<500;i++){
                auto &item=items[i];
                if(!*item.id || !*item.title)continue;
                string title=item.title,id=item.id,detail=item.subtitle;
                bool folder=item.is_folder;
                double resume=item.resume_pos_sec;
                h.add(title,detail,name,[&h,title,id,folder,resume,provider,name]{
                    if(folder){h.singleCatalog(title,provider,"",id,0);return;}
                    string ref="evo://"+provider+"/"+id;
                    h.show(title,name);
                    auto launch=[&h,ref,title](double start){
                        if(!ProviderHostScreen::launchRecent(ref.c_str(),title.c_str(),start))
                            h.page.hint="Unable to play this item. Reconnect the source.";
                    };
                    if(resume>0)h.add("Resume",title,name,[launch,resume]{launch(resume);});
                    h.add("Play",title,name,[launch]{launch(0);});
                    h.add("Add to Multiview",title,name,[&h,ref,title]{
                        if(h.pin(ref,title))h.paneMenu();
                        else h.page.hint="Already selected or all four panes are in use.";
                    });
                });
            }
            if(ok && more && c->page<1000){
                auto prev=*c;
                h.add("More from "+name,"Next page","",[&h,prev,name]{
                    h.singleCatalog(name,prev.provider,prev.query,prev.parent,prev.page+1);
                });
            }
            h.catalogDone(ok);
        };
        int rc=-1;
        if(!query.empty() && p->search)rc=p->search(request->query.c_str(),number,cb,request);
        if(query.empty() && p->list_catalog)rc=p->list_catalog(request->parent.c_str(),number,cb,request);
        if(rc<0){delete request;catalogDone(false);}
    }
    void singleCatalog(const string& title,const string& id,string query,string parent,int number){
        auto *p=evo_provider_find(id.c_str());
        if(!p){page.hint="Server is unavailable";return;}
        show(title,"Browsing "+id);looking=1;errors=0;busy=true;
        catalog(p,query,parent,number);
    }
    vector<const evo_provider_t*> connected(bool search){
        vector<const evo_provider_t*> servers;
        for(int i=0;i<evo_provider_count();i++){
            auto *p=evo_provider_at(i);
            if(!p || !p->id || !p->is_configured || !p->is_configured())continue;
            if(search?((p->caps&EVO_PROVIDER_CAP_SEARCH) && p->search):
                      ((p->caps&EVO_PROVIDER_CAP_CATALOG) && p->list_catalog))
                servers.push_back(p);
        }
        return servers;
    }
    void explore(){
        show("Explore","Browse connected catalogs or discover titles through Seerr");
        for(auto *p:connected(false)){
            string name=p->name?p->name:p->id,id=p->id;
            add(name,"Browse library","",[this,id,name]{singleCatalog(name,id,"","",0);});
        }
        add("Seerr","Discover, search and request media","",[this]{seerr();});
        add("Media servers","Add or reconnect a server","",[this]{openSource("");});
    }
    void search(){
        prompt("Search connected media servers and recent items",[this](string q){
            if(q.empty())return;
            show("Search","Results for "+q);
            for(int i=0;i<recent_file_count;i++){
                string title=recent_files[i].title,path=recent_files[i].path;
                double start=recent_files[i].last_pos;
                auto same=[](unsigned char a,unsigned char b){return std::tolower(a)==std::tolower(b);};
                if(std::search(title.begin(),title.end(),q.begin(),q.end(),same)==title.end())continue;
                add(title,"Continue watching",pleazyng::origin(path.c_str()),[this,title,path,start]{
                    if(path.compare(0,6,"evo://"))play(path,title);
                    else ProviderHostScreen::launchRecent(path.c_str(),title.c_str(),start);
                });
            }
            auto servers=connected(true);
            if(servers.empty()){page.hint="No searchable servers connected. Open Media servers to add one.";return;}
            loading="Searching connected servers";looking=(int)servers.size();busy=true;errors=0;
            for(auto *p:servers)catalog(p,q,"",0);
        });
    }
    bool rail()const{
        return visible && !busy && !reading && !mosaic.active && history.empty() && page.title=="PLEAZYNG" && !page.rows.empty();
    }
