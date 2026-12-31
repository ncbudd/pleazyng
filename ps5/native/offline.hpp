// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Keep the link beside each file so a queue worker never
// rewrites the foreground player's pending positions. No URLs or credentials.
    double playbackBookmark(const string& key,double value){
        if(key.empty())return -3;
        string name="pleazyng-mark-"+profileStore.activeId()+"-"+keyFor(key)+".json";
        string path=evo_data_path(name.c_str()),bytes;
        if(value==-2){
            if(!readSettingsBackupFile(path,bytes,128))return -1;
            Json mark(cJSON_Parse(bytes.c_str()),cJSON_Delete);
            auto p=prop(mark.get(),"seconds");
            return cJSON_IsNumber(p) && p->valuedouble>=0 && p->valuedouble<=31536000?p->valuedouble:-1;
        }
        if(value==-1)return !unlink(path.c_str()) || errno==ENOENT?-1:-3;
        if(!(value>=0 && value<=31536000))return -3;
        Json mark(cJSON_CreateObject(),cJSON_Delete);
        cJSON_AddNumberToObject(mark.get(),"seconds",value);
        return writeSettingsBackupFile(path,asJson(mark.get()),128)?value:-3;
    }
    string downloadOwner;
    string downloadsFolder()const{
        auto id=downloadOwner.empty()?profileStore.activeId():downloadOwner;
        return id=="default"?"Downloads":"Downloads-"+id;
    }
    string downloadsRoot()const{return evo_data_path(downloadsFolder().c_str());}
    bool visibleDownload(const string& path)const{
        if(path.find("Downloads")==string::npos)return true;
        string root=evo_data_path("Downloads");
        if(path.rfind(root+"/",0) && path.rfind(root+"-",0))return true;
        return path.rfind(downloadsRoot()+"/",0)==0;
    }
    struct OfflineCopy{
        string path,provider,id,identity;
        size_t size=0;
        long long position=0,duration=0;
        bool pending=false;
    };
    static string offlineSidecar(const string& path){
        auto split=path.rfind('/')+1;
        return path.substr(0,split)+".progress-"+keyFor(path.substr(split))+".json";
    }
    static bool offlineId(const string& provider,const string& id){
        if(id.size()>255)return false;
        if(provider=="plex")return (id.rfind("video:@",0)==0 || id.rfind("track:@",0)==0) && !plexScope(id).empty();
        return (provider=="jellyfin" || provider=="emby") && (id.rfind("i:",0)==0 || id.rfind("a:",0)==0) && !safeId(id.substr(2)).empty();
    }
    string offlineIdentity(const string& provider,const string& id)const{
        if(!offlineId(provider,id))return {};
        return ruleIdentity({provider,provider=="plex"?"plz:resume:srv:"+plexScope(id):"v:resume",{},{}});
    }
    bool offlineFile(const string& path,struct stat& st)const{
        string prefix=downloadsRoot()+"/";
        if(path.rfind(prefix,0)!=0 || path.size()<=prefix.size() || path[prefix.size()]=='.' ||
           path.find('/',prefix.size())!=string::npos)return false;
        return !lstat(path.c_str(),&st) && S_ISREG(st.st_mode) && st.st_size>0;
    }
    bool storeOffline(const OfflineCopy& c)const{
        struct stat st{};
        if(!offlineFile(c.path,st) || c.size!=size_t(st.st_size) || !offlineId(c.provider,c.id) || c.identity.size()!=64)return false;
        Json root(cJSON_CreateObject(),cJSON_Delete);
        cJSON_AddStringToObject(root.get(),"file",c.path.substr(c.path.rfind('/')+1).c_str());
        cJSON_AddStringToObject(root.get(),"provider",c.provider.c_str());
        cJSON_AddStringToObject(root.get(),"item",c.id.c_str());
        cJSON_AddStringToObject(root.get(),"owner",c.identity.c_str());
        cJSON_AddNumberToObject(root.get(),"size",c.size);
        cJSON_AddNumberToObject(root.get(),"positionMs",c.position);
        cJSON_AddNumberToObject(root.get(),"durationMs",c.duration);
        cJSON_AddItemToObject(root.get(),"pending",cJSON_CreateBool(c.pending));
        return writeSettingsBackupFile(offlineSidecar(c.path),asJson(root.get()));
    }
    OfflineCopy loadOffline(const string& path)const{
        struct stat st{};string data;
        if(!offlineFile(path,st) || !readSettingsBackupFile(offlineSidecar(path),data))return {};
        Json j(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
        auto *o=j.get();
        auto *size=prop(o,"size"),*pos=prop(o,"positionMs"),*dur=prop(o,"durationMs");
        if(str(o,"file")!=path.substr(path.rfind('/')+1) || !cJSON_IsNumber(size) ||
           size->valuedouble!=st.st_size || !cJSON_IsNumber(pos) || !cJSON_IsNumber(dur) ||
           !(pos->valuedouble>=0 && pos->valuedouble<=dur->valuedouble && dur->valuedouble<=31536000000.))return {};
        OfflineCopy c{path,str(o,"provider"),str(o,"item"),str(o,"owner"),size_t(st.st_size)};
        if(!offlineId(c.provider,c.id) || c.identity.size()!=64 || c.identity.find_first_not_of("0123456789abcdef")!=string::npos)return {};
        c.position=static_cast<long long>(pos->valuedouble);c.duration=static_cast<long long>(dur->valuedouble);
        c.pending=cJSON_IsTrue(prop(o,"pending")) && c.duration>0;
        return c;
    }
    struct OfflinePlayback{
        string playing;
        OfflineCopy copy;
        long long written=0;
    } offline;
    void flushOffline(){
        auto &c=offline.copy;
        if(c.path.empty() || !c.duration || c.position==offline.written)return;
        c.pending=true;
        if(storeOffline(c))offline.written=c.position;
        else page.hint="Could not save offline progress. Check available space.";
    }
    template<class Player> void offlineTick(Player *player,bool starting){
        string path;
        if(!starting && player && player->isActive() && player->getSource().provider.empty())
            path=player->getCurrentFilePath();
        if(path!=offline.playing){
            flushOffline();offline={};offline.playing=path;
            if(path.empty())return;
            offline.copy=loadOffline(path);offline.written=offline.copy.position;
        }
        auto &c=offline.copy;
        if(c.path.empty())return;
        double pos=player->getPositionSeconds(),duration=player->getDurationSeconds();
        if(!(duration>0 && duration<=31536000 && pos>0 && pos<=duration+1))return;
        c.duration=static_cast<long long>(duration*1000);
        c.position=std::min(c.duration,static_cast<long long>(pos*1000));
        if(std::abs(c.position-offline.written)>=15000)flushOffline();
    }
    bool sameOffline(const OfflineCopy& c)const{
        auto now=loadOffline(c.path);
        return now.pending && now.identity==c.identity && now.id==c.id && now.provider==c.provider &&
            now.size==c.size && now.position==c.position && now.duration==c.duration;
    }
    void finishOffline(const OfflineCopy& c,bool sent){
        if(!sameOffline(c) || (sent && offlineIdentity(c.provider,c.id)!=c.identity)){
            page.hint="Progress or account changed. Refresh to review the latest position.";return;
        }
        auto next=c;next.pending=false;
        if(!storeOffline(next)){page.hint="Could not update the saved progress.";return;}
        offlineMenu(false);
        page.hint=sent?"Playback sent to "+c.provider:"Kept local playback only";
    }
    void sendOffline(const OfflineCopy& c){
        string host,auth,user;
        bool plex=c.provider=="plex";
        if(!sameOffline(c) || c.identity!=offlineIdentity(c.provider,c.id) ||
           !albumAuth(plex?"plex:"+plexScope(c.id):c.provider,host,auth,user)){
            page.hint="Reconnect the original account and refresh before syncing.";return;
        }
        auto done=[this,c](const string&){finishOffline(c,true);};
        if(plex){
            string key=c.id.substr(c.id.rfind(':')+1);
            fetch(host+"/:/timeline?ratingKey="+key+"&key=/library/metadata/"+key+
                "&state=stopped&time="+std::to_string(c.position)+"&duration="+std::to_string(c.duration),"",auth,done);
        }else{
            string body="{\"ItemId\":\""+c.id.substr(2)+"\",\"PositionTicks\":"+std::to_string(c.position*10000)+"}";
            request("POST",host+"/Sessions/Playing/Stopped",body,auth,done,true,1u<<20,"Content-Type: application/json");
        }
    }
    void offlineMenu(bool remember=true){
        flushOffline();
        show("Sync playback","Sending a position may replace newer progress on another device.",remember);
        add("Refresh","Check for unsent positions","",[this]{offlineMenu(false);});
        auto dir=opendir(downloadsRoot().c_str());
        if(!dir)return;
        vector<OfflineCopy> items;
        while(auto *entry=readdir(dir)){
            string name=entry->d_name;
            if(name.empty() || name.front()=='.' || (!audible(extension(name)) && !videoFile(extension(name))))continue;
            auto c=loadOffline(downloadsRoot()+"/"+name);
            if(c.pending)items.push_back(c);
        }
        closedir(dir);
        std::sort(items.begin(),items.end(),[](auto& a,auto& b){return a.path<b.path;});
        for(auto& c:items){
            string name=c.path.substr(c.path.rfind('/')+1);
            string detail=c.provider+" · "+std::to_string(c.position/1000)+" of "+std::to_string(c.duration/1000)+" seconds";
            add(name,detail,"Pending",[this,c,name,detail]{
                show(name,detail);
                add("Send playback","May replace progress from another device",c.provider,[this,c]{back();sendOffline(c);});
                add("Keep local only","Dismiss this update without changing your server","",[this,c]{back();finishOffline(c,false);});
            });
        }
        if(items.empty())page.hint="No pending playback updates";
    }
