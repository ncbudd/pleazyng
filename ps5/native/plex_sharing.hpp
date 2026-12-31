// SPDX-License-Identifier: GPL-3.0-or-later
// Plex item grants and pending source invitations have different identities
// and deletion scopes. Never pass a received URI to the network stack.
    struct ShareSession {
        ListTarget target;
        string profile,cloud,user;
        string prefix()const{return "server://"+target.machine+"/com.plexapp.plugins.library/playlists/";}
    };
    enum class ShareMode { Pending, Received, Owned };
    struct ShareRow {
        string source,person,name,recipient,item,list,title;
        bool same(const ShareRow& other)const{
            return source==other.source && person==other.person && name==other.name &&
                recipient==other.recipient && item==other.item && list==other.list;
        }
    };
    using Shares=vector<ShareRow>;
    using ShareResult=std::function<void(const Shares&)>;
    using ShareReady=std::function<void(ShareSession)>;
    static string shareId(cJSON *o,const char *key){
        auto n=Party::number(o,key);
        if(n>0)return std::to_string(n);
        auto s=str(o,key);
        if(!decimalId(s) || s[0]=='0' || s.size()>16 || (s.size()==16 && s>"9007199254740991"))return {};
        return s;
    }
    static string shareName(cJSON *o){
        for(auto key:{"title","username","email"}){
            string value=str(o,key);
            if(Party::validText(value,320) && value.find_first_not_of(' ')!=string::npos)return value;
        }
        return {};
    }
    bool shareAuth(const ShareSession& s,string& auth,string& device){
        string scope,base,token,user;
        if(profileStore.activeId()==s.profile && trackingAuth(false,scope,auth,device) &&
           s.cloud==scope && s.target.read(base,token,user))return true;
        page.hint="Account or server changed. Reopen Shared playlists.";
        return false;
    }
    void shareCloud(ShareSession s,const char *method,string path,string body,Result done){
        string auth,device;
        if(!shareAuth(s,auth,device))return;
        vector<string> headers={"Accept: application/json","X-Plex-Product: Pleazyng","X-Plex-Platform: PS5"};
        if(!body.empty())headers.push_back("Content-Type: application/json");
        request(method,"https://plex.tv/api/v2/"+path,body,auth,[this,s,done](const string& raw){
            string auth,device;
            if(shareAuth(s,auth,device))done(raw);
        },true,4u<<20,device,false,headers,[this,write=string(method)!="GET"](int code){
            page.hint=write?"Change unconfirmed. Refresh access before trying again.":
                "Could not check Plex sharing (HTTP "+std::to_string(code)+").";
        });
    }
    void shareAccount(ShareSession s,ShareReady ready){
        shareCloud(s,"GET","user","",[this,s,ready](const string& raw)mutable{
            Json root(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
            string user=shareId(root.get(),"id");
            if(user.empty() || (!s.user.empty() && s.user!=user) || cJSON_IsTrue(prop(root.get(),"restricted")) ||
               cJSON_IsTrue(prop(root.get(),"guest"))){page.hint="Check your Plex account.";return;}
            s.user=user;
            if(cJSON_IsFalse(prop(root.get(),"home"))){ready(s);return;}
            shareCloud(s,"GET","home/users","",[this,s,ready](const string& data){
                Json home(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                auto users=prop(home.get(),"users");
                int matches=0;bool admin=false;
                if(cJSON_IsArray(users))for(auto u=users->child;u;u=u->next)if(shareId(u,"id")==s.user){
                    ++matches;admin=cJSON_IsTrue(prop(u,"admin")) && !cJSON_IsTrue(prop(u,"restricted")) &&
                        !cJSON_IsTrue(prop(u,"guest"));
                }
                if(matches!=1 || !admin){page.hint="Plex Home sharing requires the administrator.";return;}
                ready(s);
            });
        });
    }
    void shareOwner(ShareSession s,Action done){
        shareAccount(s,[this,done](ShareSession current){
            shareCloud(current,"GET","resources","",[this,current,done](const string& data){
                Json rows(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                int matches=0;bool owned=false;
                if(cJSON_IsArray(rows.get()))for(auto r=rows->child;r;r=r->next)
                    if(str(r,"clientIdentifier")==current.target.machine){
                        ++matches;owned=cJSON_IsTrue(prop(r,"owned"));
                    }
                if(matches!=1 || !owned){page.hint="Only the server owner can share playlists.";return;}
                done();
            });
        });
    }
    static bool parseShares(const ShareSession& s,ShareMode mode,cJSON* root,Shares& out){
        if(!cJSON_IsArray(root) || cJSON_GetArraySize(root)>512)return false;
        std::set<string> unique;
        int total=0;
        const bool pending=mode==ShareMode::Pending,received=mode==ShareMode::Received;
        for(auto r=root->child;r;r=r->next){
            if(!cJSON_IsObject(r))return false;
            auto status=prop(r,"status");
            if(pending && status && !cJSON_IsNull(status) && str(r,"status")!="pending")continue;
            if(received && str(r,"status")!="accepted")continue;
            ShareRow row;
            row.source=shareId(r,"id");
            auto person=prop(r,mode==ShareMode::Owned?"invited":"owner");
            row.person=shareId(person,"id");row.name=shareName(person);
            row.recipient=shareId(prop(r,"invited"),"id");
            if(row.source.empty() || row.person.empty() || row.name.empty()){
                if(pending)return false;
                continue;
            }
            if(pending){
                if(row.recipient!=s.user || !unique.insert(row.source).second)return false;
                out.push_back(row);continue;
            }
            if(received && !row.recipient.empty() && row.recipient!=s.user)continue;
            auto items=prop(r,"sharedItems");
            if(!cJSON_IsArray(items))return false;
            for(auto t=items->child;t;t=t->next){
                if(++total>8192)return false;
                row.item=shareId(t,"id");
                if(row.item.empty())continue;
                if(!unique.insert(row.item).second)return false;
                string prefix=s.prefix(),uri=str(t,"uri");
                if(uri.rfind(prefix,0)!=0 || uri.size()<=prefix.size()+6 || uri.substr(uri.size()-6)!="/items")continue;
                row.list=uri.substr(prefix.size(),uri.size()-prefix.size()-6);
                if(!decimalId(row.list) || row.list.front()=='0')continue;
                row.title=str(t,"title");
                if(!Party::validText(row.title,512))row.title="Playlist "+row.list;
                out.push_back(row);
            }
        }
        return true;
    }
    void shareRows(ShareSession s,ShareMode mode,ShareResult done){
        string path=mode==ShareMode::Pending?"invites/received/pending":
                    mode==ShareMode::Received?"received?includeItems=1":"owned?includeItems=1";
        shareCloud(s,"GET","shared_sources/"+path,"",[this,s,mode,done](const string& raw){
            Json data(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
            Shares rows;
            if(!parseShares(s,mode,data.get(),rows)){page.hint="Could not verify Plex sharing records.";return;}
            done(rows);
        });
    }
    void shareFresh(ShareSession s,ShareMode mode,ShareRow row,Action done){
        shareRows(s,mode,[this,row,done](const Shares& rows){
            for(const auto& candidate:rows)if(row.same(candidate)){done();return;}
            page.hint="Access changed. Refresh the list.";
        });
    }
    void respondShare(ShareSession s,ShareRow row,bool accept){
        confirmed(accept?"Accept invitation":"Decline invitation",
            "This affects the entire invitation from "+row.name+", including any non-music items.",[this,s,row,accept]{
            shareAccount(s,[this,s,row,accept](ShareSession){
                shareFresh(s,ShareMode::Pending,row,[this,s,row,accept]{
                    shareCloud(s,accept?"POST":"DELETE","shared_sources/"+row.source+(accept?"/accept":""),"",
                        [this,s,accept](const string&){
                            back();listShares(s,true,0,false);
                            page.hint=accept?"Invitation accepted":"Invitation declined";
                        });
                });
            });
        });
    }
    struct AudioList {string id,title;bool smart=false;};
    static bool sharePlaylist(cJSON *r,AudioList& result){
        result={shareId(r,"ratingKey"),str(r,"title"),cJSON_IsTrue(prop(r,"smart")) || intField(r,"smart")==1};
        return !result.id.empty() && str(r,"playlistType")=="audio" && Party::validText(result.title,512);
    }
    void verifyPlaylist(ShareSession s,AudioList expected,std::function<void(AudioList)> done){
        playlistRequest(s.target,"GET","/playlists/"+expected.id,[this,s,expected,done](const string& raw){
            string auth,device;if(!shareAuth(s,auth,device))return;
            Json data(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
            auto rows=prop(prop(data.get(),"MediaContainer"),"Metadata");
            AudioList fresh;
            if(!cJSON_IsArray(rows) || cJSON_GetArraySize(rows)!=1 || !sharePlaylist(rows->child,fresh) ||
               fresh.id!=expected.id || (!expected.title.empty() && (expected.smart!=fresh.smart || expected.title!=fresh.title))){
                page.hint="This audio playlist changed or is unavailable.";return;
            }
            done(fresh);
        });
    }
    void receivedPlaylist(ShareSession s,ShareRow row,int number){
        shareFresh(s,ShareMode::Received,row,[this,s,row,number]{
            verifyPlaylist(s,{row.list,{},false},[this,s,row,number](AudioList fresh){
                singleCatalog(fresh.title,"plex","","plzplaylist:@"+s.target.machine+":"+row.list,number);
                if(page.browse){
                    page.browse->musicView=true;
                    page.browse->receivedPage=[this,s,row](int next){receivedPlaylist(s,row,next);};
                }
            });
        });
    }
    void listShares(ShareSession s,bool pending,int start,bool remember){
        shareRows(s,pending?ShareMode::Pending:ShareMode::Received,[this,s,pending,start,remember](const Shares& rows){
            show(pending?"Sharing invitations":"Received playlists",pending?"Decide on whole invitations.":"Open an accepted playlist on this server.",remember);
            int index=0;std::set<string> seen;
            for(const auto& row:rows){
                if(!pending && !seen.insert(row.list).second)continue;
                if(index++<start || index>start+25)continue;
                if(pending)add(row.name,"Invitation to this Plex account","",[this,s,row]{
                    show(row.name,"This invitation can include more than music.");
                    add("Accept invitation","All items in this invitation","",[this,s,row]{respondShare(s,row,true);});
                    add("Decline invitation","All items in this invitation","",[this,s,row]{respondShare(s,row,false);});
                });
                else add(row.title,row.name,"Plex",[this,s,row]{receivedPlaylist(s,row,0);});
            }
            if(!index)page.hint=pending?"No pending invitations":"No accepted playlists on this server";
            if(start)add("Previous page","","",[this,s,pending,start]{listShares(s,pending,start-25,false);});
            if(index>start+25)add("Next page","","",[this,s,pending,start]{listShares(s,pending,start+25,false);});
            add("Refresh","","",[this,s,pending]{listShares(s,pending,0,false);});
        });
    }
    void changeShare(ShareSession s,AudioList list,string recipient,ShareRow revoke){
        bool grant=revoke.item.empty();
        string warning=grant?"Share the live playlist and future edits with "+recipient+"?":
                             "Remove only this playlist from "+revoke.name+"?";
        confirmed(list.title,warning,[this,s,list,grant,recipient,revoke]{
            shareOwner(s,[this,s,list,grant,recipient,revoke]{
                verifyPlaylist(s,list,[this,s,grant,recipient,revoke](AudioList fresh){
                    if(!grant){
                        shareFresh(s,ShareMode::Owned,revoke,[this,s,revoke,fresh]{
                            shareCloud(s,"DELETE","shared_items/"+revoke.item,"",[this,s,fresh](const string&){
                                shareAccess(s,fresh,false);
                            });
                        });
                        return;
                    }
                    Json root(cJSON_CreateObject(),cJSON_Delete);
                    auto items=cJSON_CreateArray(),item=cJSON_CreateObject();
                    if(!root || !items || !item){cJSON_Delete(items);cJSON_Delete(item);page.hint="Could not prepare invitation.";return;}
                    cJSON_AddItemToObject(root.get(),"items",items);cJSON_AddItemToArray(items,item);
                    auto uri=s.prefix()+fresh.id+"/items";
                    if(!cJSON_AddStringToObject(root.get(),"invitedEmail",recipient.c_str()) ||
                       !cJSON_AddStringToObject(item,"uri",uri.c_str()) || !cJSON_AddStringToObject(item,"type","playlist") ||
                       !cJSON_AddStringToObject(item,"title",fresh.title.c_str())){page.hint="Could not prepare invitation.";return;}
                    auto payload=asJson(root.get());
                    if(payload.empty()){page.hint="Could not prepare invitation.";return;}
                    shareCloud(s,"POST","shared_items",payload,[this](const string& raw){
                        Json result(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
                        if(!cJSON_IsArray(result.get()) || cJSON_GetArraySize(result.get())!=1 ||
                           shareId(result->child,"sharedSourceId").empty()){
                            page.hint="Invitation unconfirmed. Refresh access before trying again.";return;
                        }
                        back();page.hint="Plex acknowledged the share. The recipient may need to accept it.";
                    });
                });
            });
        });
    }
    void shareAccess(ShareSession s,AudioList list,bool remember){
        shareRows(s,ShareMode::Owned,[this,s,list,remember](const Shares& rows){
            show(list.title,"Access to the live playlist includes future edits.",remember);
            add("Invite someone","Enter a Plex username or email","",[this,s,list]{
                prompt("Plex username or email",[this,s,list](string destination){
                    auto first=destination.find_first_not_of(' ');
                    if(first==string::npos || !Party::validText(destination,320) || destination.find("://")!=string::npos){
                        page.hint="Enter one Plex username or email.";return;
                    }
                    destination=destination.substr(first,destination.find_last_not_of(' ')-first+1);
                    changeShare(s,list,destination,{});
                });
            });
            for(const auto& row:rows)if(row.list==list.id)
                add(row.name,"Revoke this playlist only","Remove",[this,s,list,row]{changeShare(s,list,"",row);});
            add("Refresh","Check current access","",[this,s,list]{shareAccess(s,list,false);});
        });
    }
    void ownedPlaylists(ShareSession s,int start){
        shareOwner(s,[this,s,start]{
            playlistRequest(s.target,"GET","/playlists?playlistType=audio&X-Plex-Container-Size=25&X-Plex-Container-Start="+
                std::to_string(start),[this,s,start](const string& raw){
                string auth,device;if(!shareAuth(s,auth,device))return;
                Json data(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
                auto container=prop(data.get(),"MediaContainer"),rows=prop(container,"Metadata");
                if(!cJSON_IsArray(rows) && Party::number(container,"size")!=0){page.hint="Could not read playlists.";return;}
                show("Playlist access","Choose a playlist to share or review.",!start);
                if(rows)for(auto r=rows->child;r;r=r->next){
                    AudioList list;
                    if(!sharePlaylist(r,list))continue;
                    add(list.title,"Manage access","Plex",[this,s,list]{
                        verifyPlaylist(s,list,[this,s](AudioList fresh){shareAccess(s,fresh,true);});
                    });
                }
                if(start)add("Previous page","","",[this,s,start]{ownedPlaylists(s,start-25);});
                if(start<25000 && rows && cJSON_GetArraySize(rows)==25 &&
                   (!prop(container,"totalSize") || intField(container,"totalSize")>start+25))
                    add("Next page","","",[this,s,start]{ownedPlaylists(s,start+25);});
                if(page.rows.empty())page.hint="No audio playlists";
            });
        });
    }
    void plexSharing(string machine){
        ShareSession s{{"plex",safeId(machine),{}},profileStore.activeId(),{},{}};
        string auth,device;
        if(s.target.machine.empty() || !s.target.bind() || !trackingAuth(false,s.cloud,auth,device)){
            page.hint="Connect the original Plex account and server.";return;
        }
        shareAccount(s,[this](ShareSession verified){
            show("Shared playlists","Plex account and selected music server");
            add("Received playlists","Accepted playlists from this server","",[this,verified]{listShares(verified,false,0,true);});
            add("Sharing invitations","Pending invitations for this Plex account","",[this,verified]{listShares(verified,true,0,true);});
            add("Playlist access","Share or revoke access as the server owner","",[this,verified]{ownedPlaylists(verified,0);});
        });
    }
