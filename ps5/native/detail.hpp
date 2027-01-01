// SPDX-License-Identifier: GPL-3.0-or-later
// Provider-backed TV title pages shared by Search and Explore.
    struct TitleTask {Hub *owner;unsigned version;TitlePtr item;int row;bool watched;};
    template<typename Target>
    static bool artwork(const string& url,const std::shared_ptr<Target>& dest,std::shared_ptr<int> pending={},bool plex=false,const string& albumAuth={},uint64_t maxPixels=12000000,int maxEdge=0){
        if(!web(url) || url.compare(0,8,"https://"))return false;
        struct Pending {
            std::weak_ptr<Target> target;
            std::shared_ptr<int> counter;
            uint64_t maxPixels;
            int maxEdge;
            ~Pending(){if(counter)--*counter;}
        };
        auto req=new Pending{dest,pending,maxPixels,maxEdge};
        if(pending)++*pending;
        char auth[1200]{};
        const char *headers[]={"X-Pleazyng-Private: 1",auth};
        bool send=plex && evo_plex_art_auth_header(url.c_str(),auth,sizeof auth) &&
                  !std::strpbrk(auth,"\r\n");
        if(!albumAuth.empty()){
            if(albumAuth.find_first_of("\r\n")!=string::npos){delete req;return false;}
            send=true;headers[1]=albumAuth.c_str();
        }
        int rc=evo_net_request_async_image("GET",url.c_str(),nullptr,headers,send?2:1,
            [](int ok,int status,const char* data,size_t size,void *arg){
                std::unique_ptr<Pending> request(static_cast<Pending*>(arg));
                auto d=request->target.lock();
                if(!d || !ok || status!=200 || !data || size>6u<<20)return;
                auto *bytes=reinterpret_cast<const stbi_uc*>(data);
                int width=0,height=0,channels;
                bool webp=WebPGetInfo(bytes,size,&width,&height);
                if(!webp && !stbi_info_from_memory(bytes,int(size),&width,&height,&channels))return;
                if(width<=0 || height<=0 || uint64_t(width)*height>request->maxPixels)return;
                if(webp){
                    d->pixels.resize(size_t(width)*height);
                    if(!WebPDecodeRGBAInto(bytes,size,reinterpret_cast<uint8_t*>(d->pixels.data()),
                                           d->pixels.size()*4,width*4)){d->pixels.clear();return;}
                }else{
                    auto *image=stbi_load_from_memory(bytes,int(size),&width,&height,&channels,4);
                    if(!image)return;
                    d->pixels.resize(size_t(width)*height);
                    std::memcpy(d->pixels.data(),image,d->pixels.size()*4);
                    stbi_image_free(image);
                }
                // Queue thumbnails stay small even when a server ignores the requested size.
                int edge=request->maxEdge;
                if(edge>0 && std::max(width,height)>edge){
                    int w=std::max(1,width*edge/std::max(width,height));
                    int h=std::max(1,height*edge/std::max(width,height));
                    vector<uint32_t> resized(size_t(w)*h);
                    for(int y=0;y<h;++y)for(int x=0;x<w;++x)
                        resized[size_t(y)*w+x]=d->pixels[size_t(y*height/h)*width+x*width/w];
                    d->pixels.swap(resized);width=w;height=h;
                }
                d->width=width;d->height=height;
                d->accent=plztv::accent(d->pixels.data(),d->width,d->height);
            },req);
        if(rc!=EVO_NET_ASYNC_OK){delete req;return false;}
        return true;
    }
    static string flagTitle(const TitleItem& item,bool watched){
        return watched?(item.played?"Mark unwatched":"Mark watched"):
                        (item.favorite?"Remove favorite":"Add favorite");
    }
    void syncTitleFlag(const TitlePtr& item,bool watched,bool value){
        // Never propagate a write to a different copy of the same title.
        auto apply=[&](const TitlePtr& other){
            if(!other || other->provider!=item->provider || other->id!=item->id)return;
            if(watched){other->played=value;other->resume=0;}
            else other->favorite=value;
        };
        apply(item);
        for(auto &past:history){
            for(auto &row:past.rows)apply(row.item);
            if(past.browse)for(auto& row:past.browse->original)apply(row.item);
        }
        if(dashboard)for(auto& band:dashboard->bands)for(auto& card:band.second.cards){
            apply(card.row.item);
            if(watched && card.key==pickRef(item))card.progress=-1;
        }
        if(watched && page.details){page.details->watched=value;page.details->progress=-1;}
    }
    void toggleTitle(const TitlePtr& item,bool watched){
        auto *p=evo_provider_find(item->provider.c_str());
        if(!p || !p->item_action)return;
        auto *req=new TitleTask{this,generation,item,page.pos,watched};
        const char *action=watched?(item->played?"unplayed":"played"):(item->favorite?"unfav":"fav");
        busy=true;loading="Updating "+item->name;
        int rc=p->item_action(item->id.c_str(),action,[](int ok,const char*,void *arg){
            std::unique_ptr<TitleTask> t(static_cast<TitleTask*>(arg));
            auto &h=*t->owner;
            if(!h.visible || t->version!=h.generation)return;
            h.busy=false;h.loading="Connecting";
            if(!ok){h.page.hint="The server declined the change";return;}
            h.syncTitleFlag(t->item,t->watched,t->watched?!t->item->played:!t->item->favorite);
            h.page.rows[t->row].label=flagTitle(*t->item,t->watched);
            h.page.hint="Updated on "+t->item->name;
        },req);
        if(rc){delete req;busy=false;loading="Connecting";page.hint="Could not update the server";}
    }
    void titleInfo(const TitlePtr& item){
        auto *p=evo_provider_find(item->provider.c_str());
        if(!p || !p->panel)return;
        auto *req=new TitleTask{this,generation,item,0,false};
        busy=true;loading="Loading details";
        int rc=p->panel(item->id.c_str(),"details",[](int ok,const evo_provider_row_t* rows,int count,void *arg){
            std::unique_ptr<TitleTask> t(static_cast<TitleTask*>(arg));
            auto &h=*t->owner;
            if(!h.visible || h.generation!=t->version)return;
            h.busy=false;h.loading="Connecting";
            if(!ok || !rows || count<1){h.page.hint="No more information on this server";return;}
            h.show("Details and cast",t->item->title);
            for(int i=0;i<count && i<256;i++){
                const auto &r=rows[i];
                string who=r.title,detail=r.detail;
                if(who.empty())continue;
                auto *src=evo_provider_find(t->item->provider.c_str());
                bool actor=string(r.group)=="cast" && src && src->search;
                auto id=t->item->provider;
                h.add(who,detail,actor?"Search":"",[&h,actor,id,who,detail]{
                    if(actor)h.singleCatalog(who,id,who,"",0);
                    else h.page.hint=detail.empty()?who:detail;
                });
            }
        },req);
        if(rc){delete req;busy=false;loading="Connecting";page.hint="Could not load details";}
    }
    static string playbackClock(int64_t seconds){
        auto two=[](int64_t value){return (value<10?"0":"")+std::to_string(value);};
        auto minutes=seconds/60;
        return (minutes>=60?std::to_string(minutes/60)+":"+two(minutes%60):std::to_string(minutes))
            +":"+two(seconds%60);
    }
    // Providers do not always expose a common GUID. Never merge watch
    // progress or mediate a write by title. Only offer a manual comparison
    // for compatible metadata, with distinct opaque references.
    static bool comparable(const TitleItem& a,const TitleItem& b){
        if(a.live || b.live || a.folder!=b.folder || a.movie!=b.movie || a.title.empty() ||
           a.title!=b.title || (a.provider==b.provider && a.id==b.id))return false;
        if(a.movie || a.folder)return a.year>0 && a.year==b.year;
        return !a.series.empty() && a.series==b.series && a.season>=0 && a.season==b.season &&
            a.episode>=0 && a.episode==b.episode && (!a.year || !b.year || a.year==b.year);
    }
    void sourceChoices(const TitlePtr& item){
        if(item->live || (!item->movie && !item->folder && item->series.empty()))return;
        vector<TitlePtr> choices{item};
        std::set<string> seen{pickRef(item)};
        auto consider=[&](const Row& row){
            const auto& other=row.item;
            if(choices.size()<32 && other && comparable(*item,*other) && seen.insert(pickRef(other)).second)
                choices.push_back(other);
        };
        for(auto it=history.rbegin();it!=history.rend();++it){
            if(it->browse)for(const auto& r:it->browse->original)consider(r);
            else for(const auto& r:it->rows)consider(r);
        }
        if(dashboard)for(const auto& band:dashboard->bands)
            for(const auto& card:band.second.cards)consider(card.row);
        if(choices.size()<2)return;
        add("Compare sources","Matching titles in loaded libraries",std::to_string(choices.size()),[this,choices]{
            show("Compare sources","Check the edition before choosing. Each source keeps its own progress.");
            for(size_t i=0;i<choices.size();++i){
                const auto& media=choices[i];
                string caption=media->title+"   "+media->facts;
                if(media->duration>0)caption+="   "+playbackClock(media->duration);
                string state=i==0?"Current":media->played?"Watched":"";
                if(media->resume>0 && (media->duration<=0 || media->resume<media->duration))
                    state="Resume "+playbackClock(media->resume);
                string label=media->name;
                if(std::count_if(choices.begin(),choices.end(),[&](const TitlePtr& v){return v->name==media->name;})>1)
                    label+="   #"+std::to_string(i+1);
                add(label,caption,state,[this,i,media]{
                    back();
                    if(i>0){back();titleScreen(media);}
                },{},media);
            }
        });
    }
    void titleScreen(const TitlePtr& item){
        if(!savedArt.count(pickRef(item)))rememberArt(item,item->art);
        auto *src=evo_provider_find(item->provider.c_str());
        show(item->title,item->name);
        page.title=item->title;
        // Keep only the two nearest backdrops in a chain of related titles.
        int retained=0;
        for(auto it=history.rbegin();it!=history.rend();++it)if(it->details && ++retained>1){
            vector<uint32_t>().swap(it->details->pixels);
            it->details->width=it->details->height=0;
            it->details->logo.reset();
        }
        auto view=std::make_shared<plztv::Details>();
        page.details=view;
        view->title=item->title;view->facts=item->facts;view->watched=item->played;
        view->summary=lines(item->summary,false,74);
        bool resumable=!item->folder && !item->live && item->resume>0 &&
                       (item->duration<=0 || item->resume<item->duration);
        if(resumable && item->duration>0)
            view->progress=std::min(1.f,float(item->resume)/item->duration);
        artwork(item->art,view,{},item->provider=="plex");
        if(appearance.logos && !item->logo.empty()){
            view->logo=std::make_shared<plztv::Poster>();
            artwork(item->logo,view->logo,{},item->provider=="plex",{},4000000,768);
        }
        if(item->folder){
            add("Browse episodes",item->name,"",[this,item]{singleCatalog(item->title,item->provider,"",item->id,0);});
            watchlistAction(item);
            autoAction(item->provider,item->id,item->title);
        }else{
            string ref="evo://"+item->provider+"/"+item->id;
            auto launch=[this,ref,item](double start){
                parentalAuthorize(item->video,item->rating,[this,ref,item,start]{
                    if(!ProviderHostScreen::launchRecent(ref.c_str(),item->title.c_str(),start))
                        page.hint="Unable to play this item. Reconnect the source.";
                },ref);
            };
            if(resumable){
                string caption="Continue from "+playbackClock(item->resume);
                if(item->duration>0)caption+="  ·  "+playbackClock(item->duration-item->resume)+" remaining";
                add("Resume",caption,"",[launch,item]{launch(item->resume);});
            }
            add("Play",item->live?"Tune in live":"Start at the beginning","",[launch]{launch(0);});
            if(item->video && !item->live && (item->provider=="plex" || item->provider=="emby" || item->provider=="jellyfin"))
                add("Choose version","Show available editions before playback","",[this,ref,item,resumable]{
                    parentalAuthorize(true,item->rating,[this,ref,item,resumable]{
                        if(!ProviderHostScreen::launchRecent(ref.c_str(),item->title.c_str(),resumable?item->resume:0,true))
                            page.hint="Unable to open versions.";
                    },ref);
                });
            watchlistAction(item);
            add("Add to Multiview","Watch alongside another source","",[this,ref,item]{
                parentalAuthorize(item->video,item->rating,[this,ref,item]{
                    if(pin(ref,item->title,item))paneMenu();
                    else page.hint="Already selected or all four panes are in use.";
                },ref);
            });
        }
        if(!item->folder && !item->live && canDownload(*item))
            add("Download","Save the original file on this console","",[this,item]{downloadTitle(item);});
        videoOutput(item);
        sourceChoices(item);
        if(item->season>=0 && !item->series.empty() && !history.empty() && history.back().browse){
            auto episodes=episodeGroups(*history.back().browse);
            if(!episodes.empty())add("Seasons and episodes",item->series,seasonName(item->season),
                [this,episodes,item]{seasonBrowser(episodes,item);});
        }
        musicActions(item);
        serverPlaylistAction(item);
        partyAction(item);
        pickAction(item);
        if(src && src->item_action && !item->live){
            for(bool watched:{false,true})if(watched || item->provider!="plex")
                add(flagTitle(*item,watched),"Update on "+item->name,"",[this,item,watched]{toggleTitle(item,watched);});
        }
        if(src && src->panel){
            add("Details and cast","Ratings, genres and credits","",[this,item]{titleInfo(item);});
            if(src->list_catalog && (item->id.find("i:")==0 || item->id.find("ser:")==0 || item->provider=="plex"))
                add("More like this","Browse related titles","",[this,item]{
                    singleCatalog("More like "+item->title,item->provider,"","sim:"+item->id,0);
                });
        }
        if(view->summary.size()>5)add("Full synopsis","Read the complete description","",[this,item]{
            show("Synopsis",item->title);
            for(auto &line:lines(item->summary,false,86))add(line,"","",[]{});
        });
    }
