// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub after the OpenSubsonic session. Each edit is bound to the
// original account and checked against a fresh, complete list of occurrences.
    struct SonicList {
        string owner,id,name,revision;
        bool shared=false;
        vector<string> ids;
    };
    using SonicListPtr=std::shared_ptr<SonicList>;
    SonicListPtr sonicSnapshot(cJSON* row,const string& id){
        auto list=std::make_shared<SonicList>();
        list->id=safeId(str(row,"id"));list->name=sonicTitle(row);
        auto count=prop(row,"songCount"),entries=prop(row,"entry");
        if(list->id.empty() || list->id!=id || list->name.empty() ||
           !cJSON_IsNumber(count) || !cJSON_IsBool(prop(row,"public")) ||
           (entries && !cJSON_IsArray(entries)) || count->valuedouble>500)return {};
        list->owner=sonic.owner;list->revision=str(row,"changed");
        list->shared=cJSON_IsTrue(prop(row,"public"));
        for(auto o=entries?entries->child:nullptr;o;o=o->next){
            auto song=safeId(str(o,"id"));
            if(song.empty() || song.size()>128 || !Party::validText(sonicTitle(o),180) ||
               sonicTitle(o).empty() || list->ids.size()>=500)return {};
            list->ids.push_back(song);
        }
        return list->ids.size()==count->valuedouble?list:nullptr;
    }
    void openSonicList(string id,bool remember=true){
        if(safeId(id).empty() || id.size()>128)return;
        sonicRequest("getPlaylist","&id="+encode(id),[this,id,remember](cJSON* result){
            auto row=prop(result,"playlist");
            if(str(row,"id")!=id){page.hint="This playlist is unavailable.";return;}
            auto list=sonicSnapshot(row,id);
            sonicTracks(prop(row,"entry"),sonicTitle(row),"",list,remember);
            if(!list)page.hint="Only complete playlists of up to 500 tracks can be edited.";
        });
    }
    void editSonicList(SonicListPtr original,string fields,bool reorder=false,bool fromSong=false){
        if(!original || original->owner!=sonic.owner){page.hint="Reconnect this music server.";return;}
        auto id=original->id;
        sonicRequest("getPlaylist","&id="+encode(id),[this,original,fields,reorder,fromSong,id](cJSON* o){
            auto now=sonicSnapshot(prop(o,"playlist"),id);
            if(!now || now->owner!=original->owner || now->revision!=original->revision ||
               now->ids!=original->ids || now->shared!=original->shared || now->name!=original->name){
                page.hint="Playlist changed on the server. Reopen it before editing.";return;
            }
            if(fields.size()>60000){page.hint="This playlist is too large to reorder.";return;}
            sonicRequest(reorder?"createPlaylist":"updatePlaylist","&playlistId="+encode(id)+fields,
                [this,fromSong,id](cJSON*){
                    if(fromSong)back();
                    openSonicList(id,false);
                });
        });
    }
    void sonicListActions(SonicListPtr list){
        add("Rename playlist","Change the name on this server","",[this,list]{
            prompt("Playlist name",[this,list](string name){
                if(!listName(name)){page.hint="Choose a shorter playlist name.";return;}
                editSonicList(list,"&name="+encode(name));
            });
        });
        add(list->shared?"Make private":"Share with server users",
            list->shared?"Hide from other users":"Visible to every user on this server","",[this,list]{
            confirmed("Playlist visibility",list->shared?"Hide this playlist from other users?":
                "Make this playlist visible to all users of this music server?",[this,list]{
                    editSonicList(list,list->shared?"&public=false":"&public=true");
                });
        });
        add("Refresh playlist","Reload entries and sharing settings","",[this,list]{
            if(list->owner==sonic.owner)openSonicList(list->id,false);
            else page.hint="Reconnect this music server.";
        });
    }
    void sonicEntryActions(SonicListPtr list,size_t i){
        for(int delta:{-1,1}){
            if((delta<0 && !i) || (delta>0 && i+1>=list->ids.size()))continue;
            add(delta<0?"Move up":"Move down",list->name,"",[this,list,i,delta]{
                auto ids=list->ids;
                std::swap(ids[i],ids[size_t(int(i)+delta)]);
                string fields;
                for(auto &song:ids)fields+="&songId="+encode(song);
                editSonicList(list,fields,true,true);
            });
        }
        add("Remove from server playlist","Remove only this occurrence",list->name,[this,list,i]{
            confirmed("Remove track","Remove track "+std::to_string(i+1)+" from "+list->name+"?",[this,list,i]{
                editSonicList(list,"&songIndexToRemove="+std::to_string(i),false,true);
            });
        });
    }
    void sonicAppend(Song track,string id,string name){
        if(sonic.owner!=track.scope || !safeSong(track)){page.hint="Reconnect this music server.";return;}
        string song=track.ref.substr(track.ref.rfind('/')+1);
        string fields=id.empty()?"&name="+encode(name)+"&songId=":"&playlistId="+encode(id)+"&songIdToAdd=";
        sonicRequest(id.empty()?"createPlaylist":"updatePlaylist",fields+encode(song),[this,name](cJSON*){
            back();page.hint="Added to "+name;
        });
    }
    void sonicPicker(Song track){
        if(sonic.owner!=track.scope || !safeSong(track)){page.hint="Reconnect this music server.";return;}
        sonicRequest("getPlaylists","",[this,track](cJSON* response){
            auto rows=prop(prop(response,"playlists"),"playlist");
            show("Add to server playlist",track.title);
            add("New server playlist","Uses the music server's default visibility","",[this,track]{
                prompt("Playlist name",[this,track](string name){
                    if(!listName(name)){page.hint="Choose a shorter playlist name.";return;}
                    sonicAppend(track,"",name);
                });
            });
            for(auto row=cJSON_IsArray(rows)?rows->child:nullptr;row && page.rows.size()<=500;row=row->next){
                string id=safeId(str(row,"id")),name=sonicTitle(row);
                if(id.empty() || id.size()>128 || name.empty())continue;
                add(name,cJSON_IsTrue(prop(row,"public"))?"Shared":"Server playlist","",[this,track,id,name]{
                    sonicAppend(track,id,name);
                });
            }
        });
    }
