// SPDX-License-Identifier: GPL-3.0-or-later
// Companion musicHistory v1. One ordered pull at a time. Page requests
// from the phone can be served independently of a local pull.
    using ListenCursor=std::pair<int64_t,string>;
    struct ListenSync {
        string request,account;
        unsigned screen=0;
        int sequence=0,tab=0;
        ListenCursor before{};
        HomeClock::time_point timeout{},deadline{};
        Listens view;
        vector<Song> incoming;
        std::shared_ptr<MusicCheck> checking;
    } listenSync;
    static bool listenId(const string& id){
        if(id.size()!=36)return false;
        for(size_t i=0;i<id.size();++i){
            bool dash=i==8 || i==13 || i==18 || i==23;
            if(dash?id[i]!='-':!std::strchr("0123456789abcdef",id[i]))return false;
        }
        return true;
    }
    static string newListenId(){
        auto id=CompanionProtocol::randomId();
        if(id.empty())return {};
        for(auto i:{20,16,12,8})id.insert(size_t(i),"-");
        return id;
    }
    Song *activeListen(){
        if(!music.bound || music.occurrence.empty() || music.activeListen>=music.history.size())return nullptr;
        auto& song=music.history[music.activeListen];
        return song.occurrence==music.occurrence && song.ref==music.expected?&song:nullptr;
    }
    // The Flutter account scope hashes compact JSON [backend,machine,user].
    // Direct Plex lacks the necessary account ID and Plex Home can have
    // several members, so do not advertise sync for either Plex mode.
    string listenAccount()const{
        if((companionSource!="jellyfin" && companionSource!="emby") || safeId(companionServer).empty())return {};
        auto a=companionCredentials(companionSource);
        if(a.binding.empty() || a.binding!=companionAccount || safeId(a.user).empty())return {};
        Json identity(cJSON_CreateArray(),cJSON_Delete);
        for(auto& item:{companionSource,companionServer,a.user})
            cJSON_AddItemToArray(identity.get(),cJSON_CreateString(item.c_str()));
        return serviceScope(asJson(identity.get()));
    }
    static ListenCursor cursorFor(const Song& s){return {s.started,s.occurrence};}
    static bool readListenCursor(cJSON *value,ListenCursor& out){
        if(!value || cJSON_IsNull(value)){out={};return true;}
        if(!cJSON_IsArray(value) || cJSON_GetArraySize(value)!=2)return false;
        auto n=value->child,id=n->next;
        if(!cJSON_IsNumber(n) || !(n->valuedouble>=0 && n->valuedouble<=253402300799999.) ||
           double(int64_t(n->valuedouble))!=n->valuedouble || !cJSON_IsString(id) || !id->valuestring ||
           !Party::validText(id->valuestring,128))return false;
        out={int64_t(n->valuedouble),id->valuestring};return true;
    }
    static cJSON *listenCursor(const ListenCursor& cursor){
        if(cursor.second.empty())return cJSON_CreateNull();
        auto list=cJSON_CreateArray();
        cJSON_AddItemToArray(list,cJSON_CreateNumber(double(cursor.first)));
        cJSON_AddItemToArray(list,cJSON_CreateString(cursor.second.c_str()));return list;
    }
    static Json listenMessage(const string& op,const string& id,int sequence){
        Json j(cJSON_CreateObject(),cJSON_Delete);
        cJSON_AddNumberToObject(j.get(),"version",1);
        cJSON_AddStringToObject(j.get(),"op",op.c_str());
        cJSON_AddStringToObject(j.get(),"request",id.c_str());
        cJSON_AddNumberToObject(j.get(),"sequence",sequence);
        return j;
    }
    bool sendListen(cJSON *message){
        auto data=asJson(message);
        return !data.empty() && data.size()<=49152 && companion.historyReady() &&
            companion.sendJson(R"({"t":46,"d":)"+data+"}");
    }
    bool serveListens(cJSON *msg,const string& token,int sequence,const string& scope){
        ListenCursor before;
        auto accounts=prop(msg,"accounts");
        if(!MusicChannel::fields(msg,{"version","op","request","sequence","accounts","before"}) ||
           !cJSON_IsArray(accounts) || !accounts->child || cJSON_GetArraySize(accounts)>32 ||
           !readListenCursor(prop(msg,"before"),before))return false;
        bool matched=false;
        for(auto a=accounts->child;a;a=a->next){
            if(!cJSON_IsString(a) || !a->valuestring)return false;
            string key=a->valuestring;
            if(key.size()!=64 || key.find_first_not_of("0123456789abcdef")!=string::npos)return false;
            matched|=key==scope;
        }
        auto data=listenMessage("page",token,sequence);
        auto items=cJSON_CreateArray();
        cJSON_AddItemToObject(data.get(),"entries",items);
        vector<const Song*> rows;
        if(matched){
            loadMusic();
            std::map<string,string> owners;
            string provider,server,id;
            for(auto& song:music.history){
                if(song.started<=0 || !listenId(song.occurrence) ||
                   (!before.second.empty() && cursorFor(song)>=before))continue;
                if(catalogTrack(song,provider,server,id,owners))rows.push_back(&song);
            }
            std::sort(rows.begin(),rows.end(),[](const Song* a,const Song* b){return cursorFor(*a)>cursorFor(*b);});
        }
        size_t count=0;
        for(auto s:rows){
            if(count++==8)break;
            auto item=cJSON_CreateObject(),entry=cJSON_CreateObject();
            cJSON_AddItemToArray(items,entry);
            cJSON_AddStringToObject(entry,"id",s->occurrence.c_str());
            cJSON_AddStringToObject(entry,"account",scope.c_str());
            cJSON_AddItemToObject(entry,"item",item);
            cJSON_AddNumberToObject(entry,"started",double(s->started));
            cJSON_AddNumberToObject(entry,"listened",double(s->listened));
            cJSON_AddItemToObject(entry,"finished",cJSON_CreateBool(s->finished));
            cJSON_AddStringToObject(item,"kind","track");
            cJSON_AddStringToObject(item,"id",s->ref.substr(s->ref.rfind(':')+1).c_str());
            cJSON_AddStringToObject(item,"backend",companionSource.c_str());
            cJSON_AddStringToObject(item,"serverId",companionServer.c_str());
            cJSON_AddStringToObject(item,"title",s->title.c_str());
            if(s->seconds>0)cJSON_AddNumberToObject(item,"durationMs",s->seconds*1000);
            if(!s->detail.empty())cJSON_AddStringToObject(item,"parentTitle",s->detail.c_str());
        }
        cJSON_AddItemToObject(data.get(),"cursor",listenCursor(rows.size()>8?cursorFor(*rows[7]):ListenCursor{}));
        return sendListen(data.get());
    }
    bool askListens(){
        auto& sync=listenSync;
        if(sync.request.empty() || sync.account.empty() || sync.sequence>=10000)return false;
        auto data=listenMessage("request",sync.request,sync.sequence);
        auto accounts=cJSON_CreateArray();
        cJSON_AddItemToArray(accounts,cJSON_CreateString(sync.account.c_str()));
        cJSON_AddItemToObject(data.get(),"accounts",accounts);
        cJSON_AddItemToObject(data.get(),"before",listenCursor(sync.before));
        sync.timeout=HomeClock::now()+std::chrono::seconds(20);
        return sendListen(data.get());
    }
    void beginListenSync(Listens view,int tab){
        listenSync={};
        listenSync.view=view;listenSync.screen=generation;listenSync.tab=tab;
        listenSync.account=listenAccount();listenSync.request=CompanionProtocol::randomId();
        listenSync.deadline=HomeClock::now()+std::chrono::minutes(5);
        if(askListens())page.hint="Syncing listening history…";
        else{listenSync={};page.hint="Could not start history sync.";}
    }
    bool readListen(cJSON *e,Song& s,const string& scope){
        auto item=prop(e,"item");
        if(!MusicChannel::fields(e,{"id","account","started","listened","finished","item"}) ||
           !MusicChannel::fields(item,{"kind","backend","serverId","id","title","parentTitle","grandparentTitle",
                "libraryId","parentId","grandparentId","durationMs","year","index","parentIndex"}) ||
           str(e,"account")!=scope || str(item,"kind")!="track" ||
           str(item,"backend")!=companionSource || str(item,"serverId")!=companionServer ||
           !cJSON_IsBool(prop(e,"finished")))return false;
        string id=str(item,"id");
        s.started=Party::number(e,"started",int64_t(musicNow())+300000);
        s.listened=Party::number(e,"listened",2592000000LL);
        s.occurrence=str(e,"id");s.finished=cJSON_IsTrue(prop(e,"finished"));
        if(s.started<=0 || s.listened<0 || !listenId(s.occurrence) ||
           safeId(id).empty() || id.size()+2>=EVO_PROVIDER_MAX_ITEM_ID)return false;
        for(auto field:{"durationMs","year","index","parentIndex"})
            if(prop(item,field) && Party::number(item,field,604800000)<0)return false;
        for(auto field:{"title","parentTitle","grandparentTitle","libraryId","parentId","grandparentId"}){
            if(!prop(item,field))continue;
            auto label=str(item,field);
            if(!Party::validText(label,512) || label.find("://")!=string::npos)return false;
        }
        s.playedAt=s.started/1000;
        s.ref="evo://"+companionSource+"/a:"+id;s.scope=songIdentity(s.ref);
        s.title=prop(item,"title")?str(item,"title"):id;
        s.describe(str(item,"parentTitle"),Party::number(item,"durationMs",musicDay)/1000);
        return !s.scope.empty() && safeSong(s);
    }
    bool mergeListens(const vector<Song>& incoming){
        auto merged=music.history;
        std::map<string,size_t> index;
        for(size_t i=0;i<merged.size();++i)if(!merged[i].occurrence.empty())index[merged[i].occurrence]=i;
        for(auto& entry:incoming){
            auto found=index.emplace(entry.occurrence,merged.size());
            if(found.second){merged.push_back(entry);continue;}
            auto& old=merged[found.first->second];
            if(old.scope!=entry.scope || old.ref!=entry.ref || old.started!=entry.started)return false;
            old.listened=std::max(old.listened,entry.listened);old.finished|=entry.finished;
        }
        std::stable_sort(merged.begin(),merged.end(),[](const Song& a,const Song& b){
            return (a.started?a.started:a.playedAt*1000)>(b.started?b.started:b.playedAt*1000);
        });
        if(merged.size()>1500)merged.resize(1500);
        music.history.swap(merged);
        if(!saveMusic()){music.history.swap(merged);return false;}
        for(size_t i=0;i<music.history.size();++i)if(music.history[i].occurrence==music.occurrence){
            music.activeListen=i;break;
        }
        return true;
    }
    bool acceptListenPage(cJSON *data){
        auto& sync=listenSync;
        ListenCursor cursor;
        auto list=prop(data,"entries");
        if(!MusicChannel::fields(data,{"version","op","request","sequence","entries","cursor"}) ||
           !cJSON_IsArray(list) || cJSON_GetArraySize(list)>8 ||
           !readListenCursor(prop(data,"cursor"),cursor))return false;
        auto last=sync.before;
        for(auto e=list->child;e;e=e->next){
            Song s;
            if(!readListen(e,s,sync.account) || (!last.second.empty() && cursorFor(s)>=last))return false;
            last=cursorFor(s);sync.incoming.push_back(std::move(s));
        }
        if(!cursor.second.empty()){
            if((!sync.before.second.empty() && cursor>=sync.before) ||
               (!last.second.empty() && cursor>last))return false;
            if(sync.incoming.size()<1500){
                sync.before=cursor;++sync.sequence;return askListens();
            }
        }
        // Imported titles are never sufficient authority to launch a source.
        // Check the entire batch against the signed-in server before merging.
        sync.checking=std::make_shared<MusicCheck>();
        for(auto& s:sync.incoming)sync.checking->remaining[companionSource].insert(s.ref.substr(s.ref.rfind(':')+1));
        sync.timeout=sync.deadline;
        return true;
    }
    void listenPeerTick(const Companion::Event& event){
        auto& sync=listenSync;
        auto fail=[&]{
            if(sync.screen==generation && !sync.request.empty())page.hint="Could not sync listening history.";
            listenSync={};
        };
        if(!companion.historyReady() || companionBlocked() || needsCatalogPin() || party.bound){fail();return;}
        if(!sync.request.empty() && (sync.screen!=generation || HomeClock::now()>=sync.deadline ||
           HomeClock::now()>=sync.timeout)){fail();}
        if(event.action!=Companion::MusicHistory && (!sync.checking || sync.checking->waiting))return;
        auto scope=listenAccount();
        if(scope.empty()){fail();return;}
        if(!sync.request.empty() && sync.account!=scope)fail();
        if(event.action==Companion::MusicHistory){
            auto msg=CompanionProtocol::parse(event.payload);
            auto d=prop(msg.get(),"d");
            auto token=str(d,"request"),op=str(d,"op");
            int seq=int(Party::number(d,"sequence",9999));
            if(Party::number(d,"version")!=1 || !CompanionProtocol::validHex(token) || seq<0)return;
            bool bounded=event.payload.find("\\u0000")==string::npos && asJson(d).size()<=49152;
            if(op=="request"){
                if(!bounded || !serveListens(d,token,seq,scope))
                    sendListen(listenMessage("error",token,seq).get());
            }else if(!sync.checking && token==sync.request && seq==sync.sequence){
                if(!bounded || op!="page" || !acceptListenPage(d)){fail();return;}
            }
        }
        auto check=sync.checking;
        if(!check || check->waiting)return;
        if(check->failed){fail();return;}
        if(!check->remaining.empty()){
            if(!check->send())fail();
            return;
        }
        if(!mergeListens(sync.incoming)){fail();return;}
        auto view=sync.view;int tab=sync.tab;listenSync={};
        showListens(view,tab);page.hint="Listening history synced.";
    }
