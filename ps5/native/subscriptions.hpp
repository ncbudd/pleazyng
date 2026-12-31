// SPDX-License-Identifier: GPL-3.0-or-later
// Hub actions for subscription players. The signed-in endpoint owns the
// audio. These searches cannot inject URLs into the PS5 player or history.
    struct AppleRequest {
        int id=0;
        unsigned page=0;
        HomeClock::time_point until{};
    } appleRequest;
    int appleSequence=0;
    bool appleShared=false;
    void appleSend(const char* action,const string& term={},int revision=0,int index=0){
        if(!appleShared || !companion.connected() || !companion.writable() || needsCatalogPin() ||
           companionBlocked() || !group.id.empty() || party.bound){
            page.hint="Enable Apple Music on the paired iPhone first.";return;
        }
        if(appleRequest.id && appleRequest.page==generation){page.hint="Waiting for the iPhone";return;}
        if(!term.empty() && !Party::validText(term,160)){page.hint="Use a shorter search.";return;}
        if(appleSequence==INT_MAX)appleSequence=0;
        Json packet(cJSON_CreateObject(),cJSON_Delete);
        auto data=cJSON_CreateObject();
        cJSON_AddNumberToObject(packet.get(),"t",50);cJSON_AddItemToObject(packet.get(),"d",data);
        cJSON_AddStringToObject(data,"action",action);cJSON_AddNumberToObject(data,"id",++appleSequence);
        cJSON_AddNumberToObject(data,"version",1);
        if(!term.empty())cJSON_AddStringToObject(data,"term",term.c_str());
        if(revision){cJSON_AddNumberToObject(data,"revision",revision);cJSON_AddNumberToObject(data,"index",index);}
        auto raw=cJSON_PrintUnformatted(packet.get());bool sent=raw && companion.sendJson(raw);std::free(raw);
        if(!sent){page.hint="The iPhone disconnected";return;}
        appleRequest={appleSequence,generation,HomeClock::now()+std::chrono::seconds(20)};
        page.hint="Waiting for the iPhone";
    }
    void appleMenu(bool remember=true){
        show("Apple Music",appleShared?"Playback on the paired iPhone":"Enable Apple Music on the iPhone remote",remember);
        if(!appleShared){
            add("Companion remote","Pair an iPhone, then tap the music icon on the remote","",[this]{companionSettings();});
            add("Refresh","Check sharing on the phone","",[this]{appleMenu(false);});return;
        }
        add("Search","Search the Apple Music catalog","",[this]{
            prompt("Apple Music search",[this](string term){if(!term.empty())appleSend("search",term);});
        });
        add("Play or pause","Control the shared queue","",[this]{appleSend("toggle");});
        add("Previous","Previous track","",[this]{appleSend("previous");});
        add("Next","Next track","",[this]{appleSend("next");});
        add("Now playing","Refresh the current track","",[this]{appleSend("status");});
        add("Stop","End playback on the phone","",[this]{appleSend("stop");});
    }
    void appleEvent(const string& payload){
        auto message=CompanionProtocol::parse(payload);
        auto data=prop(message.get(),"d");
        if(Party::number(data,"version")!=1 || !companion.connected())return;
        if(auto enabled=prop(data,"enabled");cJSON_IsBool(enabled)){
            appleShared=cJSON_IsTrue(enabled);appleRequest={};
            if(page.title=="Apple Music" && !companionBlocked())appleMenu(false);
            return;
        }
        int id=appleRequest.id;
        if(!appleShared || !id || Party::number(data,"id")!=id)return;
        auto state=appleRequest;appleRequest={};
        if(state.page!=generation || state.until<HomeClock::now() || needsCatalogPin() || companionBlocked())return;
        if(prop(data,"error")){page.hint="Check playback and subscription access on the iPhone.";return;}
        if(auto results=prop(data,"results");cJSON_IsArray(results)){
            if(cJSON_GetArraySize(results)>20)return;
            show("Apple Music","Choose a track to start the queue on the iPhone");
            int i=0;
            for(auto row=results->child;row;row=row->next,++i){
                auto title=str(row,"title"),artist=str(row,"artist");
                if(!Party::validText(title,256) || !Party::validText(artist,256))continue;
                add(title,artist,"",[this,id,i]{appleSend("play","",id,i);},{},nullptr,"song");
            }
            if(page.rows.empty())add("No results","Try a different search","",[this]{back();});
            return;
        }
        auto title=str(data,"title");
        if(!title.empty() && !Party::validText(title,256))return;
        if(!prop(data,"playing")){page.hint="Stopped";return;}
        if(page.rows.size() && page.rows.front().kind=="song")appleMenu(false);
        page.hint=(cJSON_IsTrue(prop(data,"playing"))?"Playing   ·   ":"Paused   ·   ")+title;
    }

    string spotifyToken;
    static bool spotifyId(const string& id){
        return !id.empty() && id.size()<=128 && id.find_first_not_of(
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")==string::npos;
    }
    void spotifyRequest(const char* verb,const string& path,const string& body,Result success){
        if(spotifyToken.empty() || needsCatalogPin()){page.hint="Sign in again";return;}
        request(verb,"https://api.spotify.com/v1/"+path,body,"Authorization: Bearer "+spotifyToken,
            std::move(success),true,2u<<20,body.empty()?"":"Content-Type: application/json",false,{},[this](int status){
                if(status==401){spotifyToken.clear();spotifyHome(false);page.hint="Access expired. Enter a new Spotify token.";}
                else if(status==403)page.hint="Check Premium and playback permissions.";
                else if(status==404)page.hint="Open Spotify on a playback device and refresh.";
                else if(status==429)page.hint="Spotify is busy. Try again later.";
                else page.hint="Could not reach Spotify Connect.";
            });
    }
    void spotifyCommand(const string& device,const string& action,const string& track={}){
        if(!spotifyId(device) || (action!="play" && action!="pause" && action!="next" && action!="previous") ||
           (!track.empty() && (action!="play" || track.size()!=22 || !spotifyId(track))))return;
        auto body=track.empty()?string{}:R"({"uris":["spotify:track:)"+track+R"("]})";
        spotifyRequest(action=="next" || action=="previous"?"POST":"PUT",
            "me/player/"+action+"?device_id="+device,body,[this,track](const string&){
                if(!track.empty())back();
                page.hint="Command accepted by Spotify";
            });
    }
    void spotifyDevice(const string& device,const string& name){
        show("Spotify Connect",name);
        add("Search","Choose a track for this device","",[this,device]{
            prompt("Spotify search",[this,device](string term){
                if(!Party::validText(term,160))return;
                spotifyRequest("GET","search?type=track&limit=10&q="+encode(term),"",[this,device](const string& body){
                    auto json=CompanionProtocol::parse(body);
                    auto list=prop(prop(json.get(),"tracks"),"items");
                    if(!cJSON_IsArray(list) || cJSON_GetArraySize(list)>10){page.hint="Search unavailable";return;}
                    show("Spotify","Play on the selected device");
                    for(auto row=list->child;row;row=row->next){
                        auto key=str(row,"id"),title=str(row,"name");
                        auto artists=prop(row,"artists");
                        auto artist=cJSON_IsArray(artists)?str(artists->child,"name"):string{};
                        if(key.size()!=22 || !spotifyId(key) || !Party::validText(title,256) ||
                           !Party::validText(artist,256) || cJSON_IsFalse(prop(row,"is_playable")))continue;
                        add(title,artist,"",[this,device,key]{spotifyCommand(device,"play",key);},{},nullptr,"song");
                    }
                    if(page.rows.empty())add("No results","Try another search","",[this]{back();});
                });
            });
        });
        add("Resume",name,"",[this,device]{spotifyCommand(device,"play");});
        add("Pause",name,"",[this,device]{spotifyCommand(device,"pause");});
        add("Next",name,"",[this,device]{spotifyCommand(device,"next");});
        add("Previous",name,"",[this,device]{spotifyCommand(device,"previous");});
    }
    void spotifyDevices(){
        spotifyRequest("GET","me/player/devices","",[this](const string& body){
            auto json=CompanionProtocol::parse(body);auto devices=prop(json.get(),"devices");
            if(!cJSON_IsArray(devices) || cJSON_GetArraySize(devices)>100){page.hint="Unable to read Spotify devices.";return;}
            show("Spotify Connect","Choose a device for playback");
            for(auto row=devices->child;row;row=row->next){
                auto key=str(row,"id"),name=str(row,"name");
                if(!spotifyId(key) || !Party::validText(name,128) || !cJSON_IsFalse(prop(row,"is_restricted")))continue;
                add(name,"Spotify Connect",cJSON_IsTrue(prop(row,"is_active"))?"Playing here":"",
                    [this,key,name]{spotifyDevice(key,name);});
            }
            if(page.rows.empty())add("No available players","Open Spotify on a device, then try again.","",[this]{back();});
        });
    }
    void spotifyHome(bool remember=true){
        show("Spotify Connect","Premium playback on your Spotify devices",remember);
        if(spotifyToken.empty()){
            add("Connect","Enter a Spotify Web API access token for this session","",[this]{
                prompt("Spotify access token",[this](string token){
                    if(token.size()<16 || token.size()>2048 ||
                       token.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~+/=")!=string::npos){
                        page.hint="Invalid access token";return;
                    }
                    spotifyToken=std::move(token);spotifyHome(false);spotifyDevices();
                },true,2048);
            });
            add("Required permissions","user-read-playback-state and user-modify-playback-state","",[this]{
                page.hint="Use a temporary user token. Never enter the account password.";
            });
        }else{
            add("Devices","Refresh available Spotify players","",[this]{spotifyDevices();});
            add("Disconnect","Forget this access token","",[this]{spotifyToken.clear();spotifyHome(false);});
        }
    }
