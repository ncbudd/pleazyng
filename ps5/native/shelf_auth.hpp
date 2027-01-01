// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Login sessions are screen-local and never serialized.
    struct ShelfPair {
        Shelf kind=Shelf::Count;
        string profile,client,session,display,relay,verifier;
        unsigned screen=0;
        int interval=5;
        HomeClock::time_point next{},expires{};
        std::shared_ptr<const plztv::LinkView::Qr> qr;
        bool active()const{return kind!=Shelf::Count;}
    } shelfPair;
    static constexpr const char* malBroker="https://pleazyng-api.snape.tech";
    static constexpr const char* shelfForm="Content-Type: application/x-www-form-urlencoded";
    static const char* shelfTokenUrl(Shelf k){
        switch(k){
            case Shelf::Mal:return "https://myanimelist.net/v1/oauth2/token";
            case Shelf::Simkl:return "https://api.simkl.com/oauth2/token";
            case Shelf::Mdb:return "https://api.mdblist.com/oauth/token/";
            default:return "";
        }
    }
    static string shelfClient(Shelf k){
        if(k==Shelf::Mal)return plz_mal_client;
        if(k==Shelf::Simkl)return plz_simkl_client;
        return k==Shelf::Mdb?plz_mdblist_client:"";
    }
    // The broker may supply state but must never select another redirect,
    // application, or verifier. Rebuild the query from the validated fields.
    static string malAuthorize(string url,const string& client,string& verifier){
        const string prefix="https://myanimelist.net/v1/oauth2/authorize?";
        if(url.find(prefix)!=0 || !web(url) || url.find('#')!=string::npos)return {};
        string state,redirect=string(malBroker)+"/auth/mal/callback";
        bool response=false,app=false,callback=false;
        for(size_t i=prefix.size();i<url.size();){
            auto end=url.find('&',i);
            string field=url.substr(i,end-i);
            if(field=="response_type=code" && !response)response=true;
            else if(field=="client_id="+client && !app)app=true;
            else if((field=="redirect_uri="+encode(redirect) || field=="redirect_uri="+redirect) && !callback)callback=true;
            else if(!field.find("state=") && state.empty() && shelfSecret(field.substr(6)))state=field.substr(6);
            else return {};
            if(end==string::npos)break;
            i=end+1;
        }
        if(!response || !app || !callback || state.empty())return {};
        unsigned char nonce[32];
        if(RAND_bytes(nonce,sizeof nonce)!=1)return {};
        verifier=serviceScope(string(reinterpret_cast<const char*>(nonce),sizeof nonce));
        if(verifier.size()!=64)return {};
        return prefix+"response_type=code&client_id="+client+"&redirect_uri="+encode(redirect)+
            "&state="+encode(state)+"&code_challenge="+verifier+"&code_challenge_method=plain";
    }
    void connectShelf(Shelf k){
        if(k==Shelf::AniList){
            prompt("Your AniList HTTPS relay URL",[this,k](string relay){startShelf(k,"",relay);});
        }else if(shelfClient(k).empty()){
            prompt("Public OAuth client ID",[this,k](string client){startShelf(k,client);});
        }else startShelf(k,shelfClient(k));
    }
    void startShelf(Shelf k,string client,string relay={}){
        const bool mal=k==Shelf::Mal,ani=k==Shelf::AniList;
        if(needsCatalogPin() || (!ani && (!spotifyId(client) || !*shelfTokenUrl(k)))){
            page.hint="Check the client ID.";return;
        }
        if(ani){
            while(!relay.empty() && relay.back()=='/')relay.pop_back();
            if(!web(relay) || relay.find("https://") || relay.size()>510 || relay.find_first_of("?#")!=string::npos){
                page.hint="Enter the HTTPS address of your own relay.";return;
            }
        }else if(mal)relay=malBroker;
        const bool proxy=mal || ani;
        string url=proxy?relay+(mal?"/auth/pkce/start":"/auth/start"):k==Shelf::Simkl?
            "https://api.simkl.com/oauth2/device":"https://api.mdblist.com/oauth/device-authorization/";
        string body=proxy?object({{"service",mal?"mal":"anilist"}}):
            "client_id="+client+"&scope="+encode(k==Shelf::Simkl?"media:read media:write":"write");
        auto profile=profileStore.activeId();
        request("POST",url,body,"",[this,k,client,profile,relay,proxy,mal](const string& bytes){
            if(profile!=profileStore.activeId() || needsCatalogPin())return;
            Json doc(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
            auto root=doc.get();
            ShelfPair pending;
            pending.profile=profile;pending.client=client;pending.kind=k;pending.relay=relay;
            pending.session=str(root,proxy?"session":"device_code");
            int lifetime=intField(root,"expires_in",proxy?600:k==Shelf::Mdb?1800:900);
            page.hint="Invalid sign-in response. Try again.";
            if(!shelfSecret(pending.session) || lifetime<=0 || lifetime>86400 || prop(root,"error"))return;
            string link,help;
            if(proxy){
                link=str(root,"url");
                if(mal)link=malAuthorize(link,client,pending.verifier);
                else if(link.find("https://anilist.co/api/v2/oauth/authorize?") &&
                        link.find("https://anilist.co/oauth/authorize?") && link.find(relay+"/"))return;
                if((relay+"/auth/result?session="+encode(pending.session)).size()>1900)return;
                help="Scan with your phone to approve this TV.";
            }else{
                const string site=k==Shelf::Simkl?"https://simkl.com/":"https://mdblist.com/";
                auto address=str(root,"verification_uri");
                if(address.empty() && k==Shelf::Mdb)address=site+"oauth/device/";
                if(address==site.substr(0,site.size()-1))address+='/';
                if(!web(address) || address.find(site)!=0 || address.find_first_of("?#")!=string::npos)return;
                pending.display=str(root,"user_code");
                if(!spotifyId(pending.display) || pending.display.size()>20)return;
                link=str(root,"verification_uri_complete");
                if(link.empty())link=k==Shelf::Mdb?address+"?user_code="+encode(pending.display):address;
                if(link.find(site)!=0)return;
                help="Scan or open "+address.substr(8)+" and enter this code.";
            }
            if(!web(link) || !(pending.qr=loginQr(link)))return;
            pending.interval=std::clamp(intField(root,"interval",proxy?1:5),1,300);
            const auto now=HomeClock::now();
            pending.expires=now+std::chrono::seconds(lifetime);
            pending.next=now+std::chrono::seconds(pending.interval);
            page.hint="Sign in to browse your saved titles";
            show(shelfName(k),help);
            pending.screen=generation;shelfPair=std::move(pending);
            add("Cancel","Return without connecting","",[this]{back();});
        },true,65536,proxy?"Content-Type: application/json":shelfForm,false,{"Accept: application/json","User-Agent: Pleazyng/1"});
    }
    static bool readShelfToken(Shelf k,cJSON* root,ShelfAccount& a,bool renewing){
        bool ani=k==Shelf::AniList;
        auto token=str(root,ani?"accessToken":"access_token");
        auto refresh=str(root,"refresh_token");
        if(prop(root,"error") || !validShelfAccess(k,token,a.client) ||
            (!refresh.empty() && !shelfSecret(refresh)))return false;
        if(k==Shelf::Simkl && (!renewing || prop(root,"scope")) &&
           (" "+str(root,"scope")+" ").find(" media:write ")==string::npos)return false;
        int seconds=intField(root,ani?"expiresIn":"expires_in",0);
        if(seconds<0)return false;
        a.token=token;
        if(!refresh.empty())a.refresh=refresh;
        a.expiry=seconds?std::time(nullptr)+seconds:0;
        return true;
    }
    void stopShelfPair(const string& reason){
        if(!shelfPair.active())return;
        back();page.hint=reason;
    }
    bool currentShelfPair(){
        if(!shelfPair.active())return false;
        if(generation!=shelfPair.screen || !visible){shelfPair={};return false;}
        if(profileStore.activeId()!=shelfPair.profile || needsCatalogPin() || HomeClock::now()>=shelfPair.expires){
            stopShelfPair("Code expired. Sign in again.");return false;
        }
        return true;
    }
    void finishShelf(const string& bytes){
        if(!currentShelfPair())return;
        Json doc(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
        ShelfAccount account;
        account.client=shelfPair.client;
        Shelf k=shelfPair.kind;
        if(!readShelfToken(k,doc.get(),account,false)){
            stopShelfPair("Check the service permissions and sign in again.");return;
        }
        back();shelves[size_t(k)]=std::move(account);shelfMenu(k,false);loadShelf(k);
    }
    void shelfTick(){
        if(!currentShelfPair() || busy || overlay || HomeClock::now()<shelfPair.next)return;
        auto& p=shelfPair;
        p.next=HomeClock::now()+std::chrono::seconds(p.interval);
        bool ani=p.kind==Shelf::AniList,mal=p.kind==Shelf::Mal,proxy=ani||mal;
        string url=proxy?p.relay+"/auth/result":shelfTokenUrl(p.kind);
        if(ani)url+="?session="+encode(p.session);
        string body=proxy?"":"grant_type="+encode("urn:ietf:params:oauth:grant-type:device_code")+
            "&client_id="+p.client+"&device_code="+encode(p.session);
        request(proxy?"GET":"POST",url,body,mal?"Authorization: Bearer "+p.session:"",
            [this,proxy,mal](const string& bytes){
                if(!currentShelfPair() || (proxy && bytes.empty()))return;
                if(!mal){finishShelf(bytes);return;}
                Json doc(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
                auto code=str(doc.get(),"authorizationCode");
                if(code.empty() || code.size()>4096 || prop(doc.get(),"error")){
                    stopShelfPair("Authorization declined. Sign in again.");return;
                }
                string form="client_id="+shelfPair.client+"&grant_type=authorization_code&code="+encode(code)+
                    "&redirect_uri="+encode(string(malBroker)+"/auth/mal/callback")+"&code_verifier="+shelfPair.verifier;
                request("POST",shelfTokenUrl(Shelf::Mal),form,"",[this](const string& data){finishShelf(data);},
                    true,65536,shelfForm,false,{},[this](int){stopShelfPair("Authorization failed. Sign in again.");});
            },true,65536,proxy?"":shelfForm,false,{"Accept: application/json","User-Agent: Pleazyng/1"},nullptr,nullptr,
            [this](int status,const string& bytes){
                if(!currentShelfPair())return;
                Json doc(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
                auto error=str(doc.get(),"error");
                if(status==429 || error=="slow_down")shelfPair.interval=std::min(300,shelfPair.interval+5);
                else if(status==410 || error=="expired_token"){stopShelfPair("Code expired. Sign in again.");return;}
                else if(error!="authorization_pending" && status>0 && status<500){
                    stopShelfPair("Sign-in declined. Try again.");return;
                }
                shelfPair.next=HomeClock::now()+std::chrono::seconds(shelfPair.interval);
            });
    }
    void expireShelf(Shelf k){
        auto& account=shelves[size_t(k)];
        bool failed=account.remember && !rememberShelf(k,false);
        account={};account.remember=failed;
        shelfMenu(k,false);
        page.hint=failed?"Access expired. Could not remove saved sign-in.":"Access expired. Sign in again.";
    }
    void refreshShelf(Shelf k,int part){
        auto& a=shelves[size_t(k)];
        if(!*shelfTokenUrl(k) || a.refresh.empty() || !spotifyId(a.client)){expireShelf(k);return;}
        auto profile=profileStore.activeId(),identity=serviceScope(a.token+"|"+a.refresh);
        auto current=[this,k,profile,identity]{
            const auto& active=shelves[size_t(k)];
            return profileStore.activeId()==profile && serviceScope(active.token+"|"+active.refresh)==identity;
        };
        // A rotated refresh token supersedes the previous one even if the
        // user leaves the list. Never navigate or replay writes in that case.
        auto settle=[this,k,current](const string& bytes){
            if(!current())return false;
            Json doc(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
            auto& account=shelves[size_t(k)];
            if(!readShelfToken(k,doc.get(),account,true))return false;
            if(account.remember && !rememberShelf(k,true)){
                rememberShelf(k,false);return false;
            }
            return true;
        };
        request("POST",shelfTokenUrl(k),"client_id="+a.client+"&grant_type=refresh_token&refresh_token="+encode(a.refresh),"",
            [this,k,part,settle](const string& bytes){
                if(!settle(bytes)){page.hint="Could not renew saved access.";return;}
                if(!needsCatalogPin())loadShelf(k,part,true);
            },true,65536,shelfForm,false,{"Accept: application/json","User-Agent: Pleazyng/1"},
            [this,k,current](int status){
                if(!current())return;
                if(status==400 || status==401)expireShelf(k);
                else page.hint="Could not renew access. Try again later.";
            },settle);
    }
