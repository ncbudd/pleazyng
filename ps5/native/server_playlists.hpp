// SPDX-License-Identifier: GPL-3.0-or-later
// The entry ID is the occurrence in the playlist, not the media ID. It
// continues to distinguish two copies of the same song after a reorder.
    struct ListTarget {
        string provider,machine,scope;
        bool plex()const{return provider=="plex";}
        bool read(string& base,string& credential,string& user)const{
            if(!albumAuth(plex()?"plex:"+machine:provider,base,credential,user))return false;
            auto current=serviceScope(base+"\n"+(plex()?credential:user));
            return !scope.empty() && current==scope;
        }
        bool bind(){
            string base,auth,user;
            if(!albumAuth(plex()?"plex:"+machine:provider,base,auth,user))return false;
            scope=serviceScope(base+"\n"+(plex()?auth:user));return !scope.empty();
        }
    };
    void playlistRequest(ListTarget target,const char* method,const string& path,Result done){
        string base,auth,user;
        if(!target.read(base,auth,user)){page.hint="Account changed. Reopen the playlist.";return;}
        request(method,base+path,"",auth,std::move(done),true,4u<<20,"Accept: application/json");
    }
    void appendToServer(ListTarget target,string list,string name,string media,bool audio){
        string base,auth,user;
        if(!target.read(base,auth,user)){page.hint="Account changed. Reopen this item.";return;}
        bool create=list.empty();
        string path;
        if(target.plex()){
            if(!decimalId(media) || (!create && !decimalId(list)))return;
            string uri=encode("server://"+target.machine+"/com.plexapp.plugins.library/library/metadata/"+media);
            path=create?"/playlists?type="+string(audio?"audio":"video")+"&title="+encode(name)+"&smart=0&uri="+uri:
                "/playlists/"+list+"/items?uri="+uri;
        }else{
            if(safeId(media).empty() || (!create && safeId(list).empty()))return;
            path=create?"/Playlists?Name="+encode(name)+"&MediaType="+(audio?"Audio":"Video")+"&Ids=":
                "/Playlists/"+list+"/Items?Ids=";
            path+=media+"&UserId="+encode(user);
        }
        playlistRequest(target,target.plex() && !create?"PUT":"POST",path,[this,name](const string&){
            back();page.hint="Added to "+name;
        });
    }
    void serverPlaylistPicker(ListTarget target,string media,bool audio,int offset=0){
        string base,auth,user;
        if(!target.read(base,auth,user)){page.hint="Sign in to the original server.";return;}
        string path=target.plex()?"/playlists?playlistType="+string(audio?"audio":"video")+"&X-Plex-Container-Start="+std::to_string(offset)+"&X-Plex-Container-Size=50":
            "/Items?IncludeItemTypes=Playlist&Recursive=true&UserId="+encode(user)+
            (target.provider=="jellyfin"?audio?"&MediaTypes=Audio":"&MediaTypes=Video":"")+"&StartIndex="+std::to_string(offset)+"&Limit=50";
        playlistRequest(target,"GET",path,[this,target,media,audio,offset](const string& raw){
            Json j(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
            auto body=target.plex()?prop(j.get(),"MediaContainer"):j.get();
            auto rows=prop(body,target.plex()?"Metadata":"Items");
            if(!cJSON_IsArray(rows) && intField(body,"size")!=0){page.hint="Could not read server playlists.";return;}
            show("Server playlists","Choose a list on this server.",offset==0);
            add("New server playlist","Create a playlist with this item","",[this,target,media,audio]{
                prompt("Playlist name",[this,target,media,audio](string name){
                    if(!listName(name)){page.hint="Choose a short playlist name.";return;}
                    appendToServer(target,"",name,media,audio);
                });
            });
            int n=0;
            for(auto v=rows?rows->child:nullptr;v && n<50;v=v->next,++n){
                auto id=safeId(str(v,target.plex()?"ratingKey":"Id")),name=str(v,target.plex()?"title":"Name");
                if(id.empty() || name.empty() || (target.plex() && (!decimalId(id) || intField(v,"smart",0) || cJSON_IsTrue(prop(v,"smart")))))continue;
                if(!target.plex() && (str(v,"Type")!="Playlist" || cJSON_IsTrue(prop(v,"IsReadOnly"))))continue;
                add(name,audio?"Audio":"Video","Add",[this,target,id,name,media,audio]{
                    appendToServer(target,id,name,media,audio);
                },{},nullptr,"Playlist");
            }
            if(offset>0)add("Previous page","","",[this,target,media,audio,offset]{serverPlaylistPicker(target,media,audio,offset-50);});
            if(n==50 && offset<50000 && intField(body,target.plex()?"totalSize":"TotalRecordCount",offset+51)>offset+50)
                add("Next page","","",[this,target,media,audio,offset]{serverPlaylistPicker(target,media,audio,offset+50);});
        });
    }
    void serverPlaylistAction(const TitlePtr& item){
        if(!item || item->live || item->folder)return;
        ListTarget target{item->provider,{},{}};
        if(target.plex()){
            target.machine=plexScope(item->id);if(target.machine.empty())return;
        }else if((item->provider!="jellyfin" && item->provider!="emby") ||
                 (item->id.rfind("i:",0)!=0 && item->id.rfind("a:",0)!=0))return;
        string media=safeId(item->id.substr(item->id.rfind(':')+1));
        if(media.empty() || !target.bind())return;
        add("Add to server playlist",item->name,"",[this,target,media,audio=isSong(item)]{
            serverPlaylistPicker(target,media,audio);
        });
    }
    void playlistEntryActions(const std::shared_ptr<Browse>& b,const Page& previous){
        if(b->receivedPage || b->parent.rfind("plzplaylist:",0)!=0 || size_t(previous.pos)>=previous.rows.size())return;
        auto title=previous.rows[previous.pos].item;
        if(!title)return;
        auto list=safeId(b->parent.substr(b->parent.rfind(':')+1));
        ListTarget target{b->provider,{},b->listScope};
        if(target.plex())target.machine=plexScope(title->id);
        string entry=title->entry,base,auth,user;
        if(list.empty() || entry.empty() || !target.read(base,auth,user) ||
           (target.plex() && (!decimalId(entry) || !decimalId(list) || b->parent!="plzplaylist:@"+target.machine+":"+list))){
            add("Read-only playlist","This server did not supply editable entries for this account.","",[this]{back();});
            return;
        }
        const int pos=previous.rows[previous.pos].index;
        if(pos<0 || pos>=int(b->original.size()))return;
        using Edit=PlaylistEdit;
        Edit state;
        state.plex=target.plex();state.list=list;state.entry=entry;
        if(pos>=state.pageSize() || b->number<0 || b->number>1000)return;
        state.index=b->number*state.pageSize()+pos;
        for(int j=-2;j<=1;j++){
            int slot=pos+j;
            if(slot<0 || slot>=int(b->original.size()))continue;
            const auto& row=b->original[slot];
            if(row.item)state.expected[j+2]=row.item->entry;
        }
        if(state.expected[2]!=entry)return;
        auto edit=[this,target,b,state,name=title->title](Edit::Action action){
            auto send=[this,target,b,state,action]{
                string base,auth,user;
                if(!target.read(base,auth,user)){page.hint="Account changed. Reopen the playlist.";return;}
                playlistRequest(target,"GET",state.query(encode(user)),[this,target,b,state,action](const string& raw){
                    Json current(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
                    auto path=state.command(current.get(),action);
                    if(path.empty()){
                        page.hint="Playlist changed or could not be verified. Refresh before editing.";return;
                    }
                    const char* method=action==Edit::Remove?"DELETE":target.plex()?"PUT":"POST";
                    playlistRequest(target,method,path,[this,target,b,state,action](const string&){
                        string base,auth,user;
                        if(!target.read(base,auth,user)){page.hint="Account changed. Reopen the playlist.";return;}
                        back();
                        if(page.browse!=b)return;
                        int destination=state.destination(action)/state.pageSize();
                        if(action==Edit::Remove && destination>0 && b->original.size()==1)--destination;
                        retryBrowse(destination,action==Edit::Remove?string{}:state.entry);
                    });
                });
            };
            if(action==Edit::Remove)confirmed("Remove from server playlist","Remove this occurrence of "+name+"? The media stays in the library.",send);
            else send();
        };
        const bool ordered=!b->sort && b->kind.empty() && b->term.empty() && b->state.empty() && b->source.empty();
        if(ordered && state.index>0)add("Move up",title->title,"",[edit]{edit(Edit::Up);});
        if(ordered && pos+1<int(b->original.size()) &&
           (b->original[pos+1].item || b->original[pos+1].kind=="Next page"))
            add("Move down",title->title,"",[edit]{edit(Edit::Down);});
        if(ordered && state.index>1)add("Move to beginning",title->title,"",[edit]{edit(Edit::First);});
        add("Remove from server playlist",title->title,"",[edit]{edit(Edit::Remove);});
        add("Refresh playlist","Reload the current page from the server","",[this,b,entry]{
            back();if(page.browse==b)retryBrowse(b->number,entry);
        });
    }
