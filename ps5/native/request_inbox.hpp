// SPDX-License-Identifier: GPL-3.0-or-later
// Seerr account history. Keep cached names separate from live request state.
    int requestUser=0;
    struct RequestTitle {string name,overview,poster;};
    std::map<string,RequestTitle> requestTitles;
    void forgetRequests(){
        apiKey.clear();requestPermissions=0;requestUser=0;requestTitles.clear();
    }
    struct InboxItem {
        int id=0,status=-1,available=-1;
        bool ultra=false;
        string key,type,format;
        RequestTitle title;
        string path()const{return type+"/"+encode(key);}
        string state()const{
            if(available==5)return "Available";
            if(available==6 || available==7)return "Blocked or removed";
            if(available==4)return "Partially available";
            if(status==3)return "Declined";
            if(status==4)return "Failed";
            if(status==5)return "Completed";
            if(available==3)return "Processing";
            if(status==1 || available==2)return "Pending";
            return status==2?"Approved":"Unknown";
        }
        string name()const{
            if(!title.name.empty())return title.name;
            return (type=="tv"?"Show ":type=="movie"?"Movie ":"Book ")+key;
        }
    };
    struct RequestList {
        int user=0,category=0,number=1,format=0;
        bool more=false;
        string filter;
        vector<InboxItem> items;
    };
    using Inbox=std::shared_ptr<RequestList>;
    inline static const char* requestCategories[]={"Movies","TV shows","Ebooks","Audiobooks"};
    static RequestTitle requestTitle(cJSON *data){
        RequestTitle t;
        t.name=str(data,"title");if(t.name.empty())t.name=str(data,"name");
        t.overview=str(data,"overview");if(t.overview.empty())t.overview=str(data,"description");
        auto path=str(data,"posterPath");
        if(path.size()>1 && path.size()<150 && path.front()=='/' &&
           path.find_first_not_of("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ._-",1)==string::npos &&
           path.find("..")==string::npos)t.poster="https://image.tmdb.org/t/p/w500"+path;
        if(t.name.size()>1024)t.name.clear();
        if(t.overview.size()>8192)t.overview.clear();
        return t;
    }
    static bool bookAvailable(cJSON *media,const string& format){
        auto has=[media](const char *key){
            auto v=prop(media,key);
            return cJSON_IsNumber(v) || (cJSON_IsString(v) && *v->valuestring);
        };
        return format=="ebook"?has("externalServiceId"):
            has("audiobookExternalServiceId") || (has("audiobookLibraryServiceId") && has("audiobookLibraryItemId"));
    }
    static string requestBookID(cJSON *media){
        auto ids=prop(media,"identifiers");
        for(auto v=ids?ids->child:nullptr;v;v=v->next){
            auto source=str(v,"provider");
            if(source!="openlibrary" && source!="bookshelf")continue;
            auto id=str(v,"value");
            if(!id.empty() && id!="." && id!=".." && id.size()<=128 && id.find_first_of("?#\\\r\n")==string::npos)return id;
        }
        return {};
    }
    void requestHistory(){
        show("Requests","Choose a category to see your requests.");
        for(int i=0;i<4;++i)add(requestCategories[i],"My requests","",[this,i]{loadInbox(i,1,true);});
        for(int i=2;i<=3;++i)add(i==2?"Find ebooks":"Find audiobooks","Search Seerr","",[this,i]{
            prompt("Title or author",[this,i](string term){discoverBooks(i,term,1);});
        });
    }
    void loadInbox(int category,int number,bool remember,string filter={},int quality=0){
        if(requestUser<=0 || category<0 || category>3 || number<1 || number>500)return;
        string type=category==0?"movie":category==1?"tv":"book";
        string format=category<2?"":category==2?"ebook":"audiobook";
        auto list=std::make_shared<RequestList>();
        list->user=requestUser;list->category=category;list->number=number;list->filter=filter;list->format=quality;
        string path=type=="book"?"request/status":"request";
        path+="?take=20&skip="+std::to_string((number-1)*20)+"&requestedBy="+std::to_string(requestUser)+"&mediaType="+type;
        if(!format.empty())path+="&bookFormat="+format;
        api(path,"",[this,list,type,format,remember](const string& raw){
            if(requestUser!=list->user)return;
            Json j(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
            auto rows=prop(j.get(),"results");
            if(!cJSON_IsArray(rows)){page.hint="This server did not return a request list.";return;}
            int pages=intField(j.get(),"totalPages",intField(prop(j.get(),"pageInfo"),"pages"));
            list->more=list->number<500 && (pages>=0?pages>list->number:cJSON_GetArraySize(rows)>=20);
            int count=0;
            for(auto r=rows->child;r && count++<20;r=r->next){
                auto row=type=="book"?prop(r,"request"):r;
                if(str(row,"type")!=type || intField(prop(row,"requestedBy"),"id")!=requestUser)continue;
                auto media=prop(row,"media");
                InboxItem item;item.type=type;item.format=format;
                item.id=intField(row,"id");item.status=intField(row,"status");
                item.ultra=type!="book" && cJSON_IsTrue(prop(row,"is4k"));
                item.available=intField(media,item.ultra?"status4k":"status");
                if(type=="book"){
                    string f=str(row,"bookFormat");if(f.empty())f="ebook";
                    if(f!=format && f!="both")continue;
                    item.key=requestBookID(media);if(item.key.empty())continue;
                    if(item.available==5 && !bookAvailable(media,format))item.available=-1;
                }else{
                    int id=intField(media,"tmdbId");if(id<1)continue;
                    item.key=std::to_string(id);
                }
                item.title=requestTitle(media);
                auto cached=requestTitles.find(item.path());
                if(item.title.name.empty() && cached!=requestTitles.end())item.title=cached->second;
                list->items.push_back(std::move(item));
            }
            showInbox(list,remember);
        });
    }
    // One metadata request at a time. A missing title never hides the request
    // or holds up the rest of the inbox. The page owns the pending work.
    void nextInboxTitle(const Inbox& list,size_t offset){
        if(list->user!=requestUser || apiKey.empty())return;
        while(offset<list->items.size() && !list->items[offset].title.name.empty())++offset;
        if(offset==list->items.size())return;
        struct Lookup {Hub *hub;unsigned version;std::weak_ptr<RequestList> list;size_t offset;};
        auto work=new Lookup{this,generation,list,offset};
        auto url=server+"/api/v1/"+list->items[offset].path();
        string auth="X-Api-Key: "+apiKey;
        const char* headers[]={"X-Pleazyng-Private: 1",auth.c_str()};
        int rc=evo_net_request_async("GET",url.c_str(),nullptr,headers,2,
            [](int ok,int code,const char* bytes,size_t n,void* arg){
                std::unique_ptr<Lookup> work(static_cast<Lookup*>(arg));
                auto list=work->list.lock();
                auto *h=work->hub;
                if(!list || !h->visible || work->version!=h->generation || h->requestUser!=list->user)return;
                if(ok && code==200 && bytes && n<=(2u<<20)){
                    Json j(cJSON_ParseWithLength(bytes,n),cJSON_Delete);
                    auto& item=list->items[work->offset];
                    item.title=requestTitle(j.get());
                    if(!item.title.name.empty()){
                        if(h->requestTitles.size()>=128)h->requestTitles.erase(h->requestTitles.begin());
                        h->requestTitles[item.path()]=item.title;
                        for(auto &r:h->page.rows)if(r.index==int(work->offset)){
                            r.label=item.title.name;r.cover=item.title.poster;h->gallery={};break;
                        }
                    }
                }
                h->nextInboxTitle(list,work->offset+1);
            },work);
        if(rc!=EVO_NET_ASYNC_OK){delete work;page.hint="Some title information is unavailable. Options to refresh.";}
    }
    void showInbox(Inbox list,bool remember){
        string heading=requestCategories[list->category];
        heading+="   ·   "+std::to_string(list->number);
        if(!list->filter.empty())heading+="   ·   "+list->filter;
        if(list->format)heading+=list->format==1?"   ·   Standard":"   ·   4K";
        show(heading,"Options for filters, refresh and pages",remember,Route::Requests);
        page.gallery=true;
        page.galleryHelp="Cross  Request details     Options  Filter, refresh & pages     Triangle  List     Circle  Back";
        page.options=[this,list]{inboxOptions(list);};
        for(size_t i=0;i<list->items.size();++i){
            auto &item=list->items[i];auto state=item.state();
            if((!list->filter.empty() && state!=list->filter) ||
               (list->format && (list->format==2)!=item.ultra))continue;
            add(item.name(),item.type=="book"?item.format:item.ultra?"4K":"Standard",state,
                [this,list,i]{inboxDetails(list,list->items[i]);},item.title.poster,nullptr,"Request");
            page.rows.back().index=int(i);
        }
        if(page.rows.empty()){
            page.gallery=false;
            page.hint="No matching requests on this page.";
            add("Request options","Filter, refresh or change page","",page.options);
        }
        nextInboxTitle(list,0);
    }
    void inboxOptions(Inbox list){
        show("Request options","Filters apply to this page.");
        auto move=[this,list](int number){back();loadInbox(list->category,number,false,list->filter,list->format);};
        if(list->more)add("Next page","","",[list,move]{move(list->number+1);});
        if(list->number>1)add("Previous page","","",[list,move]{move(list->number-1);});
        add("Refresh","Check the latest status","",[list,move]{move(list->number);});
        auto filter=[this,list](string state,int format){
            back();list->filter=state;list->format=format;showInbox(list,false);
        };
        if(list->category<2)for(int i=0;i<3;++i)
            add(i==0?"All formats":i==1?"Standard":"4K","",i==list->format?"Selected":"",
                [filter,list,i]{filter(list->filter,i);});
        for(string state:{"","Pending","Approved","Processing","Partially available","Available","Declined","Failed","Completed","Blocked or removed","Unknown"})
            add(state.empty()?"All statuses":state,"",list->filter==state?"Selected":"",[filter,list,state]{filter(state,list->format);});
    }
    void inboxDetails(Inbox list,InboxItem item){
        string description=item.state()+"   ·   "+(item.type=="book"?item.format:item.ultra?"4K":"Standard");
        show(item.name(),description);
        if(!item.title.overview.empty())add("Overview",item.title.overview,"",[this,item]{
            show(item.name(),item.title.overview);
            add("Back","Return to request","",[this]{back();});
        });
        if(!item.title.name.empty() && item.type!="book")add("Find in libraries",item.name(),"",[this,item]{
            submitSearch(item.name(),true);
        });
        if(item.type=="book"){
            if(!item.title.name.empty())add("Search Jellyfin books",item.name(),"",[this,item]{jellyBooks(0,item.name());});
            add("Remote libraries","Open a connected book or audiobook library","",[this]{remote();});
        }else if(item.available<5 && item.status!=1 && (item.type=="tv" || item.status!=2)){
            add("Request options","Check available editions and seasons","",[this,item]{
                requestOptions(item.name(),item.type,item.key);
            });
        }
        if(item.type!="book" && item.status==1 && item.id>0){
            add("Withdraw request",description,"",[this,item,list]{
                show("Withdraw request",item.name());
                add("Cancel","Keep this request","",[this]{back();});
                add("Withdraw","Cancel this pending request","",[this,item,list]{
                    if(list->user!=requestUser)return;
                    auto path="request/"+std::to_string(item.id);
                    api(path,"",[this,path,item,list](const string& raw){
                        Json j(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
                        auto r=j.get();
                        if(requestUser!=list->user || intField(r,"id")!=item.id || intField(r,"status")!=1 ||
                           str(r,"type")!=item.type || bool(cJSON_IsTrue(prop(r,"is4k")))!=item.ultra ||
                           intField(prop(r,"requestedBy"),"id")!=requestUser ||
                           std::to_string(intField(prop(r,"media"),"tmdbId"))!=item.key){
                            page.hint="Request changed. Refresh to see its current status.";return;
                        }
                        request("DELETE",server+"/api/v1/"+path,"","X-Api-Key: "+apiKey,[this,list,item](const string&){
                            back();back();
                            list->items.erase(std::remove_if(list->items.begin(),list->items.end(),
                                [&](const auto& row){return row.id==item.id;}),list->items.end());
                            showInbox(list,false);page.hint="Request withdrawn";
                        });
                    });
                });
            });
        }
        add("Refresh","Check the latest status","",[this,list]{
            back();loadInbox(list->category,list->number,false,list->filter,list->format);
        });
    }
    void discoverBooks(int category,string term,int number){
        if(term.empty() || term.size()>200){page.hint="Enter a title or author up to 200 bytes.";return;}
        string format=category==2?"ebook":"audiobook";
        api("search?query="+encode(term)+"&type=book&format="+format+"&page="+std::to_string(number),"",
            [this,category,term,format,number](const string& raw){
                Json j(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
                auto rows=prop(j.get(),"results");
                if(!cJSON_IsArray(rows)){page.hint="Book search is unavailable on this server.";return;}
                show(requestCategories[category],term,number==1);
                if(number>1)add("Previous page","","",[this,category,term,number]{discoverBooks(category,term,number-1);});
                int count=0;
                for(auto row=rows->child;row && count++<50;row=row->next){
                    auto type=str(row,"mediaType");if(!type.empty() && type!="book")continue;
                    auto id=prop(row,"id");
                    if(!((cJSON_IsString(id) && *id->valuestring && std::strlen(id->valuestring)<=128) ||
                         (cJSON_IsNumber(id) && intField(row,"id")>0)))continue;
                    auto title=requestTitle(row);if(title.name.empty())continue;
                    auto media=prop(row,"mediaInfo");
                    int status=intField(media,"status");
                    bool available=status==5 && bookAvailable(media,format);
                    bool pending=false;
                    auto requests=prop(media,"requests");
                    for(auto r=requests?requests->child:nullptr;r;r=r->next){
                        auto f=str(r,"bookFormat");if(f.empty())f="ebook";
                        int state=intField(r,"status");
                        if((f=="both" || f==format) && (state==1 || state==2))pending=true;
                    }
                    string badge=available?"Available":pending?"Requested":status>=6?"Blocked or removed":format;
                    add(title.name,title.overview,badge,[this,title,format,key=asJson(id),available,pending,status]{
                        show(title.name,title.overview);
                        add("Back","Return to search","",[this]{back();});
                        if(available){
                            add("Search Jellyfin books",title.name,"",[this,title]{jellyBooks(0,title.name);});
                            add("Remote libraries","Browse your book servers","",[this]{remote();});
                        }else if(!pending && status<6 && (requestPermissions&(2ull|32ull|34359738368ull))){
                            add("Request "+format,"Use server defaults","",[this,key,format,title]{
                                show("Confirm request",title.name+"   ·   "+format);
                                add("Cancel","Return without requesting","",[this]{back();});
                                add("Send request",title.name,"",[this,key,format]{
                                    api("request","{\"mediaType\":\"book\",\"mediaId\":"+key+",\"format\":\""+format+"\"}",
                                        [this](const string&){back();back();page.hint="Request sent to Seerr";});
                                });
                            });
                        }else page.hint=pending?"Already requested":"This request is unavailable.";
                    },title.poster,nullptr,"Request");
                }
                if(number<500 && number<intField(j.get(),"totalPages"))
                    add("Next page","","",[this,category,term,number]{discoverBooks(category,term,number+1);});
                if(page.rows.empty())add("No results","Try another search","",[this]{back();});
            });
    }
