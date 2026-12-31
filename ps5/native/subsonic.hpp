// SPDX-License-Identifier: GPL-3.0-or-later
// Hub members. API keys are kept in memory unless the profile opts in. Store only scoped IDs
// in queues and playlists. Use a provider source when opening a signed URL.
    struct Subsonic {
        string root,apiKey,owner;
        string params()const{return "v=1.16.1&c=Pleazyng&apiKey="+encode(apiKey);}
        string stream(const string& id)const{
            if(owner.empty() || safeId(id).empty())return {};
            string url=root+"/rest/stream.view?"+params()+"&id="+encode(id);
            return web(url)?url:string{};
        }
    } sonic;
    using SonicResult=std::function<void(cJSON*)>;
    void sonicRequest(string method,string fields,SonicResult done){
        if(sonic.owner.empty()){page.hint="Reconnect OpenSubsonic.";return;}
        request("POST",sonic.root+"/rest/"+method+".view",sonic.params()+"&f=json"+fields,"",
            [this,owner=sonic.owner,done=std::move(done)](const string& data){
                if(sonic.owner!=owner)return;
                Json root(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                auto result=prop(root.get(),"subsonic-response");
                if(str(result,"status")!="ok"){
                    page.hint="OpenSubsonic rejected the request. Check the API key and server support.";return;
                }
                done(result);
            },true,4u<<20,"Content-Type: application/x-www-form-urlencoded",false,{"Accept: application/json"});
    }
    void sonicConnect(){
        prompt("OpenSubsonic HTTPS server",[this](string base){
            if(base.size()>512 || origin(base).empty() || base.find_first_of("?#")!=string::npos ||
               base.find("/../")!=string::npos){page.hint="Use an HTTPS server address without a query.";return;}
            while(base.back()=='/')base.pop_back();
            if(base.size()>=5 && base.substr(base.size()-5)=="/rest")base.resize(base.size()-5);
            if(origin(base).empty()){page.hint="Check the server address.";return;}
            prompt("OpenSubsonic API key",[this,base](string key){
                if(key.empty() || key.size()>256 || key.find_first_of("\r\n")!=string::npos){
                    page.hint="Check the API key.";return;
                }
                string scope=serviceScope(base+"\n"+key);
                if(scope.empty())return;
                Subsonic next{base,key,scope};
                request("POST",base+"/rest/ping.view",next.params()+"&f=json","",[this,next](const string& data){
                    Json j(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                    if(str(prop(j.get(),"subsonic-response"),"status")!="ok"){
                        page.hint="Sign-in failed. This connection requires OpenSubsonic API key support.";return;
                    }
                    sonic=next;sonicHome();
                },true,65536,"Content-Type: application/x-www-form-urlencoded");
            },true);
        });
    }
    static string sonicTitle(cJSON* item){
        string title=str(item,"title");
        if(title.empty())title=str(item,"name");
        return Party::validText(title,180) && title.find("://")==string::npos?title:"";
    }
#include "sonic_lists.hpp"
    void sonicTracks(cJSON *songs,string title,string albumArtist="",SonicListPtr list=nullptr,bool remember=true){
        auto tracks=std::make_shared<vector<Song>>();
        for(auto o=cJSON_IsArray(songs)?songs->child:nullptr;o && tracks->size()<500;o=o->next){
            auto id=safeId(str(o,"id")),name=sonicTitle(o);
            Song song{"evo://subsonic/"+id,name,sonic.owner};
            auto artist=str(o,"artist"),album=str(o,"album");
            song.describe(artist+(artist.empty() || album.empty()?"":"  ·  ")+album,Party::number(o,"duration",86400));
            if(id.empty() || !safeSong(song))continue;
            tracks->push_back(song);
        }
        if(!list && tracks->empty()){page.hint="No playable tracks returned.";return;}
        if(list && list->ids.size()!=tracks->size()){page.hint="Incomplete playlist. Reopen it.";return;}
        show(title,albumArtist.empty()?std::to_string(tracks->size())+" tracks":albumArtist,remember);
        if(list)sonicListActions(list);
        if(!tracks->empty())groupActions(tracks);
        for(size_t i=0;i<tracks->size();++i){
            auto song=(*tracks)[i];
            add(song.title,"OpenSubsonic",std::to_string(i+1),[this,song,tracks,i,list]{
                show(song.title,"OpenSubsonic");
                add("Play","Continue through this list","",[this,tracks,i]{playSongs(*tracks,i,false);});
                songActions(song);
                if(list)sonicEntryActions(list,i);
                auto id=song.ref.substr(song.ref.rfind('/')+1);
                add("Start station","Similar tracks from this server","",[this,song,id]{
                    if(sonic.owner!=song.scope){page.hint="Reconnect this music server.";return;}
                    sonicRequest("getSimilarSongs2","&id="+encode(id)+"&count=50",[this,song](cJSON* r){
                        sonicTracks(prop(prop(r,"similarSongs2"),"song"),song.title+" radio");
                    });
                });
                add("Save to favorites","Star this track on the server","",[this,song,id]{
                    if(sonic.owner!=song.scope){page.hint="Reconnect this music server.";return;}
                    sonicRequest("star","&id="+encode(id),[this](cJSON*){page.hint="Added to favorites";});
                });
            });
        }
    }
    void sonicAlbums(cJSON *rows,string title,bool playlists=false,int offset=-1){
        show(title,"OpenSubsonic");
        int count=0;
        for(auto row=cJSON_IsArray(rows)?rows->child:nullptr;row && count<500;row=row->next){
            auto id=safeId(str(row,"id")),name=sonicTitle(row);
            if(id.empty() || id.size()>128 || name.empty())continue;
            ++count;
            auto artist=str(row,"artist");
            add(name,artist,playlists?"Playlist":"Album",[this,id,name,artist,playlists]{
                if(playlists){openSonicList(id);return;}
                sonicRequest("getAlbum","&id="+encode(id),[this,name,artist](cJSON *o){
                    sonicTracks(prop(prop(o,"album"),"song"),name,artist);
                });
            });
        }
        if(!count)page.hint="No results";
        if(count==50 && offset>=0 && offset<5000)add("Next page","More albums","",[this,offset]{sonicLatest(offset+50);});
    }
    void sonicLatest(int offset){
        sonicRequest("getAlbumList2","&type=newest&size=50&offset="+std::to_string(offset),[this,offset](cJSON* r){
            sonicAlbums(prop(prop(r,"albumList2"),"album"),"Recently added",false,offset);
        });
    }
    void sonicHome(bool remember=true){
        show("OpenSubsonic",keepSonic?"Saved for this profile":"Connected for this session",remember);
        add("Recently added","Browse albums","",[this]{sonicLatest(0);});
        add("Search","Artists, albums and songs","",[this]{
            prompt("Artist, album or song",[this](string q){
                if(q.size()>200){page.hint="Use a shorter search.";return;}
                sonicRequest("search3","&query="+encode(q)+"&songCount=50&artistCount=30&albumCount=30",[this,q](cJSON* r){
                    auto result=prop(r,"searchResult3");
                    if(!result){page.hint="No results";return;}
                    auto copy=std::make_shared<string>(asJson(result));
                    show(q,"OpenSubsonic search");
                    add("Songs","Search results","",[this,copy,q]{
                        Json j(cJSON_Parse(copy->c_str()),cJSON_Delete);sonicTracks(prop(j.get(),"song"),q);
                    });
                    add("Albums","Search results","",[this,copy,q]{
                        Json j(cJSON_Parse(copy->c_str()),cJSON_Delete);sonicAlbums(prop(j.get(),"album"),q);
                    });
                    auto artists=prop(result,"artist");
                    for(auto a=cJSON_IsArray(artists)?artists->child:nullptr;a && page.rows.size()<32;a=a->next){
                        auto id=safeId(str(a,"id")),artist=sonicTitle(a);
                        if(id.empty() || id.size()>128 || artist.empty())continue;
                        add(artist,"Artist","",[this,id,artist]{
                            sonicRequest("getArtist","&id="+encode(id),[this,artist](cJSON* data){
                                sonicAlbums(prop(prop(data,"artist"),"album"),artist);
                            });
                        });
                    }
                });
            });
        });
        add("Playlists","From this server","",[this]{
            sonicRequest("getPlaylists","",[this](cJSON* o){sonicAlbums(prop(prop(o,"playlists"),"playlist"),"Playlists",true);});
        });
        add("Favorites","Starred songs","",[this]{
            sonicRequest("getStarred2","",[this](cJSON* o){sonicTracks(prop(prop(o,"starred2"),"song"),"Favorites");});
        });
        add("Random mix","50 songs","",[this]{
            sonicRequest("getRandomSongs","&size=50",[this](cJSON* o){sonicTracks(prop(prop(o,"randomSongs"),"song"),"Random mix");});
        });
        add(keepSonic?"Forget saved API key":"Remember OpenSubsonic",
            keepSonic?"Use this session only":"Save the server and API key in the encrypted profile store","",[this]{
                if(!rememberService(false,!keepSonic)){page.hint="Could not update the saved API key.";return;}
                sonicHome(false);
            });
        add("Disconnect","Remove this profile's API key","",[this]{
            if(keepSonic && !rememberService(false,false)){page.hint="Could not clear the saved API key.";return;}
            sonic={};back();
        });
    }
