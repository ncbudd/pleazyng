// SPDX-License-Identifier: GPL-3.0-or-later
// Seerr's catalog status is not the availability of each season.
    struct RequestDraft {
        string title,type,key,destination;
        bool ultra=false;
        int serverId=-1;
        std::set<int> open,selected;
    };
    using Draft=std::shared_ptr<RequestDraft>;
    uint64_t requestPermissions=0;
    bool mayRequest(bool tv,bool ultra)const{
        // Mirrors lib/services/seerr/seerr_constants.dart.
        const uint64_t flags=ultra?(1024u|(tv?4096u:2048u)):(32u|(tv?524288u:262144u));
        return requestPermissions&(2u|flags);
    }
    static int intField(cJSON* obj,const char* key,int missing=-1){
        auto n=prop(obj,key);
        return cJSON_IsNumber(n) && n->valuedouble==n->valueint?n->valueint:missing;
    }
    static bool alreadyClaimed(cJSON* info,int season,bool ultra){
        const char* field=ultra?"status4k":"status";
        int status=intField(info,field);
        if(status>=5)return true;
        if(season>0){
            status=0;
            auto items=prop(info,"seasons");
            for(auto it=items?items->child:nullptr;it;it=it->next)
                if(intField(it,"seasonNumber")==season)status=intField(it,field);
        }
        if(status>=4)return true;
        bool failed=false;
        auto requests=prop(info,"requests");
        for(auto r=requests?requests->child:nullptr;r;r=r->next){
            if(bool(cJSON_IsTrue(prop(r,"is4k")))!=ultra)continue;
            if(season>0){
                bool found=false;
                auto seasons=prop(r,"seasons");
                for(auto s=seasons?seasons->child:nullptr;s;s=s->next)
                    if(intField(s,"seasonNumber")==season)found=true;
                if(!found)continue;
            }
            int state=intField(r,"status");
            if(state==1 || state==2 || state==5)return true;
            if(state==4)failed=true;
        }
        return (status==2 || status==3) && !failed;
    }
    void chooseRequestServer(const Draft& draft){
        if(!(requestPermissions&(2|8192)))return;
        api(draft->type=="movie"?"service/radarr":"service/sonarr","",[this,draft](const string& text){
            Json response(cJSON_ParseWithLength(text.data(),text.size()),cJSON_Delete);
            if(!cJSON_IsArray(response.get())){page.hint="Could not load request servers";return;}
            show("Request server","Choose where this request goes");
            auto select=[this,draft](int id,const string& label){
                draft->serverId=id;draft->destination=label;
                back();editRequest(draft,false);
            };
            add("Server default","Use the server's routing rules","",[select]{select(-1,"");});
            for(auto it=response->child;it;it=it->next){
                const int id=intField(it,"id");string name=str(it,"name");
                if(id<0 || name.empty() || bool(cJSON_IsTrue(prop(it,"is4k")))!=draft->ultra)continue;
                add(name,draft->ultra?"4K":"Standard","",[select,id,name]{select(id,name);});
            }
        });
    }
    void editRequest(const Draft& draft,bool remember=true){
        const bool tv=draft->type=="tv";
        const int pos=remember?0:page.pos;
        show(draft->title,tv?"Choose missing seasons, then review the request.":"Review the request before sending.",remember,Route::Requests);
        add("Cancel","Return without requesting anything","",[this]{back();});
        if(tv && draft->open.empty()){page.hint="No missing seasons available to request.";return;}
        auto send=[this,draft,tv]{
            if(!mayRequest(tv,draft->ultra) || (tv && draft->selected.empty())){
                page.hint="Select at least one season.";return;
            }
            string seasons,body="{\"mediaType\":\""+draft->type+"\",\"mediaId\":"+draft->key;
            for(int n:draft->selected){
                if(!draft->open.count(n))return;
                if(!seasons.empty())seasons+=",";
                seasons+=std::to_string(n);
            }
            if(tv)body+=",\"seasons\":["+seasons+"]";
            if(draft->ultra)body+=",\"is4k\":true";
            if(draft->serverId>=0 && (requestPermissions&(2|8192)))
                body+=",\"serverId\":"+std::to_string(draft->serverId);
            string detail=draft->title+(draft->ultra?"  ·  4K":"  ·  Standard");
            if(tv)detail+="  ·  Seasons "+seasons;
            if(!draft->destination.empty())detail+="  ·  "+draft->destination;
            show("Confirm request",detail);
            add("Cancel","Return to your selection","",[this]{back();});
            add("Send request",detail,"",[this,body]{
                if(busy)return;
                api("request",body+"}",[this](const string&){
                    back();back();page.hint="Request sent to Seerr";
                });
            });
        };
        add(tv?"Review selected seasons":"Review movie",draft->ultra?"4K":"Standard",
            tv?std::to_string(draft->selected.size()):"",send);
        if(requestPermissions&(2|8192))add("Request server","Select a destination",
            draft->destination.empty()?"Server default":draft->destination,[this,draft]{chooseRequestServer(draft);});
        if(tv){
            if(draft->open.size()>1)add("Select all missing seasons","Only listed seasons are included","",[this,draft]{
                draft->selected=draft->open;editRequest(draft,false);
            });
            for(int n:draft->open)add("Season "+std::to_string(n),"Select or clear",draft->selected.count(n)?"Selected":"",
                [this,draft,n]{
                    if(!draft->selected.erase(n))draft->selected.insert(n);
                    editRequest(draft,false);
                });
        }
        page.pos=std::min(pos,int(page.rows.size())-1);
    }
    void loadRequest(const string& title,const string& type,const string& key,bool ultra){
        if(!mayRequest(type=="tv",ultra)){page.hint="This account cannot request that format.";return;}
        api(type+"/"+key,"",[this,title,type,key,ultra](const string& data){
            Json obj(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
            if(!cJSON_IsObject(obj.get()) || std::to_string(intField(obj.get(),"id"))!=key){
                page.hint="Unable to verify this title.";return;
            }
            auto info=prop(obj.get(),"mediaInfo");
            if(type=="movie" && alreadyClaimed(info,0,ultra)){page.hint="Already requested, unavailable or in your library.";return;}
            auto draft=std::make_shared<RequestDraft>();
            draft->type=type;draft->key=key;draft->title=title;draft->ultra=ultra;
            if(type=="tv"){
                auto seasons=prop(obj.get(),"seasons");
                if(!cJSON_IsArray(seasons) || cJSON_GetArraySize(seasons)>1000){page.hint="Season list unavailable.";return;}
                for(auto it=seasons->child;it;it=it->next){
                    int n=intField(it,"seasonNumber");
                    if(n>0 && intField(it,"episodeCount")>0 && !alreadyClaimed(info,n,ultra))draft->open.insert(n);
                }
            }
            editRequest(draft);
        });
    }
    void requestOptions(const string& title,const string& type,const string& key){
        const bool tv=type=="tv";
        if(!mayRequest(tv,true)){loadRequest(title,type,key,false);return;}
        show(title,"Choose a request format");
        add("Cancel","Return to results","",[this]{back();});
        if(mayRequest(tv,false))add("Standard",title,"",[this,title,type,key]{loadRequest(title,type,key,false);});
        add("4K","Check this server's 4K support","",[this,title,type,key,tv]{
            api("settings/public","",[this,title,type,key,tv](const string& raw){
                Json settings(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
                if(!cJSON_IsTrue(prop(settings.get(),tv?"series4kEnabled":"movie4kEnabled"))){
                    page.hint="4K requests are disabled for this server.";return;
                }
                loadRequest(title,type,key,true);
            });
        });
    }
