// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. Companion Music Connect v1. Only catalog identities
// cross the link. Resolve them on this console using the active profile.
#include "music_channel.hpp"
    static constexpr int musicDay=86400000;
    static constexpr size_t musicLimit=4096;
    struct MusicOffer {
        vector<Song> songs;
        vector<size_t> order;
        size_t index=0;
        bool one=false,repeat=false;
        // Local rollback metadata. Never export playlist names to peers.
        string playlistTitle{};
    };
    struct MusicCheck : std::enable_shared_from_this<MusicCheck> {
        MusicOffer offer;
        std::map<string,std::set<string>> remaining;
        std::map<string,string> owners;
        std::set<string> sent;
        string action,id,revision,source;
        bool waiting=false,failed=false;
        HomeClock::time_point deadline;
        void verify(const string& body){
            auto doc=CompanionProtocol::parse(body);
            bool plex=source.rfind("plex:",0)==0;
            auto items=plex?prop(prop(doc.get(),"MediaContainer"),"Metadata"):prop(doc.get(),"Items");
            if(!cJSON_IsArray(items)){failed=true;return;}
            for(auto item=items->child;item;item=item->next){
                if(str(item,plex?"type":"Type")!=(plex?"track":"Audio") ||
                   !sent.erase(str(item,plex?"ratingKey":"Id"))){failed=true;return;}
            }
            failed=!sent.empty();
        }
        bool send(){
            source=remaining.begin()->first;
            string base,auth,user;
            if(!albumAuth(source,base,auth,user) || base.rfind("https://",0)!=0 ||
               base.find_first_of("?#")!=string::npos)return false;
            if(base.back()=='/')base.pop_back();
            bool plex=source.rfind("plex:",0)==0;
            string url=base+(plex?"/library/metadata/":"/Users/"+user+"/Items?IncludeItemTypes=Audio&Ids=");
            auto& ids=remaining.begin()->second;
            while(!ids.empty() && sent.size()<100 && url.size()+ids.begin()->size()+2<EVO_NET_MAX_URL){
                if(!sent.empty())url+=",";
                url+=*ids.begin();sent.insert(*ids.begin());ids.erase(ids.begin());
            }
            if(sent.empty())return false;
            if(ids.empty())remaining.erase(remaining.begin());
            const char *headers[]={"X-Pleazyng-Private: 1",auth.c_str(),"Accept: application/json"};
            using Ref=std::weak_ptr<MusicCheck>;
            auto ctx=std::make_unique<Ref>(weak_from_this());
            waiting=true;
            if(evo_net_request_async("GET",url.c_str(),nullptr,headers,3,
                [](int ok,int status,const char* data,size_t len,void* context){
                    std::unique_ptr<Ref> ref(static_cast<Ref*>(context));
                    auto check=ref->lock();
                    if(!check)return;
                    check->waiting=false;
                    if(!ok || status!=200 || !data || !len || len>4u<<20){check->failed=true;return;}
                    check->verify(string(data,len));
                },ctx.get()))return false;
            ctx.release();return true;
        }
    };
    std::shared_ptr<MusicCheck> checking;
    struct Reservation {
        MusicOffer offer;
        string ticket,revision;
        HomeClock::time_point until{};
    } readyMusic;
    struct Frozen {
        string ticket,revision;
        bool playing=false;
        int position=0;
    } frozen;
    struct StartingMusic {
        MusicOffer offer;
        string ticket,id,revision;
        int position=0;
        bool playing=false;
        unsigned serial=0;
        HomeClock::time_point until{};
        bool adjusted=false,groupStart=false;
    } startingMusic;
    // A reconnect loses incomplete frames, not a commit already dispatched
    // to the player. A profile or pairing change revokes everything.
    std::deque<std::pair<string,int>> musicReceipts;
    void resetMusicPeer(bool revoke){
        channel={};checking.reset();listenSync={};
        startingMusic.id.clear();
        if(!group.id.empty())group.revoked=true;
        if(revoke){
            readyMusic={};if(!startingMusic.groupStart)startingMusic={};frozen={};musicReceipts.clear();
        }
    }
    string musicSource(const string& provider,const string& server)const{
        if(server.size()>160 || safeId(server).empty())return {};
        if(provider=="plex"){
            if(companionSource=="plex" || (companionSource=="direct" && server==companionServer))
                return "plex:"+server;
        }else if((provider=="jellyfin" || provider=="emby") && companionSource==provider &&
                 server==companionServer)return provider;
        return {};
    }
    bool catalogTrack(const Song& song,string& provider,string& server,string& key,
                      std::map<string,string>& owners){
        string id;
        if(!safeSong(song) || !splitSource(song.ref,provider,id))return false;
        server=provider=="plex"?plexScope(id):companionServer;
        auto source=musicSource(provider,server);
        key=id.substr(id.rfind(':')+1);
        if(source.empty() || key.empty() || key.size()>160)return false;
        auto& owner=owners[source];
        if(owner.empty())owner=songIdentity(song.ref);
        return !owner.empty() && owner==song.scope;
    }
    bool validOffer(const MusicOffer& offer){
        std::map<string,string> owners;
        string provider,server,key;
        for(auto& song:offer.songs)if(!catalogTrack(song,provider,server,key,owners))return false;
        return offer.index<offer.songs.size();
    }
    bool decodeMusic(cJSON *o,MusicCheck& check){
        using Wire=MusicChannel;
        if(!Wire::fields(o,{"version","items","order","shuffled","cursor","position","playing","repeat","context"}) ||
           Party::number(o,"version")!=1 || Party::number(o,"position",musicDay)<0 ||
           !cJSON_IsBool(prop(o,"playing")) || !cJSON_IsBool(prop(o,"shuffled")))return false;
        auto context=prop(o,"context");
        if(context){
            auto kind=str(context,"kind");
            if(!Wire::fields(context,{"title","kind"}) || !Party::validText(str(context,"title"),160) ||
               (kind!="album" && kind!="artist" && kind!="playlist" && kind!="mix" && kind!="tracks"))return false;
        }
        auto& plan=check.offer;
        auto mode=str(o,"repeat");
        plan.repeat=mode=="all";plan.one=mode=="one";
        if(!plan.repeat && !plan.one && mode!="off")return false;
        auto a=prop(o,"items"),order=prop(o,"order");
        if(!cJSON_IsArray(a) || !cJSON_IsArray(order))return false;
        size_t count=size_t(cJSON_GetArraySize(a));
        plan.index=size_t(Party::number(o,"cursor",musicLimit-1));
        if(!count || count>musicLimit || plan.index>=count || size_t(cJSON_GetArraySize(order))!=count)return false;
        vector<Song> canonical;
        canonical.reserve(count);
        for(auto p=a->child;p;p=p->next){
            if(!Wire::fields(p,{"id","server","backend","title","album","albumId","library","duration"}))return false;
            auto server=str(p,"server"),provider=str(p,"backend"),id=str(p,"id");
            auto source=musicSource(provider,server);
            bool plex=provider=="plex";
            if(source.empty() || id.size()>160 || safeId(id).empty() || (plex && !decimalId(id)))return false;
            for(auto k:{"albumId","library","title","album"}){
                if(!prop(p,k))continue;
                string value=str(p,k);
                const bool identifier=string(k)=="library" || string(k)=="albumId";
                if(!Party::validText(value,identifier?160:256) ||
                   value.find("://")!=string::npos)return false;
            }
            auto ms=Party::number(p,"duration",musicDay);
            if(prop(p,"duration") && ms<0)return false;
            string ref="evo://"+provider+"/"+(plex?"track:@"+server+":"+id:"a:"+id);
            if(ref.size()-7-provider.size()>=EVO_PROVIDER_MAX_ITEM_ID)return false;
            auto& owner=check.owners[source];
            if(owner.empty())owner=songIdentity(ref);
            Song song{ref,prop(p,"title")?str(p,"title"):id,owner};
            song.describe(str(p,"album"),ms/1000);
            if(owner.empty() || !safeSong(song) || check.owners.size()>32)return false;
            check.remaining[source].insert(id);
            canonical.push_back(std::move(song));
        }
        vector<bool> seen(count);
        bool shuffled=cJSON_IsTrue(prop(o,"shuffled")),adding=check.action!="prepare";
        for(auto p=order->child;p;p=p->next){
            size_t i=size_t(p->valueint);
            if(!cJSON_IsNumber(p) || p->valuedouble!=p->valueint || i>=count || seen[i])return false;
            seen[i]=true;
            if(!adding){
                plan.songs.push_back(std::move(canonical[i]));
                if(shuffled)plan.order.push_back(i);
            }
        }
        if(adding)plan.songs=std::move(canonical);
        return true;
    }
    static int trackMillis(double seconds){
        return seconds>0 && seconds<=86400?int(seconds*1000):0;
    }
    static uint64_t musicNow(){
        return std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::system_clock::now().time_since_epoch()).count();
    }
    template<class Player> string musicRevision(Player *p){
        if(!p || !p->isActive())return music.expected.empty()?"idle":"";
        if(!p->isMusicMode() || p->isLiveSource() || p->isScrubbing() || !music.bound ||
           music.index>=music.queue.size() || music.queue[music.index].ref!=music.expected ||
           (!music.original.empty() && music.original.size()!=music.queue.size()))return {};
        auto& src=p->getSource();
        if("evo://"+src.provider+"/"+src.item_id!=music.expected)return {};
        std::map<string,string> owners;
        // Include occurrence identity, not the continuously advancing clock.
        string data=std::to_string(music.serial)+":"+std::to_string(music.index)+
            (music.one?"o":music.repeat?"a":"-")+(p->isPaused()?"p":"r");
        string provider,server,key;
        for(auto& song:music.queue){
            if(!catalogTrack(song,provider,server,key,owners))return {};
            data+="\n"+song.ref+" "+song.scope+" "+song.title;
        }
        for(auto index:music.original)data+=":"+std::to_string(index);
        return serviceScope(data);
    }
    static string outcome(bool ok){return ok?R"({"ok":true})":R"({"ok":false})";}
    template<class Player> string musicState(Player *p,const string& known){
        string revision=musicRevision(p);
        if(revision.empty())return outcome(false);
        bool empty=revision=="idle",playing=!empty && !p->isPaused();
        int position=empty?0:trackMillis(p->getPositionSeconds());
        Json out(cJSON_CreateObject(),cJSON_Delete);
        auto root=out.get();
        cJSON_AddItemToObject(root,"ok",cJSON_CreateBool(true));
        cJSON_AddStringToObject(root,"revision",revision.c_str());
        cJSON_AddNumberToObject(root,"volume",pleazyng_volume());
        cJSON_AddNumberToObject(root,"position",position);
        cJSON_AddItemToObject(root,"playing",cJSON_CreateBool(playing));
        if(empty){
            cJSON_AddItemToObject(root,"empty",cJSON_CreateBool(true));return asJson(root);
        }
        auto& tools=plztv::playbackTools;
        auto now=musicNow();
        cJSON_AddItemToObject(root,"sleepEnd",cJSON_CreateBool(tools.endSleep));
        if(tools.sleepAt>now && tools.sleepAt-now<=musicDay)
            cJSON_AddNumberToObject(root,"sleepMs",double(tools.sleepAt-now));
        if(known==revision)return asJson(root);
        auto queue=cJSON_CreateObject(),items=cJSON_CreateArray(),order=cJSON_CreateArray();
        cJSON_AddItemToObject(root,"queue",queue);
        cJSON_AddNumberToObject(queue,"version",1);
        cJSON_AddItemToObject(queue,"items",items);
        cJSON_AddItemToObject(queue,"order",order);
        cJSON_AddNumberToObject(queue,"cursor",double(music.index));
        cJSON_AddItemToObject(queue,"shuffled",cJSON_CreateBool(!music.original.empty()));
        cJSON_AddStringToObject(queue,"repeat",music.one?"one":music.repeat?"all":"off");
        cJSON_AddNumberToObject(queue,"position",position);
        cJSON_AddItemToObject(queue,"playing",cJSON_CreateBool(playing));
        vector<const Song*> canonical(music.queue.size());
        for(size_t i=0;i<canonical.size();++i){
            auto at=music.original.empty()?i:music.original[i];
            if(at>=canonical.size() || canonical[at])return outcome(false);
            canonical[at]=&music.queue[i];
            cJSON_AddItemToArray(order,cJSON_CreateNumber(double(at)));
        }
        for(auto s:canonical){
            string provider,id;
            if(!splitSource(s->ref,provider,id))return outcome(false);
            auto item=cJSON_CreateObject();cJSON_AddItemToArray(items,item);
            cJSON_AddStringToObject(item,"backend",provider.c_str());
            cJSON_AddStringToObject(item,"server",(provider=="plex"?plexScope(id):companionServer).c_str());
            cJSON_AddStringToObject(item,"id",id.substr(id.rfind(':')+1).c_str());
            cJSON_AddStringToObject(item,"title",s->title.c_str());
            if(!s->detail.empty())cJSON_AddStringToObject(item,"album",s->detail.c_str());
            if(s->seconds>0)cJSON_AddNumberToObject(item,"duration",s->seconds*1000);
        }
        return asJson(root);
    }
    template<class Player> string musicControlled(Player *p,const string& revision){
        return R"({"ok":true,"state":)"+musicState(p,revision)+"}";
    }
    MusicOffer currentMusic()const{
        return {music.queue,music.original,music.index,music.one,music.repeat,music.playlistTitle};
    }
    // Swap only queue state. Never roll back histories or playlists changed
    // while an async provider lookup was running.
    void exchangeMusic(MusicOffer& o){
        music.queue.swap(o.songs);music.original.swap(o.order);music.playlistTitle.swap(o.playlistTitle);
        std::swap(music.index,o.index);std::swap(music.one,o.one);std::swap(music.repeat,o.repeat);
    }
    bool persistMusic(MusicOffer& o){
        exchangeMusic(o);
        if(!saveMusic()){exchangeMusic(o);return false;}
        music.exhausted=false;return true;
    }
    static void eraseMusic(MusicOffer& o,size_t index){
        o.songs.erase(o.songs.begin()+index);
        if(!o.order.empty()){
            auto removed=o.order[index];o.order.erase(o.order.begin()+index);
            for(auto& i:o.order)if(i>removed)--i;
        }
        if(index<o.index || (o.index && o.index==o.songs.size()))--o.index;
    }
    template<class Player> void pumpCheck(Player *p,bool allowed){
        if(!checking)return;
        auto& job=*checking;
        auto now=HomeClock::now();
        bool good=allowed && !job.failed && now<job.deadline;
        if(good && job.waiting)return;
        if(good && !job.remaining.empty()){
            if(job.send())return;
            good=false;
        }
        good=good && musicRevision(p)==job.revision && validOffer(job.offer);
        string result=outcome(false);
        if(good && job.action=="prepare"){
            string ticket=CompanionProtocol::randomId();
            if(!ticket.empty()){
                readyMusic={std::move(job.offer),ticket,job.revision,now+std::chrono::seconds(45)};
                result=R"({"ok":true,"ticket":")"+ticket+R"("})";
            }
        }else if(good){
            auto o=currentMusic();
            size_t offset=job.action=="addNext"?o.index+1:o.songs.size();
            auto& added=job.offer.songs;
            if(!o.order.empty()){
                vector<size_t> tail;
                for(size_t i=0;i<added.size();++i)tail.push_back(o.songs.size()+i);
                o.order.insert(o.order.begin()+offset,tail.begin(),tail.end());
            }
            o.songs.insert(o.songs.begin()+offset,added.begin(),added.end());
            if(persistMusic(o))result=musicControlled(p,job.revision);
        }
        channel.answer(job.id,std::move(result));checking.reset();
    }
    string verifyMusic(const string& id,const string& revision,const string& action,cJSON *queue){
        auto job=std::make_shared<MusicCheck>();
        job->action=action;job->revision=revision;job->id=id;
        job->deadline=HomeClock::now()+std::chrono::seconds(13);
        if(!decodeMusic(queue,*job) || (action!="prepare" &&
            job->offer.songs.size()+music.queue.size()>musicLimit))return outcome(false);
        if(action=="prepare"){loadMusic();readyMusic={};}
        if(!job->send())return outcome(false);
        checking=std::move(job);return {};
    }
    void finishMusicStart(bool success,const string& result){
        for(auto& pair:musicReceipts)if(pair.first==startingMusic.ticket)pair.second=success?1:0;
        if(startingMusic.groupStart){
            group.opening=false;
            if(!success)group.revoked=true;
        }else channel.answer(startingMusic.id,result);
        startingMusic={};
    }
    template<class Player> void confirmMusic(Player *p,bool opening,bool onPlayer){
        auto& pending=startingMusic;
        if(pending.offer.songs.empty())return;
        if(pending.serial!=music.serial || HomeClock::now()>=pending.until || party.bound || needsCatalogPin()){
            finishMusicStart(false,outcome(false));return;
        }
        if(opening || !onPlayer || !p || !p->isActive() || p->isLiveSource() ||
           !p->isMusicMode() || p->isScrubbing())return;
        auto& o=pending.offer;
        auto& song=o.songs[o.index];
        auto& src=p->getSource();
        if("evo://"+src.provider+"/"+src.item_id!=song.ref)return;
        if(pending.groupStart && !pending.playing && !p->isPaused())p->setPaused(true);
        if(!pending.adjusted){
            if(!validOffer(o)){finishMusicStart(false,outcome(false));return;}
            pending.adjusted=true;
            // ProviderHost's resume prompt takes whole seconds and requires
            // local confirmation. Apply the requested ms on the open player.
            auto length=p->getDurationSeconds();
            if(length>0 && length<pending.position/1000.)pending.position=trackMillis(length);
            if(std::abs(trackMillis(p->getPositionSeconds())-pending.position)>100){
                p->seekTo(pending.position/1000.);return;
            }
        }
        if(std::abs(trackMillis(p->getPositionSeconds())-pending.position)>1250)return;
        if(p->isPaused()==pending.playing){
            p->setPaused(!pending.playing);
            if(p->isPaused()==pending.playing)return;
        }
        if(!validOffer(o)){finishMusicStart(false,outcome(false));return;}
        exchangeMusic(o);
        music.expected=music.queue[music.index].ref;music.exhausted=false;
        music.deadline=pending.until;musicTick(p,false);
        const bool ok=music.bound;
        if(ok && pending.groupStart)group.revision=musicRevision(p);
        finishMusicStart(ok,ok && pending.ticket.empty()?musicControlled(p,pending.revision):outcome(ok));
    }
    template<class Player> string openMusic(Player *p,MusicOffer offer,const string& id,
                                            const string& revision,int position,bool play,const string& ticket={}){
        if(!validOffer(offer))return outcome(false);
        auto& song=offer.songs[offer.index];
        const auto sleep=ticket.empty()?queueSleep():plztv::PlaybackTools::TimedSleep{};
        const bool same=p && p->isActive() && music.bound && music.expected==song.ref;
        if(!same && !ProviderHostScreen::launchRecent(song.ref.c_str(),song.title.c_str(),0))return outcome(false);
        if(!ticket.empty()){
            if(musicReceipts.size()>=32)musicReceipts.pop_front();
            musicReceipts.emplace_back(ticket,-1);
        }
        detachQueue();music.sleep=sleep;
        startingMusic={std::move(offer),ticket,id,revision,position,play,music.serial,
                       HomeClock::now()+std::chrono::seconds(13),false};
        return {};
    }
    template<class Player> string controlMusic(Player *p,const string& id,const string& revision,
                                               const string& action,cJSON *args,bool pcm,bool& stopped){
        if(!cJSON_IsObject(args))return outcome(false);
        size_t n=music.queue.size(),at=size_t(Party::number(args,"index",n-1));
        if(action=="addNext" || action=="addToEnd")return verifyMusic(id,revision,action,prop(args,"tracks"));
        if(action=="play" || action=="pause" || action=="toggle"){
            bool pause=action=="toggle"?!p->isPaused():action=="pause";
            if(p->isPaused()!=pause)p->setPaused(pause);
            if(p->isPaused()!=pause)return outcome(false);
        }else if(action=="seek"){
            int ms=int(Party::number(args,"position",musicDay));
            auto length=p->getDurationSeconds();
            if(ms<0 || !(length>0))return outcome(false);
            p->seekTo(std::min(ms/1000.,length));
        }else if(action=="volume"){
            auto v=prop(args,"volume");
            if(!pcm || !cJSON_IsNumber(v) || !(v->valuedouble>=0 && v->valuedouble<=100))return outcome(false);
            pleazyng_set_volume(int(std::round(v->valuedouble)));
        }else if(action=="sleep"){
            auto end=prop(args,"endOfTrack"),ms=prop(args,"milliseconds");
            if(!cJSON_IsBool(end))return outcome(false);
            auto& tools=plztv::playbackTools;
            if(!ms || cJSON_IsNull(ms))tools.timer(cJSON_IsTrue(end)?-1:0,0);
            else{
                auto delay=Party::number(args,"milliseconds",musicDay);
                if(delay<=0 || cJSON_IsTrue(end))return outcome(false);
                tools.timedSleep(musicNow(),uint64_t(delay));
            }
        }else if(action=="stop" || (action=="remove" && !at && n==1)){
            if(action=="remove"){
                MusicOffer clear;
                if(!persistMusic(clear))return outcome(false);
            }
            detachQueue();p->stopPlayback();stopped=true;
        }else if(action=="shuffle"){
            plztv::MusicPanel panel;
            if(!panel.act(*this,plztv::MusicPanel::ChangeShuffle))return outcome(false);
        }else{
            auto o=currentMusic();
            if(action=="repeat"){
                auto mode=str(args,"mode");
                if(mode!="one" && mode!="all" && mode!="off")return outcome(false);
                o.repeat=mode=="all";o.one=mode=="one";
            }else if(action=="jump" || action=="previous" || action=="next"){
                if(action=="previous"){
                    if(p->getPositionSeconds()>3 || (!o.index && !o.repeat)){
                        p->seekTo(0);return musicControlled(p,revision);
                    }
                    at=o.index?o.index-1:n-1;
                }
                if(action=="next")at=o.index+1<n?o.index+1:o.repeat?0:n;
                if(at>=n)return outcome(false);
                o.index=at;return openMusic(p,std::move(o),id,revision,0,true);
            }else if(action=="remove" && at<n){
                eraseMusic(o,at);
                if(at==music.index)return openMusic(p,std::move(o),id,revision,0,!p->isPaused());
            }else if(action=="clear"){
                o.songs.resize(o.index+1);
                if(!o.order.empty()){
                    o.order.resize(o.songs.size());
                    auto sorted=o.order;std::sort(sorted.begin(),sorted.end());
                    for(auto& i:o.order)i=size_t(std::lower_bound(sorted.begin(),sorted.end(),i)-sorted.begin());
                }
            }else if(action=="reorder" && at<n){
                size_t to=size_t(Party::number(args,"to",n-1));
                if(to>=n)return outcome(false);
                auto move=[at,to](auto& v){
                    auto entry=std::move(v[at]);v.erase(v.begin()+at);v.insert(v.begin()+to,std::move(entry));
                };
                move(o.songs);if(!o.order.empty())move(o.order);
                if(o.index==at)o.index=to;
                else if(at<o.index && to>=o.index)--o.index;
                else if(at>o.index && to<=o.index)++o.index;
            }else return outcome(false);
            if(!persistMusic(o))return outcome(false);
        }
        return musicControlled(p,revision);
    }
    template<class Player> string musicRequest(Player *p,const string& id,cJSON *message,
                                              bool allowed,bool pcm,bool& stopped){
        auto op=str(message,"op"),ticket=str(message,"ticket"),known=str(message,"revision");
        if(op=="commit" && CompanionProtocol::validHex(ticket)){
            for(auto& entry:musicReceipts)if(entry.first==ticket)
                return entry.second<0?R"({"pending":true})":outcome(entry.second!=0);
        }
        if(!allowed || checking || !startingMusic.offer.songs.empty() || !p)return outcome(false);
        if(op=="cancel"){
            if(readyMusic.ticket==ticket)readyMusic={};
            return outcome(true);
        }
        if(op=="state")return musicState(p,known);
        if(!group.id.empty() && !group.leader)return outcome(false);
        auto revision=musicRevision(p);
        if(revision.empty())return outcome(false);
        if(op=="prepare")return verifyMusic(id,revision,op,prop(message,"queue"));
        if(op=="commit"){
            auto ms=Party::number(message,"position",musicDay);
            auto playing=prop(message,"playing");
            if(!CompanionProtocol::validHex(ticket) || ticket!=readyMusic.ticket || ms<0 ||
               !cJSON_IsBool(playing) || revision!=readyMusic.revision || HomeClock::now()>=readyMusic.until)
                return outcome(false);
            auto offer=std::move(readyMusic.offer);readyMusic={};
            return openMusic(p,std::move(offer),id,revision,int(ms),cJSON_IsTrue(playing),ticket);
        }
        if(revision=="idle")return outcome(false);
        if(op=="resume"){
            if(ticket.empty() || ticket!=frozen.ticket || revision!=frozen.revision ||
               std::abs(trackMillis(p->getPositionSeconds())-frozen.position)>250)return outcome(false);
            bool play=frozen.playing;frozen={};
            if(play)p->setPaused(false);
            return outcome(p->isPaused()!=play);
        }
        if(revision!=known)return outcome(false);
        if(op=="freeze"){
            ticket=CompanionProtocol::randomId();
            if(ticket.empty())return outcome(false);
            bool playing=!p->isPaused();
            if(playing)p->setPaused(true);
            if(!p->isPaused())return outcome(false);
            frozen={ticket,musicRevision(p),playing,trackMillis(p->getPositionSeconds())};
            return R"({"ok":true,"ticket":")"+ticket+R"(","position":)"+std::to_string(frozen.position)+
                R"(,"playing":)"+(playing?"true":"false")+"}";
        }
        if(op!="control")return outcome(false);
        return controlMusic(p,id,revision,str(message,"action"),prop(message,"args"),pcm,stopped);
    }
    template<class Player> bool musicPeerTick(Player *p,const Companion::Event& event,bool opening,
                                              bool onPlayer,bool onHome,bool pcm){
        if(!group.id.empty() || event.action==Companion::MusicGroup)
            groupTick(p,event,opening,onPlayer,onHome);
        if(!companion.enabled())return false;
        auto now=HomeClock::now();
        if(!readyMusic.ticket.empty() && now>=readyMusic.until)readyMusic={};
        if(!channel.request.empty() && now>=channel.expires)channel.discard();
        confirmMusic(p,opening,onPlayer);
        if(!companion.connected())return false;
        if(event.action==Companion::MusicHistory || !listenSync.request.empty())listenPeerTick(event);
        bool stopped=false;
        if(checking || event.action==Companion::MusicConnect){
            bool allowed=!opening && (onPlayer || onHome) && !companionBlocked() && !needsCatalogPin() &&
                !party.bound && !reading && !mosaic.active && companionCredentials(companionSource).binding==companionAccount;
            pumpCheck(p,allowed);
            string id,data;
            if(event.action==Companion::MusicConnect && channel.receive(event.payload,id,data,now)){
                // The embedded JSON library exposes NUL-terminated values.
                // Reject hidden suffixes and pathological container counts before allocation.
                const bool bounded=data.find("\\u0000")==string::npos &&
                    std::count(data.begin(),data.end(),',')<65536 &&
                    std::count(data.begin(),data.end(),'[')<8192;
                auto message=bounded?CompanionProtocol::parse(data):Json(nullptr,cJSON_Delete);
                auto result=musicRequest(p,id,message.get(),allowed,pcm,stopped);
                if(!result.empty())channel.answer(id,std::move(result));
            }
        }
        if(!channel.reply.empty() && companion.writable() && !companion.sendJson(channel.pull()))resetMusicPeer(false);
        return stopped;
    }
