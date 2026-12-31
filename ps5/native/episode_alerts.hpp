// SPDX-License-Identifier: GPL-3.0-or-later
// Foreground Home checks. Compare recently added episodes with the server's
// Next Up queue so a newly imported back catalogue does not flood Home.
    bool episodeAlerts=false;
    unsigned alertGeneration=0;
    string alertSession;
    HomeClock::time_point alertDue{};
    void loadAlerts(){
        ++alertGeneration;
        char bytes[65]{};
        episodeAlerts=vaultReady() && pleazyng_profile_credentials_read("alerts",nullptr,nullptr,bytes,sizeof bytes)==1 &&
            std::strlen(bytes)==64;
        alertSession=episodeAlerts?bytes:"";
        alertDue={};
    }
    bool enableAlerts(bool enabled){
        if(!vaultReady())return false;
        string marker;
        if(enabled){
            unsigned char bytes[16]{};
            if(RAND_bytes(bytes,sizeof bytes)!=1)return false;
            marker=serviceScope(string(reinterpret_cast<const char*>(bytes),sizeof bytes));
            if(marker.empty() || pleazyng_profile_credentials_write("alerts",marker.data(),marker.size()))return false;
        }else if(pleazyng_profile_credentials_remove("alerts"))return false;
        alertSession=marker;
        episodeAlerts=enabled;alertDue={};++alertGeneration;
        if(dashboard)dashboard->episodeNotice.clear();
        return true;
    }
    void notificationSettings(bool remember=true){
        show("Notifications","Alerts while Home is open",remember);
        add("New episodes of shows I follow","",episodeAlerts?"On":"Off",[this]{
            if(!enableAlerts(!episodeAlerts)){page.hint="Could not update episode alerts for this profile.";return;}
            notificationSettings(false);
        });
        if(episodeAlerts)add("Check now","Check recently added episodes when you return Home","",[this]{
            alertDue={};page.hint="Episode check scheduled.";
        });
    }
    void scheduleAlerts(HomeClock::time_point now){
        if(!episodeAlerts || !dashboard || !dashboard->todo.empty() || dashboard->pending ||
           now<alertDue || needsCatalogPin() || !vaultReady())return;
        alertDue=now+std::chrono::minutes(30);
        for(const auto& source:dashboard->alertSources){
            auto& provider=source.first;
            auto& server=source.second;
            string scope=ruleIdentity({provider,provider=="plex"?"plz:resume:"+server:"v:resume",{},{}});
            if(scope.empty())continue;
            dashboard->todo.push_back({provider,scope,provider=="plex"?"plz:episodes:"+server:"plz:episodes",
                "episodes",alertGeneration});
        }
    }
    void alertResponse(const HomeQuery& q,const evo_provider_item_t* items,int count){
        if(!dashboard || !episodeAlerts || alertGeneration!=q.epoch || !vaultReady() || needsCatalogPin() ||
           count<0 || (count && !items))return;
        const bool latest=q.band=="episodes",plex=q.provider=="plex";
        auto prefix=latest?"plz:episodes:":"plz:nextup:";
        if(plex && q.parent.rfind(prefix,0)!=0)return;
        string host=plex?q.parent.substr(std::strlen(prefix)):"";
        auto scope=ruleIdentity({q.provider,plex?"plz:resume:"+host:"v:resume",{},{}});
        if(scope.empty() || scope!=q.display)return;
        if(latest){
            string snapshot=alertSession;
            for(int n=0;n<std::min(count,100);n++){
                const auto& item=items[n];
                if(!*item.plz_series || item.plz_episode1<=0 || !offlineId(q.provider,item.id) ||
                   (plex && "srv:"+plexScope(item.id)!=host))continue;
                snapshot+=serviceScope(item.plz_series).substr(0,32)+serviceScope(item.id).substr(0,32);
            }
            dashboard->todo.push_back({q.provider,scope,plex?"plz:nextup:"+host:"v:nextup",
                "alert-next",alertGeneration,std::move(snapshot)});
            return;
        }
        // A baseline contains fixed-size opaque series and episode keys. No
        // title, provider token or media address is saved in the snapshot.
        const auto& current=q.snapshot;
        const string key="episodes-"+scope.substr(0,40);
        char bytes[6465]{};
        int loaded=pleazyng_profile_credentials_read(key.c_str(),nullptr,nullptr,bytes,sizeof bytes);
        if(loaded<0 || current.size()<64 || current.size()>6464)return;
        string previous=bytes;
        if(previous==current)return;
        auto contains=[](const string& rows,const string& show,const string& episode){
            for(size_t i=64;i+64<=rows.size();i+=64)
                if(!rows.compare(i,32,show) && (episode.empty() || !rows.compare(i+32,32,episode)))return true;
            return false;
        };
        string notice;
        if(loaded==1 && previous.size()%64==0 && previous.compare(0,64,alertSession)==0){
            for(int n=0;n<std::min(count,100);++n){
                const auto& item=items[n];
                if(item.played || item.resume_pos_sec>0 || !*item.id || !Party::validText(item.plz_series,120))continue;
                const auto show=serviceScope(item.plz_series).substr(0,32),episode=serviceScope(item.id).substr(0,32);
                if(contains(current,show,episode) && contains(previous,show,"") && !contains(previous,show,episode)){
                    notice=i18n::text("New episode",appLanguage)+" · "+item.plz_series;
                    break;
                }
            }
        }
        if(!pleazyng_profile_credentials_write(key.c_str(),current.data(),current.size()) && !notice.empty())
            dashboard->episodeNotice=notice;
    }
