// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Search results use service identifiers. A title or a
// row number alone never authorizes a mutation.
    using ShelfGuard=std::function<bool()>;
    static constexpr const char* aniGraph="https://graphql.anilist.co";
    static constexpr const char* bookGraph="https://api.hardcover.app/v1/graphql";
    static string simklPath(const string& path,const string& client){
        return "https://api.simkl.com"+path+(path.find('?')==string::npos?"?":"&")+
               "client_id="+client+"&app-name=Pleazyng&app-version=1";
    }
    void shelfCall(Shelf k,const ShelfGuard& current,const char* method,const string& url,
                   const string& body,Result done){
        if(!current())return;
        auto& a=shelves[size_t(k)];
        if(!validShelfAccess(k,a.token,a.client) || (a.expiry && a.expiry<=std::time(nullptr))){
            page.hint="Reopen the watchlist to renew access.";return;
        }
        vector<string> headers;
        if(k==Shelf::Simkl)headers.push_back("simkl-api-key: "+a.client);
        string format=body.empty()?"":k==Shelf::Mal?shelfForm:"Content-Type: application/json";
        request(method,url,body,"Authorization: Bearer "+a.token,[current,done](const string& data){
            if(current())done(data);
        },true,4u<<20,format,false,headers,[this,current](int status){
            if(!current())return;
            page.hint=status==401?"Reopen the watchlist to renew access.":
                status==429?"Service busy. Try again later.":"Could not confirm the request. Reload the list.";
        });
    }
    void promptShelfSearch(Shelf k){
        auto search=[this,k](string type){
            prompt("Search by title",[this,k,type](string q){searchShelf(k,type,q);});
        };
        if(k!=Shelf::Simkl){search("");return;}
        show("Search Simkl","Choose a library");
        add("Movies","","",[search]{search("movie");});
        add("TV shows","","",[search]{search("tv");});
        add("Anime","","",[search]{search("anime");});
    }
    void searchShelf(Shelf k,const string& type,const string& q){
        if(!Party::validText(q,200) || q.empty() || (k==Shelf::Mal && q.size()<3)){
            page.hint="Enter a longer title.";return;
        }
        const auto& a=shelves[size_t(k)];
        auto profile=profileStore.activeId(),scope=serviceScope(a.token);
        auto current=[this,k,profile,scope]{return profile==profileStore.activeId() && !needsCatalogPin() &&
            !scope.empty() && serviceScope(shelves[size_t(k)].token)==scope;};
        string url,body;
        if(k==Shelf::Simkl){
            if(type!="tv" && type!="movie" && type!="anime")return;
            url=simklPath("/search/"+type+"?q="+encode(q)+"&page=1&limit=30&extended=full",a.client);
        }else if(k==Shelf::Mdb)url="https://api.mdblist.com/search/any?query="+encode(q)+"&limit=30";
        else if(k==Shelf::Mal)url="https://api.myanimelist.net/v2/anime?q="+encode(q)+"&limit=30";
        else if(k==Shelf::AniList){
            url=aniGraph;
            body=R"({"query":"query($q:String){Page(page:1,perPage:30){media(type:ANIME,search:$q,sort:SEARCH_MATCH){id title{english romaji native}}}}","variables":)"+
                 object({{"q",q}})+"}";
        }else return;
        shelfCall(k,current,body.empty()?"GET":"POST",url,body,[this,k,type,current](const string& data){
            Json doc(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
            auto root=doc.get(),rows=root;
            if(k==Shelf::Mdb)rows=prop(root,"search");
            if(k==Shelf::Mal)rows=prop(root,"data");
            if(k==Shelf::AniList)rows=prop(prop(prop(root,"data"),"Page"),"media");
            if(!cJSON_IsArray(rows) || cJSON_GetArraySize(prop(root,"errors"))){
                page.hint="Could not read the search results.";return;
            }
            ShelfPage found;
            for(auto r=rows->child;r && found.items.size()<30;r=r->next){
                if(k==Shelf::AniList)found.append(shelfAnime(r));
                else if(k==Shelf::Mal)found.append({str(prop(r,"node"),"title"),"Anime",shelfId(prop(r,"node"),"id")});
                else{
                    auto kind=k==Shelf::Mdb?str(r,"type"):type;
                    if(kind!="movie" && kind!="show" && kind!="series" && kind!="tv" && kind!="anime")continue;
                    found.append(shelfVideo(k,r,kind=="movie" || (kind=="anime" && str(r,"type")=="movie"),kind=="anime"));
                }
            }
            show(shelfName(k),"Search results");
            for(auto& item:found.items)if(item.editable())add(item.title,item.label,"",[this,k,item,current]{
                if(current())shelfItemMenu(k,item,0,current,true);
            });
            if(page.rows.empty())add("No matching titles","Go back to search again","",[this]{back();});
        });
    }
    static bool shelfHistory(cJSON* entry){
        for(auto field:{"progress","scoreRaw","repeat","score","num_episodes_watched","num_watched_episodes",
                        "num_times_rewatched","is_rewatching","user_rating","watched_episodes_count"}){
            auto value=prop(entry,field);
            if(!value || cJSON_IsNull(value) || cJSON_IsFalse(value) ||
               (cJSON_IsNumber(value) && !value->valuedouble) || str(entry,field)=="0")continue;
            return true;
        }
        for(auto field:{"notes","start_date","finish_date","comments","last_watched_at","last_watched"})
            if(!str(entry,field).empty())return true;
        for(auto field:{"startedAt","completedAt"}){
            auto date=prop(entry,field);
            if(cJSON_IsObject(date))for(auto v=date->child;v;v=v->next)if(!cJSON_IsNull(v))return true;
        }
        return false;
    }
    void shelfItemMenu(Shelf k,ShelfItem item,int part,ShelfGuard current,bool adding){
        show(item.title,shelfName(k));
        add("Search libraries",item.title,"",[this,item,current]{if(current())runSearch(item.title);});
        if(k==Shelf::Hardcover){
            add("Change reading status",item.label,"",[this,item,current,part]{bookStatuses(item,part,current);});
        }else if(!adding && (k==Shelf::AniList || k==Shelf::Mal || k==Shelf::Simkl)){
            add("Mark as watching",shelfName(k),"",[this,k,item,part,current]{changeShelf(k,item,part,current,EditShelf::Watching);});
            add("Mark as completed",shelfName(k),"",[this,k,item,part,current]{changeShelf(k,item,part,current,EditShelf::Completed);});
        }
        if(adding){
            add("Add to watchlist",shelfName(k),"",[this,k,item,current]{changeShelf(k,item,0,current,EditShelf::Add);});
        }else{
            string title=k==Shelf::Hardcover?"Remove from my books":"Remove from watchlist";
            add(title,shelfName(k),"",[this,k,item,part,current,title]{
                string warning=k==Shelf::Hardcover?"Delete this book entry and its reading history from Hardcover?":
                    k==Shelf::Simkl?"Remove this planned title from Simkl, including its history?":
                    "Remove this entry from "+string(shelfName(k))+"?";
                confirmed(title,warning,[this,k,item,part,current]{changeShelf(k,item,part,current,EditShelf::Remove);});
            });
        }
    }
    void bookStatuses(ShelfItem item,int part,ShelfGuard current){
        shelfCall(Shelf::Hardcover,current,"POST",bookGraph,object({{"query","query {user_book_statuses{id status slug}}"}}),
            [this,item,part,current](const string& data){
                Json root(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                auto rows=prop(prop(root.get(),"data"),"user_book_statuses");
                if(!cJSON_IsArray(rows) || cJSON_GetArraySize(prop(root.get(),"errors"))){
                    page.hint="Could not read book statuses.";return;
                }
                show("Reading status",item.title,false);
                for(auto r=rows->child;r && page.rows.size()<100;r=r->next){
                    auto name=str(r,"status");
                    int status=shelfId(r,"id");
                    if(!status || name.empty() || !Party::validText(name,100))continue;
                    add(name,"",item.label==name?"Current":"",[this,item,part,current,status]{
                        changeShelf(Shelf::Hardcover,item,part,current,EditShelf::Book,status);
                    });
                }
                add("Cancel","","",[this]{back();});
            });
    }
    enum class EditShelf { Add, Remove, Watching, Completed, Book };
    void changeShelf(Shelf k,ShelfItem item,int part,ShelfGuard current,EditShelf edit,int status=0){
        if(!current() || !item.editable())return;
        auto id=std::to_string(item.id);
        const bool adding=edit==EditShelf::Add,removing=edit==EditShelf::Remove;
        const auto client=shelves[size_t(k)].client;
        string url,body,method="POST";
        auto done=[this,k,item,part,current,adding,removing,status](const string& data){
            if(!current())return;
            Json doc(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
            auto root=doc.get(),result=prop(root,"data");
            bool ok=(data.empty() || cJSON_IsObject(root)) && !prop(root,"error") && !cJSON_GetArraySize(prop(root,"errors"));
            if(k==Shelf::AniList)ok=ok && (removing?cJSON_IsTrue(prop(prop(result,"DeleteMediaListEntry"),"deleted")):
                shelfId(prop(result,"SaveMediaListEntry"),"mediaId")==item.id);
            if(k==Shelf::Hardcover){
                auto entry=prop(result,removing?"delete_user_book":"update_user_book");
                auto book=prop(entry,"user_book");
                ok=ok && str(entry,"error").empty() && (removing?shelfId(entry,"id")==item.id:
                    shelfId(book,"id")==item.id && shelfId(book,"status_id")==status);
            }
            if(k==Shelf::Mdb || k==Shelf::Simkl){
                auto missing=prop(root,"not_found");
                ok=ok && !cJSON_GetArraySize(prop(missing,item.film?"movies":"shows"));
            }
            if(!ok){page.hint="Service did not confirm the change. Reload the list.";return;}
            back();
            if(adding){page.hint="Added to watchlist";return;}
            loadShelf(k,part,false,false);
        };
        if(k==Shelf::Hardcover){
            if(!removing && status<=0)return;
            url=bookGraph;
            auto query=removing?"mutation {delete_user_book(id:"+id+"){id error}}":
                "mutation {update_user_book(id:"+id+",object:{status_id:"+std::to_string(status)+"}){id error user_book{id status_id}}}";
            body=object({{"query",query}});
        }else if(k==Shelf::Mdb){
            url=string("https://api.mdblist.com/watchlist/items/")+(adding?"add":"remove");
            body=string(item.film?"{\"movies\":[":"{\"shows\":[")+item.ids+"]}";
        }else if(k==Shelf::Simkl){
            url=simklPath(removing?"/sync/history/remove":"/sync/add-to-list",client);
            string state=adding?"plantowatch":edit==EditShelf::Watching?"watching":"completed";
            body=string(item.film?"{\"movies\":[{":"{\"shows\":[{")+
                (removing?"":"\"to\":\""+state+"\",")+"\"ids\":"+item.ids+"}]}";
        }else if(k==Shelf::Mal){
            url="https://api.myanimelist.net/v2/anime/"+id+"/my_list_status";
            method=removing?"DELETE":"PUT";
            if(!removing)body=adding?"status=plan_to_watch":edit==EditShelf::Watching?"status=watching":"status=completed";
        }else if(k==Shelf::AniList){
            url=aniGraph;
            string state=adding?"PLANNING":edit==EditShelf::Watching?"CURRENT":"COMPLETED";
            if(removing && item.record<=0){page.hint="Reload this list before removing the entry.";return;}
            string query=removing?"mutation {DeleteMediaListEntry(id:"+std::to_string(item.record)+"){deleted}}":
                "mutation {SaveMediaListEntry(mediaId:"+id+",status:"+state+"){id mediaId}}";
            body=object({{"query",query}});
        }else return;
        auto write=[this,k,current,method,url,body,done]{shelfCall(k,current,method.c_str(),url,body,done);};
        if(k==Shelf::Simkl && !adding){
            // A bare history removal also erases watched records. Recheck the
            // plan list and match the exact ID just before sending it.
            shelfCall(k,current,"GET",simklPath("/sync/all-items/all/plantowatch",client),"",
                [this,k,item,write,removing](const string& bytes){
                    Json root(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
                    if(!prop(root.get(),"error"))for(auto field:{"movies","shows","anime"}){
                        auto rows=prop(root.get(),field);
                        if(!cJSON_IsArray(rows))continue;
                        for(auto r=rows->child;r;r=r->next){
                            bool movie=string(field)=="movies";
                            auto entry=prop(r,movie?"movie":"show");
                            if(!entry)entry=prop(r,"anime");
                            if(item.film!=(movie || str(r,"anime_type")=="movie") || shelfVideo(k,entry,movie).id!=item.id)continue;
                            if((!str(r,"status").empty() && str(r,"status")!="plantowatch") || (removing && shelfHistory(r)))break;
                            write();return;
                        }
                    }
                    page.hint="Plan to Watch changed or contains history. Reload the list.";
                });
        }else if(k==Shelf::Mal || k==Shelf::AniList){
            const bool ani=k==Shelf::AniList;
            string check=ani?aniGraph:"https://api.myanimelist.net/v2/anime/"+id+"?fields=my_list_status";
            auto query="query {Media(id:"+id+",type:ANIME){mediaListEntry{id status progress repeat scoreRaw:score(format:POINT_100) notes startedAt{year month day} completedAt{year month day}}}}";
            shelfCall(k,current,ani?"POST":"GET",check,ani?object({{"query",query}}):"",
                [this,item,adding,removing,ani,write](const string& bytes){
                    Json root(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
                    auto media=ani?prop(prop(root.get(),"data"),"Media"):root.get();
                    auto entry=prop(media,ani?"mediaListEntry":"my_list_status");
                    if(!cJSON_IsObject(media) || prop(root.get(),"error") || cJSON_GetArraySize(prop(root.get(),"errors")) ||
                       (ani && !entry) || (!ani && shelfId(media,"id")!=item.id)){
                        page.hint="Could not verify the current list entry.";return;
                    }
                    if(adding){
                        if(!entry || cJSON_IsNull(entry))write();
                        else page.hint="Already in your list. Existing status kept.";
                        return;
                    }
                    if(str(entry,"status")!=(ani?"PLANNING":"plan_to_watch") ||
                       (ani && item.record!=shelfId(entry,"id")) || (removing && shelfHistory(entry))){
                        page.hint="Entry changed or contains history. Existing entry kept.";return;
                    }
                    write();
                });
        }else write();
    }
