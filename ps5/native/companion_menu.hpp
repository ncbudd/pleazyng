// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Listening is an explicit choice for this session. Only
// the pairing material survives stopping, encrypted with the active profile.
    using Companion=CompanionHost;
    using Identity=CompanionProtocol::Identity;
    using Backend=CompanionProtocol::Backend;
    Companion companion;
    string companionAccount,companionSource,companionCode,companionServer,companionListener;
    HomeClock::time_point companionUntil{},companionCheck{};
    unsigned companionPage=0;
    bool companionShowing()const{
        return companion.enabled() && page.companionMenu && generation==companionPage &&
            !overlay && HomeClock::now()<companionUntil;
    }
    void hideCompanion(){companionUntil={};}
    void showCompanion(){
        companionPage=generation;
        companionUntil=HomeClock::now()+std::chrono::minutes(2);
    }
    void stopCompanion(){
        appleRequest={};appleShared=false;
        resetMusicPeer(true);companionServer.clear();companionListener.clear();
        hideCompanion();companion.stop();companionAccount.clear();companionSource.clear();
        OPENSSL_cleanse(companionCode.data(),companionCode.size());companionCode.clear();
    }
    struct CompanionAccount {
        string source,base,user,auth,device,binding;
    };
    CompanionAccount companionCredentials(string source)const{
        const auto profile=profileStore.activeId();
        if(profile.empty() || !pleazyng_profile_credentials_is_active(profile.c_str()))return {};
        CompanionAccount a;
        a.source=source;
        if(source=="plex"){
            char auth[1200]{},device[128]{};
            if(!pleazyng_plex_discover_auth(auth,sizeof auth,device,sizeof device))return {};
            a.auth=auth;a.device=device;
        }else{
            if(source=="direct"){
                a.user=pleazyng_direct_plex_id();
                if(a.user.empty())return {};
                source="plex:"+a.user;
            }
            string user;
            if(!albumAuth(source,a.base,a.auth,user))return {};
            if(a.source!="direct")a.user=user;
        }
        a.binding=serviceScope(profile+"\n"+source+"\n"+a.base+"\n"+a.user+"\n"+a.auth);
        return a;
    }
    static Identity companionHome(const string& data){
        auto root=CompanionProtocol::parse(data);
        auto id=cJSON_GetObjectItemCaseSensitive(root.get(),"id");
        auto users=cJSON_GetObjectItemCaseSensitive(root.get(),"users");
        Identity result;
        if(!cJSON_IsArray(users))return {};
        if(cJSON_IsNumber(id) && id->valuedouble==id->valueint && id->valueint>0)
            result.server=std::to_string(id->valueint);
        else result.server=privateJsonString(root.get(),"id");
        if(!decimalId(result.server) || result.server.front()=='0')return {};
        cJSON *user;
        cJSON_ArrayForEach(user,users){
            auto uuid=privateJsonString(user,"uuid");
            if(uuid.empty())continue;
            result.members.insert(uuid);
            auto admin=cJSON_GetObjectItemCaseSensitive(user,"admin");
            if(cJSON_IsTrue(admin) || (cJSON_IsNumber(admin) && admin->valueint==1) ||
               privateJsonString(user,"admin")=="1" || privateJsonString(user,"admin")=="true"){
                if(!result.user.empty())return {};
                result.user=uuid;
            }
        }
        if(result.user.empty())return {};
        return result;
    }
    void enableCompanion(const CompanionAccount& a,const Identity& identity,const string& listener={}){
        if(!page.companionMenu || a.binding.empty() || companionCredentials(a.source).binding!=a.binding ||
           identity.server.empty()){
            page.hint="Could not verify the selected account. Reconnect and try again.";return;
        }
        // A different server, user or Plex Home roster invalidates old capabilities.
        string scope=a.source+"\n"+identity.server+"\n"+identity.user;
        for(const auto& id:identity.members)scope+="\n"+id;
        if(!listener.empty())scope+="\nlistener:"+listener;
        scope=serviceScope(scope);
        char saved[130]{};
        int found=pleazyng_profile_credentials_read("companion",nullptr,nullptr,saved,sizeof saved);
        string record=saved;
        OPENSSL_cleanse(saved,sizeof saved);
        if(scope.empty() || found<0 || (found && (record.size()!=128 ||
           !CompanionProtocol::validHex(record.substr(64,32)) || !CompanionProtocol::validHex(record.substr(96))))){
            page.hint="Cannot read the pairing. Forget the saved remote and try again.";return;
        }
        bool fresh=!found || record.substr(0,64)!=scope;
        string installation=found?record.substr(64,32):CompanionProtocol::randomId();
        string code=fresh?CompanionProtocol::randomId():record.substr(96);
        char ip[40]{};
        evo_keyboard_local_ip(ip,sizeof ip);
        if(!companion.start(ip,identity,code,installation,listener)){
            page.hint="Cannot start the receiver. Check the console’s private LAN address.";return;
        }
        record=scope+installation+code;
        if(fresh && pleazyng_profile_credentials_write("companion",record.data(),record.size())){
            stopCompanion();page.hint="Could not save the pairing on this profile.";return;
        }
        resetMusicPeer(true);companionServer=identity.server;companionListener=listener;
        companionAccount=a.binding;companionSource=a.source;companionCode=code;
        companionSettings(false);
        if(fresh)showCompanion();
    }
    void startCompanion(string source){
        auto a=companionCredentials(source);
        if(a.binding.empty()){page.hint="Link this account in Connectors first.";return;}
        if(source=="direct"){enableCompanion(a,{Backend::DirectPlex,a.user,"",{}});return;}
        const bool plex=source=="plex";
        vector<string> headers;
        if(plex)headers={a.device,"X-Plex-Product: Pleazyng"};
        request("GET",plex?"https://clients.plex.tv/api/v2/home/users":a.base+"/System/Info/Public","",a.auth,
            [this,a,plex](const string& body){
                if(plex){
                    auto home=companionHome(body);
                    if(home.server.empty() || companionCredentials("plex").binding!=a.binding){
                        page.hint="Could not verify this Plex Home.";return;
                    }
                    // The administrator signs the Home identity. The account token
                    // determines whose personal log the PS5 can actually share.
                    request("GET","https://plex.tv/api/v2/user","",a.auth,[this,a,home](const string& raw){
                        auto user=CompanionProtocol::parse(raw);
                        string uuid=privateJsonString(user.get(),"uuid");
                        if(!home.members.count(uuid) || safeId(uuid).empty() || cJSON_IsTrue(prop(user.get(),"guest")))
                            uuid.clear();
                        enableCompanion(a,home,uuid);
                    },true,256<<10,a.device,false,{"Accept: application/json","X-Plex-Product: Pleazyng"},
                        [this,a,home](int){enableCompanion(a,home);});
                    return;
                }
                auto info=CompanionProtocol::parse(body);
                enableCompanion(a,{Backend::MediaBrowser,privateJsonString(info.get(),"Id"),a.user,{}});
            },true,256<<10,"Accept: application/json",false,headers);
    }
    string companionStatus()const{
        if(!companion.enabled())return "Choose an account shared with your phone. A new account replaces the saved pairing.";
        return string(companion.connected()?"Connected":"Waiting for a controller")+"   ·   "+companion.address()+
            (companion.broadcasting()?"":"   ·   Manual connection");
    }
    void companionSettings(bool remember=true){
        show("Companion remote",companionStatus(),remember);page.companionMenu=true;
        if(companion.enabled()){
            add("Show pairing code","Use the same account on your phone","",[this]{showCompanion();});
            add("Stop receiving","Keep the pairing for next time","",[this]{stopCompanion();companionSettings(false);});
        }else{
            if(*pleazyng_direct_plex_id())add("Direct Plex","Use this server","",[this]{startCompanion("direct");});
            else add("Plex Home","Use your home and its members","",[this]{startCompanion("plex");});
            add("Jellyfin","Use this server and user","",[this]{startCompanion("jellyfin");});
            add("Emby","Use this server and user","",[this]{startCompanion("emby");});
        }
        if(pleazyng_profile_credentials_has(profileStore.activeId().c_str(),"companion")!=0)
            add("Forget paired devices","Disconnect and require a new code","",[this]{
                stopCompanion();
                bool failed=pleazyng_profile_credentials_remove("companion")!=0;
                companionSettings(false);
                if(failed)page.hint="Could not remove the saved pairing.";
            });
    }
    Companion::Event companionTick(){
        if(!companion.enabled())return {};
        const bool connected=companion.connected(),broadcast=companion.broadcasting();
        auto event=companion.pump();
        const auto now=HomeClock::now();
        if(now>=companionCheck || event.action!=Companion::None || connected!=companion.connected()){
            companionCheck=now+std::chrono::seconds(1);
            if(companionCredentials(companionSource).binding!=companionAccount){
                stopCompanion();
                if(page.companionMenu)companionSettings(false);
                return {};
            }
        }
        if(connected!=companion.connected() || broadcast!=companion.broadcasting()){
            if(connected!=companion.connected()){resetMusicPeer(false);appleShared=false;appleRequest={};}
            if(companion.connected())hideCompanion();
            if(page.companionMenu)page.hint=companionStatus();
        }
        if(appleRequest.id && now>appleRequest.until){
            if(appleRequest.page==generation)page.hint="No response from the iPhone";
            appleRequest={};
        }
        if(event.action==Companion::AppleMusic){appleEvent(event.payload);return {};}
        if(event.action==Companion::MusicGroup || event.action==Companion::MusicConnect || event.action==Companion::MusicHistory)return event;
        if(companionBlocked() || (page.companionMenu && event.action!=Companion::Back))return {};
        return event;
    }
    bool companionBlocked()const{
        return busy || sensitive || shelfPair.active() || submit || !entryPin.id.empty() || page.route==Route::StartupPicker || evo_keyboard_is_open() ||
           pairing.provider || !privatePairCode.empty() || game.live() || hdmiControl.running() ||
           pleazyng_dv_bars_active() || companionShowing();
    }
    static uint32_t companionButton(Companion::Action action){
        switch(action){
        case Companion::Up:return PadButtons::Up;
        case Companion::Down:return PadButtons::Down;
        case Companion::Left:return PadButtons::Left;
        case Companion::Right:return PadButtons::Right;
        case Companion::Select:return PadButtons::Cross;
        case Companion::Back:return PadButtons::Circle;
        case Companion::Context:return PadButtons::Options;
        default:return 0;
        }
    }
    void companionNavigate(const Companion::Event& event){
        if(!visible || reading || mosaic.active || toolsOpen || pcMenu || destinations.rows.empty())return;
        int count=int(destinations.rows.size()),index=-1;
        switch(event.action){
        case Companion::NextTab:index=(section+1)%count;break;
        case Companion::PreviousTab:index=(section+count-1)%count;break;
        case Companion::Home:
        case Companion::Discover:index=tabIndex("discover");break;
        case Companion::Libraries:index=tabIndex("libraries");break;
        case Companion::SearchTab:
        case Companion::Search:index=tabIndex("search");break;
        case Companion::Downloads:index=tabIndex("downloads");break;
        case Companion::Settings:index=tabIndex("settings");break;
        default:return;
        }
        if(index<0 || index>=count)return;
        selectDestination(index,true);
        if(event.action==Companion::Search && page.route==Route::Search){
            auto msg=CompanionProtocol::parse(event.payload);
            auto query=privateJsonString(cJSON_GetObjectItemCaseSensitive(msg.get(),"d"),"query");
            if(!query.empty() && query.size()<=240 && CompanionProtocol::printable(query))
                submitSearch(query,true);
        }
    }
    int beforeMute=100;
    void companionVolume(const Companion::Event& event){
        int level=pleazyng_volume();
        switch(event.action){
        case Companion::Louder:level=std::min(100,level+5);break;
        case Companion::Quieter:level=std::max(0,level-5);break;
        case Companion::Mute:
            if(level){beforeMute=level;level=0;}
            else level=beforeMute;
            break;
        case Companion::Volume:{
            auto msg=CompanionProtocol::parse(event.payload);
            auto data=cJSON_GetObjectItemCaseSensitive(msg.get(),"d");
            auto value=cJSON_GetObjectItemCaseSensitive(data,"volume");
            if(!cJSON_IsNumber(value) || value->valuedouble!=value->valueint ||
               value->valueint<0 || value->valueint>100)return;
            level=value->valueint;break;
        }
        default:return;
        }
        pleazyng_set_volume(level);
    }
    template<class Player> bool companionTransport(Player *p,Companion::Action action){
        if(!p || !p->isActive())return false;
        if(action==Companion::Play || action==Companion::Pause || action==Companion::Toggle){
            if(action==Companion::Toggle || (action==Companion::Play)==p->isPaused())p->togglePause();
            return false;
        }
        if(action==Companion::Stop){
            detachQueue();p->stopPlayback();return true;
        }
        if(p->isLiveSource() || p->isScrubbing())return false;
        if(!party.bound && (action==Companion::Next || action==Companion::Previous)){
            if(music.bound && !music.queue.empty()){
                if(action==Companion::Next){
                    if(music.index+1<music.queue.size())startSong(music.index+1);
                    else if(music.repeat)startSong(0);
                }
                else if(music.index)startSong(music.index-1);
                else if(music.repeat)startSong(music.queue.size()-1);
                else p->seekTo(0);
            }else if(action==Companion::Next)p->playNextVideo();
            else p->jumpChapter(-1);
        }
        if(action==Companion::Forward || action==Companion::Rewind){
            auto length=p->getDurationSeconds(),at=p->getPositionSeconds();
            if(length>0 && at>=0 && std::isfinite(length) && std::isfinite(at)){
                double target=std::clamp(at+(action==Companion::Forward?10.:-10.),0.,length);
                if(!partyInput(p,target))p->seekTo(target);
            }
        }
        return false;
    }
