// SPDX-License-Identifier: GPL-3.0-or-later
// Hub members. The foreground and the serial download queue each own their
// request generation. A late fetch cannot write into a cancelled transfer.
    struct Rule {
        string provider,id,title,identity;
        int count=3;
        bool enabled=true,unwatched=true;
        string key()const{return provider+"/"+id;}
    };
    struct AutoQueue {
        vector<Rule> rules;
        struct Target {string id;int page=0;TitlePtr item;Episode episode;};
        std::deque<Target> pending;
        std::set<string> visited;
        size_t next=0;
        int remaining=0,saved=0,existing=0,errors=0,pages=0;
        bool active=false,waiting=false,paused=false;
        // Rules are immutable during a run. Editing the rules cancels the
        // run and retires both sets before changing the vector.
        std::set<size_t> failedRules,retryRules;
        bool includes(size_t i)const{
            return i<rules.size() && rules[i].enabled && (retryRules.empty() || retryRules.count(i));
        }
        void failure(){
            ++errors;
            if(next && next<=rules.size())failedRules.insert(next-1);
        }
        HomeClock::time_point due{};
        string note,activeName;
        TitlePtr activeItem{};
        unsigned serial=0;
    } downloads;
    struct MusicDownloadBatch {
        vector<TitlePtr> items;
        size_t next=0;
        int saved=0,alreadyPresent=0,failed=0;
        bool active=false,waiting=false;
        string owner,note;
        TitlePtr current{};
    } musicDownloads;
    std::unique_ptr<Hub> downloader;
    std::function<bool()> transferAllowed;
    enum class Delivery {Failed,Catalog,Saved,Present};
    Delivery delivered=Delivery::Failed;
    static string plexScope(const string& id){
        if(id.rfind("plz:resume:srv:",0)==0)return safeId(id.substr(15));
        auto p=id.find(":@");
        if(p==string::npos || (id.substr(0,p)!="show" && id.substr(0,p)!="season" &&
            id.substr(0,p)!="video" && id.substr(0,p)!="track" && id.substr(0,p)!="folder" && id.substr(0,p)!="lib"))return {};
        auto end=id.find(':',p+2);
        if(end==string::npos || !decimalId(id.substr(end+1)))return {};
        return safeId(id.substr(p+2,end-p-2));
    }
    static bool ruleFolder(const string& provider,const string& id){
        if(id.empty() || id.size()>255)return false;
        if(provider=="plex")return id.rfind("video:",0)!=0 && id.rfind("track:",0)!=0 && !plexScope(id).empty();
        if(provider!="jellyfin" && provider!="emby")return false;
        if(id=="v:resume")return true;
        if(id.rfind("ser:",0)==0 || id.rfind("fol:",0)==0)return !safeId(id.substr(4)).empty();
        auto sep=id.find(':',4);
        return (id.rfind("sea:",0)==0 || id.rfind("lib:",0)==0) && sep!=string::npos &&
            !safeId(id.substr(4,sep-4)).empty() && !safeId(id.substr(sep+1)).empty();
    }
    bool subscribed(const string& url)const{
        return std::find(feeds.begin(),feeds.end(),url)!=feeds.end();
    }
    string ruleIdentity(const Rule& r)const{
        if(r.provider=="rss")return subscribed(r.id)?"subscription":"";
        string base,auth,user;
        if(!ruleFolder(r.provider,r.id) || !albumAuth(r.provider=="plex"?"plex:"+plexScope(r.id):r.provider,base,auth,user))return {};
        // Bind to the selected server and account. Plex exposes only the
        // server credential. A replacement credential requires re-enabling.
        string principal=r.provider=="plex"?plexScope(r.id)+"\n"+auth:base+"\n"+user;
        unsigned char digest[32];
        if(!SHA256(reinterpret_cast<const unsigned char*>(principal.data()),principal.size(),digest))return {};
        string result;
        for(auto b:digest){result+="0123456789abcdef"[b>>4];result+="0123456789abcdef"[b&15];}
        return result;
    }
    void writeRules(cJSON *j){
        auto a=cJSON_CreateArray();
        cJSON_AddItemToObject(j,"automaticDownloads",a);
        for(auto &r:downloads.rules){
            auto o=cJSON_CreateObject();cJSON_AddItemToArray(a,o);
            cJSON_AddStringToObject(o,"provider",r.provider.c_str());
            cJSON_AddStringToObject(o,"folder",r.id.c_str());
            cJSON_AddStringToObject(o,"title",r.title.c_str());
            cJSON_AddStringToObject(o,"identity",r.identity.c_str());
            cJSON_AddNumberToObject(o,"count",r.count);
            cJSON_AddItemToObject(o,"enabled",cJSON_CreateBool(r.enabled));
            cJSON_AddItemToObject(o,"unwatched",cJSON_CreateBool(r.unwatched));
        }
    }
    void readRules(cJSON *j){
        auto a=prop(j,"automaticDownloads");
        if(!cJSON_IsArray(a))return;
        std::set<string> seen;
        for(auto o=a->child;o && downloads.rules.size()<32;o=o->next){
            Rule r{str(o,"provider"),str(o,"folder"),str(o,"title"),str(o,"identity")};
            auto n=prop(o,"count");
            if(!cJSON_IsNumber(n) || n->valueint<1 || n->valueint>100 || r.title.empty() ||
               r.title.size()>512 || r.identity.empty() || r.identity.size()>64 ||
               !(r.provider=="rss"?subscribed(r.id):ruleFolder(r.provider,r.id)) || !seen.insert(r.key()).second)continue;
            r.count=n->valueint;r.enabled=cJSON_IsTrue(prop(o,"enabled"));
            r.unwatched=!cJSON_IsFalse(prop(o,"unwatched"));
            downloads.rules.push_back(r);
        }
        downloads.due=HomeClock::now()+std::chrono::seconds(30);
    }
    void cancelDownloads(){
        if(downloads.active && downloader){++downloader->generation;downloader->busy=false;downloader->transferAllowed={};}
        auto &d=downloads;
        d.pending.clear();d.visited.clear();d.waiting=d.active=d.paused=false;
        d.failedRules.clear();d.retryRules.clear();d.activeItem.reset();++d.serial;
        d.due=HomeClock::now()+std::chrono::hours(1);
        d.note="Stopped. Saved files are unchanged.";
    }
    void startDownloads(bool retry=false){
        if(retry && downloads.failedRules.empty())return;
        if(downloads.active || downloads.rules.empty() || musicDownloads.active)return;
        if(!downloader)downloader=std::make_unique<Hub>();
        downloader->downloadOwner=profileStore.activeId();
        downloader->visible=true;
        downloader->transferAllowed=[this]{
            auto &d=downloads;
            return d.active && d.next && d.next<=d.rules.size() &&
                ruleIdentity(d.rules[d.next-1])==d.rules[d.next-1].identity;
        };
        auto &d=downloads;
        d.retryRules.clear();
        if(retry)d.retryRules.swap(d.failedRules);
        d.failedRules.clear();d.paused=false;++d.serial;
        d.active=true;d.next=0;d.remaining=d.saved=d.existing=d.errors=0;
        d.note.clear();
    }
    void scanDirectory(const Rule& r,const AutoQueue::Target& t){
        auto &worker=*downloader;
        unsigned version=++worker.generation;
        if(r.provider=="rss"){
            worker.fetch(r.id,"","",[this](const string& xml){
                auto &d=downloads;downloader->delivered=Delivery::Catalog;
                for(auto &e:episodes(xml)){
                    if(canSaveEpisode(e) && d.visited.insert(e.url).second)d.pending.push_back({"",0,nullptr,e});
                    if(int(d.pending.size())>=d.remaining)break;
                }
                if(d.pending.empty())d.failure();
            },false);
            return;
        }
        auto src=evo_provider_find(r.provider.c_str());
        if(!src || !src->list_catalog)return;
        struct Pending {Hub *owner;unsigned version;string folder;int page;};
        auto req=new Pending{this,version,t.id,t.page};
        worker.busy=true;
        auto done=[](int ok,const evo_provider_item_t *items,int count,int more,void *arg){
            std::unique_ptr<Pending> req(static_cast<Pending*>(arg));
            auto &h=*req->owner;auto &d=h.downloads;auto &worker=*h.downloader;
            if(worker.generation!=req->version)return;
            worker.busy=false;
            if(!ok || count<0 || (count && !items))return;
            worker.delivered=Delivery::Catalog;
            const auto &rule=d.rules[d.next-1];
            // Prepend in reverse so the next season cannot overtake a page
            // of episodes from the current season.
            if(more && count)d.pending.push_front({req->folder,req->page+1,{},{}});
            vector<AutoQueue::Target> batch;
            for(int i=0;i<count;++i){
                const auto &v=items[i];string id=v.id;
                if(id.empty() || !*v.title || v.is_live || d.visited.count(id))continue;
                if(rule.provider=="plex" && plexScope(id)!=plexScope(rule.id))continue;
                if(d.visited.size()>=16384){d.failure();break;}
                TitlePtr title;
                if(v.is_folder){if(!ruleFolder(rule.provider,id))continue;}
                else{
                    if(rule.unwatched && v.played)continue;
                    title=toTitle(v,rule.provider,rule.provider);
                    if(!canDownload(*title))continue;
                }
                d.visited.insert(id);batch.push_back({id,0,title,{}});
            }
            for(auto it=batch.rbegin();it!=batch.rend();++it)d.pending.push_front(std::move(*it));
        };
        int previous=evo_provider_row_limit();evo_provider_set_row_limit(0);
        int rc=src->list_catalog(req->folder.c_str(),req->page,done,req);
        evo_provider_set_row_limit(previous);
        if(rc<0){delete req;worker.busy=false;}
    }
    void syncTick(){
        if(musicDownloads.active){
            syncMusicDownloads();
            return;
        }
        auto &d=downloads;
        if(!d.active){
            if(d.rules.empty() || HomeClock::now()<d.due)return;
            startDownloads();
        }
        auto &worker=*downloader;
        if(worker.busy || (d.paused && !d.waiting))return;
        ++d.serial;d.activeName.clear();d.activeItem.reset();worker.transferPercent=-1;
        if(d.waiting){
            d.waiting=false;
            switch(worker.delivered){
                case Delivery::Failed:d.failure();break;
                case Delivery::Saved:++d.saved;break;
                case Delivery::Present:++d.existing;break;
                case Delivery::Catalog:break;
            }
        }
        // Account for the in-flight result exactly once, then stop before
        // dequeuing another source or changing its saved position.
        if(d.paused)return;
        if(!d.remaining || d.pending.empty()){
            d.pending.clear();d.visited.clear();d.pages=0;
            while(d.next<d.rules.size() && !d.includes(d.next))++d.next;
            if(d.next==d.rules.size()){
                d.active=false;d.due=HomeClock::now()+std::chrono::hours(1);
                d.note=std::to_string(d.saved)+" saved, "+std::to_string(d.existing)+" already on disk, "+
                    std::to_string(d.errors)+" failed";
                if(d.errors)d.note+=". Check account, permissions and free space.";
                return;
            }
            auto &r=d.rules[d.next++];
            d.pending.push_back({r.id,0,{},{}});d.visited.insert(r.id);d.remaining=r.count;
        }
        const auto &r=d.rules[d.next-1];
        // Resolving a stable Plex folder also refreshes the resource list on
        // cold start. Validate the owner before any media transfer.
        bool cold=r.provider=="plex" && !d.pages && ruleIdentity(r).empty();
        if(!cold && r.identity!=ruleIdentity(r)){d.failure();d.remaining=0;return;}
        auto task=std::move(d.pending.front());d.pending.pop_front();
        worker.delivered=Delivery::Failed;d.waiting=true;
        d.activeItem=task.item;d.activeName=task.item?task.item->title:task.episode.title;
        if(task.item){--d.remaining;worker.downloadTitle(task.item);}
        else if(!task.episode.url.empty()){--d.remaining;worker.saveEpisode(task.episode);}
        else if(++d.pages<=512)scanDirectory(r,task);
        else d.remaining=0;
    }
    void syncMusicDownloads(){
        auto& batch=musicDownloads;
        if(!downloader){
            batch.active=false;batch.failed+=int(batch.items.size()-batch.next);
            batch.note=std::to_string(batch.saved)+" saved, "+std::to_string(batch.alreadyPresent)+
                " already saved, "+std::to_string(batch.failed)+" failed";
            ++downloads.serial;return;
        }
        auto& worker=*downloader;
        if(worker.busy)return;
        if(batch.owner!=profileStore.activeId()){
            ++worker.generation;worker.busy=false;worker.transferAllowed={};
            batch.active=false;batch.waiting=false;batch.current.reset();batch.items.clear();
            batch.note="Download stopped because the active profile changed.";
            ++downloads.serial;page.hint=batch.note;return;
        }
        if(batch.waiting){
            switch(worker.delivered){
                case Delivery::Saved:++batch.saved;break;
                case Delivery::Present:++batch.alreadyPresent;break;
                case Delivery::Failed:++batch.failed;break;
                case Delivery::Catalog:++batch.failed;break;
            }
            batch.waiting=false;batch.current.reset();++downloads.serial;
        }
        if(batch.next>=batch.items.size()){
            batch.active=false;worker.transferAllowed={};
            batch.note=std::to_string(batch.saved)+" saved, "+std::to_string(batch.alreadyPresent)+
                " already saved, "+std::to_string(batch.failed)+" failed";
            page.hint=batch.note;
            batch.items.clear();++downloads.serial;return;
        }
        auto item=batch.items[batch.next++];
        if(!item || !musicDownloadItemCurrent(*item)){
            ++batch.failed;++downloads.serial;return;
        }
        batch.current=item;batch.waiting=true;
        ++downloads.serial;
        worker.visible=true;worker.downloadOwner=batch.owner;worker.sonic=sonic;
        worker.delivered=Delivery::Failed;worker.transferPercent=-1;
        worker.transferAllowed=[this,owner=batch.owner]{
            const auto& current=musicDownloads.current;
            return musicDownloads.active && musicDownloads.owner==owner && profileStore.activeId()==owner &&
                current && musicDownloadItemCurrent(*current);
        };
        worker.downloadTitle(std::move(item));
    }
    void cancelMusicDownloads(){
        if(!musicDownloads.active)return;
        if(downloader){++downloader->generation;downloader->busy=false;downloader->transferAllowed={};}
        musicDownloads={};musicDownloads.note="Stopped. Completed downloads stay on this console.";
        ++downloads.serial;page.hint=musicDownloads.note;
    }
    void removeRule(const string& key){
        auto &rules=downloads.rules;
        auto it=std::find_if(rules.begin(),rules.end(),[&](auto &r){return r.key()==key;});
        if(it!=rules.end()){cancelDownloads();rules.erase(it);save();}
    }
    void saveRule(Rule r){
        auto &rules=downloads.rules;
        if(r.enabled){
            r.identity=ruleIdentity(r);
            if(r.identity.empty()){page.hint="Reconnect this server over HTTPS or subscribe to the feed first.";return;}
        }
        auto it=std::find_if(rules.begin(),rules.end(),[&](auto &v){return v.key()==r.key();});
        if(it==rules.end() && rules.size()>=32){page.hint="Remove a rule before adding another.";return;}
        cancelDownloads();
        if(it!=rules.end())*it=r;else rules.push_back(r);
        back();save();
        if(r.enabled){
            if(musicDownloads.active)downloads.due=HomeClock::now();
            else startDownloads();
        }
        if(page.route==Route::Rules)downloadRules(false);
        else page.hint=r.enabled?"Rule saved. Progress is in Downloads.":"Rule paused";
    }
    void editRule(Rule r){
        auto &rules=downloads.rules;
        auto it=std::find_if(rules.begin(),rules.end(),[&](auto &v){return v.key()==r.key();});
        bool existing=it!=rules.end();
        if(existing)r=*it;
        show(r.title,"Original files. Checks hourly while Pleazyng runs. Saved copies stay until you remove them.");
        if(existing){
            add(r.enabled?"Pause rule":"Enable rule","Keep downloaded files","",[this,r]()mutable{r.enabled=!r.enabled;saveRule(r);});
            add("Remove rule","Keep downloaded files","",[this,r]{removeRule(r.key());back();if(page.route==Route::Rules)downloadRules(false);});
        }
        for(bool only:{true,false}){
            if(r.provider=="rss" && only)continue;
            for(int count:{1,3,5,10,25,50,100}){
                string label=(r.provider=="rss"?"Latest ":only?"Next ":"First ")+std::to_string(count)+(only?" unwatched":"");
                add(label,"Save in source order",existing && r.count==count && r.unwatched==only?"Current":"",
                    [this,r,count,only]()mutable{r.enabled=true;r.count=count;r.unwatched=only;saveRule(r);});
            }
        }
    }
    void autoAction(string provider,string id,string title){
        if(provider!="rss" && !ruleFolder(provider,id))return;
        add("Automatic downloads","Save original files from "+title,"",[this,provider,id,title]{editRule({provider,id,title,{}});});
    }
    void downloadQueue(bool remember=true){
        const auto& d=downloads;
        const auto& batch=musicDownloads;
        const string summary=batch.active?
            std::to_string(batch.saved)+" saved   ·   "+std::to_string(batch.alreadyPresent)+
                " already present   ·   "+std::to_string(batch.failed)+" failed":
            std::to_string(d.saved)+" saved   ·   "+std::to_string(d.existing)+
                " already present   ·   "+std::to_string(d.errors)+" failed";
        const string note=batch.active?"Saving album tracks in source order":!batch.note.empty()?batch.note:
            d.active?summary:d.note.empty()?"No automatic transfers running.":d.note;
        show("Download queue",note,remember);
        add("Refresh queue",summary,batch.active?"Active":d.paused?"Paused":d.active?"Active":"Idle",
            [this]{downloadQueue(false);});
        if(batch.active){
            add("Stop album downloads","Keep files already saved","",[this]{cancelMusicDownloads();downloadQueue(false);});
            if(batch.current)add(batch.current->title,"Saving this original track",batch.current->provider,
                [this]{downloadQueue(false);},batch.current->art,nullptr,"Pending");
            for(size_t i=batch.next;i<batch.items.size();++i){
                const auto& item=batch.items[i];
                if(item)add(item->title,"Waiting in the album download",item->provider,
                    [this]{downloadQueue(false);},item->art,nullptr,"Pending");
            }
        }
        if(d.active){
            add("Stop remaining transfers","Keep saved copies and automatic rules","",[this]{
                cancelDownloads();downloadQueue(false);
            });
            add(d.paused?"Resume queue":"Pause queue",d.paused?"Continue with the next item":"Finish the current request, then pause","",[this]{
                auto pos=page.pos;
                if(downloads.active){downloads.paused=!downloads.paused;++downloads.serial;}
                downloadQueue(false);page.pos=std::min(pos,int(page.rows.size())-1);
            });
        }else if(!d.rules.empty() && !batch.active){
            if(!d.failedRules.empty())add("Retry failed","Recheck failed sources and keep existing copies",
                std::to_string(d.failedRules.size()),[this]{startDownloads(true);downloadQueue(false);});
            add("Run now","Check all enabled rules","",[this]{startDownloads();downloadQueue(false);});
        }
        add("Automatic downloads","Review rules for this profile","",[this]{downloadRules();});
        add("Unfinished downloads","Resume interrupted originals when the server validates the same file","",[this]{unfinishedDownloads();});
        page.transferList=true;page.listStart=int(page.rows.size());page.queueStamp=d.serial;
        auto safeName=[](const Rule& rule){
            return rule.title.find("://")!=string::npos?string("Podcast feed"):rule.title;
        };
        if(!d.active){
            for(auto i:d.failedRules)if(i<d.rules.size()){
                auto rule=d.rules[i];
                add(safeName(rule),"Review the source or choose Retry failed","Failed",
                    [this,rule]{editRule(rule);},{},nullptr,"Failed");
            }
            return;
        }
        if(d.waiting && d.next && d.next<=d.rules.size()){
            const auto& rule=d.rules[d.next-1];
            add(d.activeName.empty()?safeName(rule):d.activeName,"Checking this source",rule.provider,
                [this]{downloadQueue(false);});
            if(d.activeItem){
                page.rows.back().cover=d.activeItem->art;
                page.rows.back().plexArt=d.activeItem->provider=="plex";
            }
        }
        // Treat filenames, credentials and request URLs as private. Show
        // only the pending media titles in this snapshot of the rule.
        int remaining=d.remaining;
        for(const auto& transfer:d.pending){
            if(remaining<=0)break;
            string name=transfer.item?transfer.item->title:transfer.episode.title;
            if(name.empty())continue;
            --remaining;
            bool next=page.rows.size()==size_t(page.listStart+1);
            add(name,transfer.item?transfer.item->facts:"",next?"Next":"Waiting",[this]{downloadQueue(false);},
                transfer.item?transfer.item->art:"",nullptr,"Pending");
            page.rows.back().plexArt=transfer.item && transfer.item->provider=="plex";
        }
        for(size_t i=d.next;i<d.rules.size();++i)if(d.includes(i)){
            const auto& rule=d.rules[i];
            add(safeName(rule),rule.provider,"Waiting",[this,rule]{editRule(rule);},{},nullptr,"Rule");
        }
    }
    void downloadRules(bool remember=true){
        auto &d=downloads;
        show("Automatic downloads",d.active?"Checking subscriptions and libraries":d.note.empty()?
            "Add a rule from a series, a podcast or a library’s Sort and filter menu.":d.note,remember,Route::Rules);
        if(d.active)add("Cancel run","Stop this check. Rules remain enabled.","",[this]{cancelDownloads();downloadRules(false);});
        else if(!d.rules.empty())add("Run now","Check every enabled source","",[this]{startDownloads();downloadRules(false);});
        add("Refresh status",d.active && d.next?d.rules[d.next-1].title+"   "+downloader->loading:"Hourly while the app runs","",[this]{downloadRules(false);});
        for(auto &r:d.rules)add(r.title,r.provider+"   "+std::to_string(r.count)+(r.unwatched?" unwatched":" in source order"),
            r.enabled?"Enabled":"Paused",[this,r]{editRule(r);});
    }
