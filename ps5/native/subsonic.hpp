// SPDX-License-Identifier: GPL-3.0-or-later
// Hub members. Credentials are kept in memory unless the profile opts in. Store only scoped IDs
// in queues and playlists. Use a provider source when opening a signed URL.
    struct Subsonic {
        string root,apiKey,owner;
        string user{},password{};
        string params()const{
            string query="v=1.16.1&c=Pleazyng";
            if(!apiKey.empty())return query+"&apiKey="+encode(apiKey);
            if(user.empty() || password.empty())return {};
            // Subsonic 1.13+ challenge parameters. Never put the password
            // itself in a URL or reuse a salt for the next request.
            auto salt=CompanionProtocol::randomId();
            if(salt.empty())return {};
            auto material=password+salt;
            unsigned char digest[EVP_MAX_MD_SIZE];unsigned bytes=0;
            bool ok=EVP_Digest(material.data(),material.size(),digest,&bytes,EVP_md5(),nullptr)==1;
            OPENSSL_cleanse(material.data(),material.size());
            if(!ok || bytes!=16)return {};
            return query+"&u="+encode(user)+"&t="+CompanionProtocol::hex(digest,bytes)+"&s="+salt;
        }
        string stream(const string& id)const{
            if(owner.empty() || safeId(id).empty())return {};
            auto query=params();if(query.empty())return {};
            string url=root+"/rest/stream.view?"+query+"&id="+encode(id);
            return web(url)?url:string{};
        }
        string download(const string& id)const{
            if(owner.empty() || safeId(id).empty())return {};
            auto query=params();if(query.empty())return {};
            string url=root+"/rest/download.view?"+query+"&id="+encode(id);
            return web(url)?url:string{};
        }
    } sonic;
    using SonicResult=std::function<void(cJSON*)>;
    void sonicRequest(string method,string fields,SonicResult done){
        auto query=sonic.params();
        if(sonic.owner.empty() || query.empty()){page.hint="Reconnect OpenSubsonic.";return;}
        request("POST",sonic.root+"/rest/"+method+".view",query+"&f=json"+fields,"",
            [this,owner=sonic.owner,done=std::move(done)](const string& data){
                if(sonic.owner!=owner)return;
                Json root(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                auto result=prop(root.get(),"subsonic-response");
                if(str(result,"status")!="ok"){
                    page.hint="OpenSubsonic rejected the request. Check the credentials and server support.";return;
                }
                done(result);
            },true,4u<<20,"Content-Type: application/x-www-form-urlencoded",false,{"Accept: application/json"});
    }
    void sonicSignIn(Subsonic next){
        auto query=next.params();
        if(next.owner.empty() || query.empty()){page.hint="Could not prepare sign-in.";return;}
        request("POST",next.root+"/rest/ping.view",query+"&f=json","",[this,next](const string& data){
            Json j(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
            if(str(prop(j.get(),"subsonic-response"),"status")!="ok"){
                page.hint="Sign-in failed. Check the credentials and authentication method.";return;
            }
            sonic=next;sonicHome(false);
        },true,65536,"Content-Type: application/x-www-form-urlencoded");
    }
    void sonicLogin(bool legacy){
        prompt("OpenSubsonic HTTPS server",[this,legacy](string base){
            if(base.size()>512 || origin(base).empty() || base.find_first_of("?#")!=string::npos ||
               base.find("/../")!=string::npos){page.hint="Use an HTTPS server address without a query.";return;}
            while(base.back()=='/')base.pop_back();
            if(base.size()>=5 && base.substr(base.size()-5)=="/rest")base.resize(base.size()-5);
            if(origin(base).empty()){page.hint="Check the server address.";return;}
            if(legacy){
                prompt("Username",[this,base](string user){
                    if(!Party::validText(user,128)){page.hint="Check the username.";return;}
                    prompt("Password",[this,base,user](string secret){
                        if(!validSonic(base,secret)){page.hint="Check the password.";return;}
                        sonicSignIn({base,"",serviceScope(base+"\nuser\n"+user),user,secret});
                    },true);
                });
                return;
            }
            prompt("OpenSubsonic API key",[this,base](string key){
                if(!validSonic(base,key)){page.hint="Check the API key.";return;}
                sonicSignIn({base,key,serviceScope(base+"\n"+key)});
            },true);
        });
    }
    void sonicConnect(){
        show("OpenSubsonic","Choose a sign-in method");
        add("API key","OpenSubsonic","",[this]{sonicLogin(false);});
        add("Username and password","Subsonic token authentication over HTTPS","",[this]{sonicLogin(true);});
    }
    static string sonicTitle(cJSON* item){
        string title=str(item,"title");
        if(title.empty())title=str(item,"name");
        return Party::validText(title,180) && title.find("://")==string::npos?title:"";
    }
#include "sonic_lists.hpp"
    void sonicTracks(cJSON *songs,string title,string albumArtist="",SonicListPtr list=nullptr,bool remember=true,
                     cJSON *albumInfo=nullptr){
        auto tracks=std::make_shared<vector<Song>>();
        vector<string> captions;
        string format;
        if(albumInfo && albumArtist.empty())albumArtist=str(albumInfo,"artist");
        if(!Party::validText(albumArtist,180) || albumArtist.find("://")!=string::npos)albumArtist.clear();
        for(auto o=cJSON_IsArray(songs)?songs->child:nullptr;o && tracks->size()<500;o=o->next){
            auto id=safeId(str(o,"id")),name=sonicTitle(o);
            Song song{"evo://subsonic/"+id,name,sonic.owner};
            auto art=safeId(str(o,"coverArt"));
            if(art.size()<=128)song.coverId=art;
            auto artist=str(o,"artist"),album=str(o,"album");
            song.describe(artist+(artist.empty() || album.empty()?"":"  ·  ")+album,Party::number(o,"duration",86400));
            if(id.empty() || !safeSong(song))continue;
            captions.push_back(artist!=albumArtist && Party::validText(artist,180) &&
                artist.find("://")==string::npos?artist:"");
            if(albumInfo){
                auto suffix=str(o,"suffix");
                if(suffix.size()>10 || suffix.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")!=string::npos)
                    suffix.clear();
                for(auto& c:suffix)if(c>='a' && c<='z')c=char(c-'a'+'A');
                auto rate=Party::number(o,"samplingRate",768000),bits=Party::number(o,"bitDepth",64);
                if(!suffix.empty() && rate>=1000){
                    char hz[32];
                    std::snprintf(hz,sizeof hz," %.5g kHz",rate/1000.);
                    suffix+=hz;
                }
                if(!suffix.empty() && bits>0)suffix+=" · "+std::to_string(bits)+" bit";
                if(tracks->empty())format=suffix;
                else if(suffix!=format)format.clear();
            }
            tracks->push_back(song);
        }
        if(!list && tracks->empty()){page.hint="No playable tracks returned.";return;}
        if(list && list->ids.size()!=tracks->size()){page.hint="Incomplete playlist. Reopen it.";return;}
        show(title,albumArtist.empty()?std::to_string(tracks->size())+" tracks":albumArtist,remember);
        if(albumInfo){
            page.albumFormat=format;
            int year=Party::number(albumInfo,"year",9999);
            if(year>=1000)page.albumYear=year;
        }
        if(list)sonicListActions(list);
        if(!tracks->empty()){groupActions(tracks);collectionRows(*tracks,albumArtist);}
        for(size_t i=0;i<tracks->size();++i){
            auto song=(*tracks)[i];
            add(song.title,albumArtist.empty()?song.detail:captions[i],trackTime(song.seconds),[this,song,tracks,i,list]{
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
    void sonicAlbums(cJSON *rows,string title,bool playlists=false,int offset=-1,bool alphabetical=false){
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
                    sonicTracks(prop(prop(o,"album"),"song"),name,artist,nullptr,true,prop(o,"album"));
                });
            });
        }
        if(!count)page.hint="No results";
        if(offset>=0 && offset<1000000 && cJSON_GetArraySize(rows)==50)
            add("Next page","More albums","",[this,offset,alphabetical]{sonicAlbumsPage(offset+50,alphabetical);});
    }
    void sonicAlbumsPage(int offset,bool alphabetical){
        string type=alphabetical?"alphabeticalByName":"newest";
        sonicRequest("getAlbumList2","&type="+type+"&size=50&offset="+std::to_string(offset),
            [this,offset,alphabetical](cJSON* r){
                sonicAlbums(prop(prop(r,"albumList2"),"album"),alphabetical?"Albums":"Recently added",
                            false,offset,alphabetical);
            });
    }
    void sonicArtist(string id,string artist){
        sonicRequest("getArtist","&id="+encode(id),[this,artist](cJSON* data){
            sonicAlbums(prop(prop(data,"artist"),"album"),artist);
        });
    }
    using SonicArtists=std::shared_ptr<vector<std::pair<string,string>>>;
    void sonicArtistsPage(SonicArtists artists,size_t offset,string owner){
        if(sonic.owner!=owner){page.hint="Reconnect this music server.";return;}
        show("Artists","OpenSubsonic");
        size_t end=std::min(artists->size(),offset+200);
        for(size_t i=offset;i<end;++i){
            auto entry=artists->at(i);
            add(entry.second,"Artist","",[this,owner,entry]{
                if(sonic.owner==owner)sonicArtist(entry.first,entry.second);
                else page.hint="Reconnect this music server.";
            });
        }
        if(end<artists->size())add("Next page","More artists","",[this,artists,end,owner]{
            sonicArtistsPage(artists,end,owner);
        });
        if(artists->empty())page.hint="No results";
    }
    void sonicArtists(){
        sonicRequest("getArtists","",[this](cJSON* r){
            auto artists=std::make_shared<vector<std::pair<string,string>>>();
            auto index=prop(prop(r,"artists"),"index");
            for(auto group=cJSON_IsArray(index)?index->child:nullptr;group;group=group->next){
                auto list=prop(group,"artist");
                for(auto a=cJSON_IsArray(list)?list->child:nullptr;a;a=a->next){
                    auto id=safeId(str(a,"id")),name=sonicTitle(a);
                    if(!id.empty() && id.size()<=128 && !name.empty())artists->emplace_back(id,name);
                }
            }
            sonicArtistsPage(artists,0,sonic.owner);
        });
    }
    void sonicHome(bool remember=true){
        show("OpenSubsonic",keepSonic?"Saved for this profile":"Connected for this session",remember);
        add("Artists","Browse artists","",[this]{sonicArtists();});
        add("Albums","Browse alphabetically","",[this]{sonicAlbumsPage(0,true);});
        add("Recently added","Browse albums","",[this]{sonicAlbumsPage(0,false);});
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
                        add(artist,"Artist","",[this,id,artist]{sonicArtist(id,artist);});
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
        add(keepSonic?(sonic.user.empty()?"Forget saved API key":"Forget saved password"):"Remember OpenSubsonic",
            keepSonic?"Use this session only":"Save sign-in in the encrypted profile store","",[this]{
                if(!rememberService(false,!keepSonic)){page.hint="Could not update saved credentials.";return;}
                sonicHome(false);
            });
        add("Disconnect","Remove this profile's saved sign-in","",[this]{
            if(keepSonic && !rememberService(false,false)){page.hint="Could not clear saved credentials.";return;}
            sonic={};back();
        });
    }
