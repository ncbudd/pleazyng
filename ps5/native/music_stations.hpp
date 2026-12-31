// SPDX-License-Identifier: GPL-3.0-or-later
// Native counterparts of fetchInstantMix, serverMusicRadios and
// sonicallySimilar. A station belongs to one local provider binding.
    struct Station {
        string provider,machine,library,key,title,owner;
        bool similar=false;
    };
    static bool stationKey(const string& key,const string& library){
        if(key.size()>1024 || key.empty() || key.front()!='/')return false;
        auto q=key.find('?');
        if(q!=string::npos && key.substr(q)!="?type=10")return false;
        auto path=key.substr(0,q);
        vector<string> fields;
        for(size_t i=1;i<path.size();){
            auto end=path.find('/',i);
            auto part=path.substr(i,end-i);
            if(safeId(part).empty())return false;
            fields.push_back(part);
            if(end==string::npos)break;
            i=end+1;
        }
        return fields.size()>=4 && fields.front()=="library" &&
            ((fields[1]=="sections" && fields[2]==library) || (fields[1]=="metadata" && decimalId(fields[2]))) &&
            (fields[3]=="station" || fields[3]=="stations");
    }
    static bool sameSection(cJSON *object,const string& section){
        return section.empty() || !prop(object,"librarySectionID") || shareId(object,"librarySectionID")==section;
    }
    bool stationAuth(const Station& station,string& base,string& auth,string& user){
        auto plex=station.provider=="plex";
        auto representative=plex?"evo://plex/track:@"+station.machine+":1":"evo://"+station.provider+"/a:1";
        if(station.owner.empty() || songIdentity(representative)!=station.owner ||
           !albumAuth(plex?"plex:"+station.machine:station.provider,base,auth,user) || needsCatalogPin()){
            page.hint="The music account changed. Reopen the station.";return false;
        }
        if(base.back()=='/')base.pop_back();
        return true;
    }
    void stationResults(const Station& station,const string& body){
        string base,auth,user;
        if(!stationAuth(station,base,auth,user))return;
        auto doc=CompanionProtocol::parse(body);
        bool plex=station.provider=="plex";
        auto root=plex?prop(doc.get(),"MediaContainer"):doc.get();
        auto list=prop(root,plex?"Metadata":"Items");
        page.hint="No tracks available for this station.";
        if(!sameSection(root,station.library) || !cJSON_IsArray(list) || !list->child || cJSON_GetArraySize(list)>500)return;
        auto songs=std::make_shared<vector<Song>>();
        for(auto row=list->child;row;row=row->next){
            auto id=plex?shareId(row,"ratingKey"):safeId(str(row,"Id"));
            if(id.empty() || id.size()>160 || !sameSection(row,station.library) ||
               str(row,plex?"type":"Type")!=(plex?"track":"Audio"))return;
            string key=plex?"track:@"+station.machine+":"+id:"a:"+id;
            if(key.size()>=EVO_PROVIDER_MAX_ITEM_ID)return;
            Song song{"evo://"+station.provider+"/"+key,str(row,plex?"title":"Name"),station.owner};
            auto duration=Party::number(row,plex?"duration":"RunTimeTicks");
            song.describe(str(row,plex?"grandparentTitle":"AlbumArtist"),duration/(plex?1000:10000000));
            if(!safeSong(song))return;
            if(songs->size()<100)songs->push_back(std::move(song));
        }
        show(station.title,station.similar?"Sonically similar":"Station");
        groupActions(songs);
        add("Add to queue","Append the station to the current queue","",[this,songs]{enqueue(*songs,false);});
        add("Save as playlist","Keep these tracks on this console","",[this,songs]{newPlaylist(*songs);});
        add("Refresh","Generate another mix","",[this,station]{back();stationTracks(station);});
        page.listStart=int(page.rows.size());
        for(size_t i=0;i<songs->size();i++){
            auto& track=songs->at(i);
            add(track.title,track.detail,std::to_string(i+1),[this,songs,i]{
                auto& s=songs->at(i);
                show(s.title,s.detail);
                add("Play from here","Continue through this station","",[this,songs,i]{playSongs(*songs,i,false);});
                songActions(s);
            },{},nullptr,"Track");
        }
    }
    void stationTracks(Station station){
        string base,auth,user,path;
        if(!stationAuth(station,base,auth,user))return;
        bool post=false;
        if(station.provider!="plex"){
            if(safeId(station.key).empty())return;
            path="/Items/"+station.key+"/InstantMix?userId="+encode(user)+"&Limit=100&Fields=AlbumArtist,RunTimeTicks";
        }else if(station.similar){
            if(!decimalId(station.key))return;
            path="/library/metadata/"+station.key+"/nearest?limit=50&maxDistance=0.25";
        }else{
            auto key=station.key;
            if(decimalId(key)){
                auto id=newListenId();
                if(id.empty())return;
                id[14]='4';id[19]="89ab"[id[19]%4];
                key="/library/metadata/"+key+"/station/"+id+"?type=10";
            }
            if(!stationKey(key,station.library) || safeId(station.machine).empty())return;
            path="/playQueues?uri="+encode("server://"+station.machine+"/com.plexapp.plugins.library"+key)+"&type=audio";
            post=true;
        }
        request(post?"POST":"GET",base+path,"",auth,[this,station](const string& data){
            stationResults(station,data);
        },true,4u<<20,"Accept: application/json");
    }
    void stationLink(const Song& song){
        Station station;
        string key;
        if(song.scope.empty() || !splitSource(song.ref,station.provider,key) || station.provider=="subsonic")return;
        station.machine=station.provider=="plex"?plexScope(key):"";
        station.title=song.title;station.key=key.substr(key.rfind(':')+1);station.owner=song.scope;
        add("Start station","Generate a mix from this track","",[this,station]{stationTracks(station);});
        if(station.provider=="plex"){
            station.similar=true;
            add("Sonically similar","Find nearby tracks using Plex audio analysis","",[this,station]{stationTracks(station);});
        }
    }
    void libraryStations(const string& id){
        Station catalog{"plex",plexScope(id),id.substr(id.rfind(':')+1),{},{},{}};
        if(!decimalId(catalog.library) || safeId(catalog.machine).empty())return;
        catalog.owner=songIdentity("evo://plex/track:@"+catalog.machine+":1");
        string base,auth,user;
        if(!stationAuth(catalog,base,auth,user))return;
        fetch(base+"/hubs/sections/"+catalog.library+"?includeStations=1&includeMyMixes=1&count=32","",auth,
            [this,catalog](const string& data){
                string base,auth,user;
                if(!stationAuth(catalog,base,auth,user))return;
                auto doc=CompanionProtocol::parse(data);
                auto root=prop(doc.get(),"MediaContainer"),hubs=prop(root,"Hub");
                page.hint="No stations available for this library.";
                if(!sameSection(root,catalog.library) || !cJSON_IsArray(hubs) || cJSON_GetArraySize(hubs)>64)return;
                std::set<string> seen;
                for(auto h=hubs->child;h;h=h->next){
                    if(!sameSection(h,catalog.library))continue;
                    auto entries=prop(h,"Metadata");if(!entries)entries=prop(h,"Playlist");
                    if(!cJSON_IsArray(entries) || cJSON_GetArraySize(entries)>64)continue;
                    for(auto r=entries->child;r && seen.size()<256;r=r->next){
                        auto radio=prop(r,"radio");
                        if(!cJSON_IsTrue(radio) && Party::number(r,"radio")!=1 && str(r,"radio")!="1" &&
                           str(r,"radio")!="true")continue;
                        auto station=catalog;station.key=str(r,"key");station.title=str(r,"title");
                        if(str(r,"type")!="playlist" || str(r,"playlistType")!="audio" ||
                           !Party::validText(station.title,256) || !sameSection(r,catalog.library) ||
                           !stationKey(station.key,catalog.library) || !seen.insert(station.key).second)continue;
                        if(seen.size()==1)show("Stations","Choose a server mix.");
                        auto family=str(h,"title");
                        add(station.title,Party::validText(family,180)?family:"","Plex",[this,station]{stationTracks(station);});
                    }
                }
            },true,4u<<20,"Accept: application/json");
    }
