// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. Keep the local log and the active Plex page separate.
// Clearing one device must never clear the server or the current play queue.
    struct ListenView {
        struct Library {string name,machine,section;};
        vector<Library> sources;
        size_t server=0,localLimit=50;
        ShareSession session;
        std::set<string> seen;
        vector<Song> remote;
        int next=0;
    };
    using Listens=std::shared_ptr<ListenView>;
    string historyText(const string& key,const string& token,const string& value)const{
        auto label=i18n::text(key,appLanguage);
        auto pos=label.find(token);
        if(pos!=string::npos)label.replace(pos,token.size(),value);
        return label;
    }
    string listenTime(int64_t played)const{
        std::time_t now=std::time(nullptr),when=std::time_t(played);
        std::tm local{},date{};
        if(played<=0 || !localtime_r(&now,&local) || !localtime_r(&when,&date))return {};
        if(local.tm_year==date.tm_year && local.tm_yday==date.tm_yday)
            return i18n::text("today",appLanguage)+string(", ")+plztv::formatClock(date,appearance.clockFormat);
        --local.tm_mday;local.tm_isdst=-1;
        if(std::mktime(&local)!=-1 && local.tm_year==date.tm_year && local.tm_yday==date.tm_yday)
            return i18n::text("yesterday",appLanguage);
        char value[64]{};
        return std::strftime(value,sizeof value,now>=when && now-when<6*86400?"%A":"%a, %b %d", &date)?value:"";
    }
    static string listenKey(const Song& song){return song.scope+"|"+song.ref;}
    // The navigation stack keeps only track references. The visible window
    // owns decoded artwork, and late replies have weak destinations.
    std::map<string,std::shared_ptr<plztv::Poster>> historyCovers;
    void visibleHistoryCovers(plztv::Panel& out,const vector<Song>& rows){
        decltype(historyCovers) visibleCovers;
        bool launched=false;
        size_t count=appearance.textSize?6:out.albumArt.size();
        for(size_t i=0;i<count && out.first+i<rows.size();++i){
            const auto& song=rows[out.first+i];
            if(song.scope.empty() || songIdentity(song.ref)!=song.scope)continue;
            auto key=listenKey(song);
            auto& image=visibleCovers[key];
            if(!image){
                auto old=historyCovers.find(key);
                if(old!=historyCovers.end() && old->second)image=old->second;
                else if(!launched && *pendingMusicArt<2){
                    image=std::make_shared<plztv::Poster>();
                    string url,auth;
                    if(musicArtRequest(song,128,url,auth))
                        launched=artwork(url,image,pendingMusicArt,false,auth,512u*512u,128);
                }
            }
            out.albumArt[i]=image;
        }
        historyCovers.swap(visibleCovers);
    }
    void listeningHistory(string title={},string library={}){
        loadMusic();
        auto view=std::make_shared<ListenView>();
        auto include=[&](string name,const string& id){
            auto machine=plexScope(id),section=id.substr(id.rfind(':')+1);
            if(id.rfind("lib:@",0)!=0 || machine.empty() || section.size()>16 || !decimalId(section))return;
            for(auto& src:view->sources)if(src.machine==machine && src.section==section)return;
            view->sources.push_back({std::move(name),machine,section});
        };
        if(!library.empty())include(title,library);
        if(dashboard)for(auto& c:dashboard->libraries){
            string provider,id;
            if(c.row.detail=="Music" && splitSource(c.key,provider,id) && provider=="plex")
                include(c.row.label,id);
        }
        showListens(view,0,true);
    }
    void historyAccess(Listens view){
        if(view->server>=view->sources.size())return;
        const auto& src=view->sources[view->server];
        ShareSession s{{"plex",src.machine,{}},profileStore.activeId(),{},{}};
        string auth,device;
        if(!s.target.bind() || !trackingAuth(false,s.cloud,auth,device)){
            page.hint="Connect the original Plex account and server.";return;
        }
        // PMS reserves account 1 for its owner. Only request it after the
        // current account, Home role and resource ownership have been checked.
        shareAccount(s,[this,view](ShareSession verified){
            shareCloud(verified,"GET","resources","",[this,view,verified](const string& body){
                auto rows=CompanionProtocol::parse(body);
                int matches=0;bool owned=false;
                if(cJSON_IsArray(rows.get()))for(auto r=rows->child;r;r=r->next){
                    if(str(r,"clientIdentifier")!=verified.target.machine)continue;
                    ++matches;owned=cJSON_IsTrue(prop(r,"owned"));
                }
                if(matches!=1 || !owned){page.hint="History requires the verified Plex server owner.";return;}
                view->session=verified;view->remote.clear();view->seen.clear();view->next=0;
                historyPage(view);
            });
        });
    }
    void historyPage(Listens view){
        const auto& s=view->session;
        string auth,device;
        if(view->next<0 || view->next>10000000 || !shareAuth(s,auth,device))return;
        auto src=view->sources.at(view->server);
        int start=view->next;
        auto path="/status/sessions/history/all?accountID=1&librarySectionID="+src.section+
            "&sort=viewedAt%3Adesc&X-Plex-Container-Start="+std::to_string(start)+"&X-Plex-Container-Size=50";
        playlistRequest(s.target,"GET",path,[this,view,src,start](const string& body){
            string auth,device;
            if(view->next!=start || !shareAuth(view->session,auth,device))return;
            auto doc=CompanionProtocol::parse(body);
            auto root=prop(doc.get(),"MediaContainer"),rows=prop(root,"Metadata");
            int count=cJSON_GetArraySize(rows);
            auto total=Party::number(root,"totalSize",10000000);
            page.hint="Could not verify this history page.";
            if(!cJSON_IsObject(root) || (rows && !cJSON_IsArray(rows)) || count>50 ||
               (prop(root,"offset") && Party::number(root,"offset")!=start) ||
               (prop(root,"size") && Party::number(root,"size")!=count) ||
               (prop(root,"totalSize") && total<start+count) || (!count && total>start))return;
            auto seen=view->seen;
            vector<Song> batch;
            string prefix="/status/sessions/history/";
            for(auto item=rows?rows->child:nullptr;item;item=item->next){
                if(shareId(item,"accountID")!="1" || shareId(item,"librarySectionID")!=src.section)return;
                if(str(item,"type")!="track")continue;
                auto key=str(item,"historyKey"),id=shareId(item,"ratingKey"),at=shareId(item,"viewedAt");
                auto label=str(item,"title");
                if(key.rfind(prefix,0)!=0 || key.size()>prefix.size()+16 || !decimalId(key.substr(prefix.size())) ||
                   id.empty() || at.empty() || at.size()>12 || !Party::validText(label,256))continue;
                auto when=std::strtoll(at.c_str(),nullptr,10);
                if(when<=0 || when>253402300799LL)continue;
                string ref="evo://plex/track:@"+src.machine+":"+id;
                Song song{ref,label,songIdentity(ref)};
                song.playedAt=when;song.describe(str(item,"grandparentTitle"),0);
                if(safeSong(song) && seen.insert(key).second)batch.push_back(std::move(song));
            }
            if(seen.size()>1500){page.hint="Showing the most recent 1500 plays.";return;}
            const int end=start+count;
            view->next=(total<0?count==50:end<total) && seen.size()<1500?end:-1;
            view->seen=std::move(seen);
            int cursor=int(view->remote.size());
            view->remote.insert(view->remote.end(),batch.begin(),batch.end());
            showListens(view,1,false,cursor);
        });
    }
    void playListen(Listens view,const Song& song,bool remote){
        if(!remote){playSongs({song},0,false);return;}
        string auth,device;
        if(!shareAuth(view->session,auth,device))return;
        auto id=song.ref.substr(song.ref.rfind(':')+1);
        const auto src=view->sources.at(view->server);
        playlistRequest(view->session.target,"GET","/library/metadata/"+id,[this,view,src,song,id](const string& raw){
            string auth,device;
            if(!shareAuth(view->session,auth,device))return;
            auto doc=CompanionProtocol::parse(raw);
            auto root=prop(doc.get(),"MediaContainer"),rows=prop(root,"Metadata");
            auto item=rows?rows->child:nullptr;
            auto section=shareId(item,"librarySectionID");
            if(section.empty())section=shareId(root,"librarySectionID");
            if(!cJSON_IsArray(rows) || !item || item->next || section!=src.section ||
               str(item,"type")!="track" || shareId(item,"ratingKey")!=id || songIdentity(song.ref)!=song.scope){
                page.hint="This track has changed or is no longer available.";return;
            }
            playSongs({song},0,false);
        });
    }
    void showListens(Listens view,int tab,bool remember=false,int cursor=0){
        bool remote=tab==1,ranked=tab==2;
        bool servers=!view->sources.empty();
        if(remote && !servers)return;
        const auto count=std::min(view->localLimit,music.history.size());
        std::map<string,int> plays;
        for(size_t i=0;i<count;++i)++plays[listenKey(music.history[i])];
        auto rows=std::make_shared<vector<Song>>();
        if(remote)*rows=view->remote;
        else{
            std::set<string> seen;
            for(size_t i=0;i<count;++i){
                auto& song=music.history[i];
                if(ranked && (plays[listenKey(song)]<2 || !seen.insert(listenKey(song)).second))continue;
                rows->push_back(song);
            }
            if(ranked)std::stable_sort(rows->begin(),rows->end(),[&](const Song& a,const Song& b){
                return plays.at(listenKey(a))>plays.at(listenKey(b));
            });
        }
        show("History",ranked?"Nothing played twice yet":"No listening history",remember);
        page.historyImages=[this,rows](plztv::Panel& out){visibleHistoryCovers(out,*rows);};
        page.historyTab=ranked?(servers?2:1):tab;page.historyTabs=servers?3:2;
        if(count)page.historyCount=historyText(count<music.history.size()?"${n}+ songs":"${n} songs","${n}",std::to_string(count));
        add("On this TV","","",[this,view]{showListens(view,0);});
        if(servers){
            auto name=view->sources[view->server].name;
            add(historyText("Everywhere (${server})","${server}",name),"","",[this,view]{historyAccess(view);});
        }
        add("Most played","","",[this,view]{showListens(view,2);});
        add("Play all again","",rows->empty()?"off":"",[this,rows]{
            if(!rows->empty())playSongs(*rows,0,false);
        });
        add("Clear","",music.history.empty()?"off":"",[this,view,tab]{
            if(music.history.empty())return;
            confirmed("Clear the history?","This removes what this TV remembers you played. Your music is not touched.",[this,view,tab]{
                auto old=std::move(music.history);music.history.clear();
                if(!saveMusic()){music.history=std::move(old);return;}
                view->localLimit=50;showListens(view,tab);
            });
        });
        if(view->sources.size()>1 || companion.historyReady())add("More","","",[this,view,tab]{
            if(companion.historyReady()){
                show("More","Listening history");
                string name=companion.historyDevice();
                if(!Party::validText(name,64) || name.find("://")!=string::npos)name="Companion";
                add(historyText("Sync with ${device}","${device}",name),"Import listens from the paired account","",[this,view,tab]{
                    back();beginListenSync(view,tab);
                });
                if(view->sources.size()>1)add("Show a server's history","","",[this,view]{back();chooseListenServer(view);});
            }else chooseListenServer(view);
        });
        if(!rows->empty())page.hint.clear();
        page.listStart=int(page.rows.size());
        for(auto& song:*rows){
            auto info=song.detail;
            auto date=ranked?"":listenTime(song.playedAt);
            if(!date.empty())info+=(info.empty()?"":" · ")+date;
            auto total=remote?"":historyText("${n} plays","${n}",std::to_string(plays.at(listenKey(song))));
            add(song.title,info,total,[this,view,song,remote]{playListen(view,song,remote);},{},nullptr,"history");
        }
        if(remote?view->next>=0:count<music.history.size()){
            add("Loading more","","",[this,view,rows,tab]{
                if(tab==1){historyPage(view);return;}
                view->localLimit+=50;showListens(view,tab,false,int(rows->size()));
            });
        }
        page.pos=page.listStart<int(page.rows.size())?std::min(page.listStart+cursor,int(page.rows.size())-1):page.historyTab;
        page.options=page.hold=[this,rows]{
            size_t i=size_t(page.pos-page.listStart);
            if(i>=rows->size())return;
            auto song=(*rows)[i];
            show(song.title,"Listening history");songActions(song);
        };
    }
    void chooseListenServer(Listens view){
        show("Show a server's history","Select a Plex music library.");
        for(size_t i=0;i<view->sources.size();++i)add(view->sources[i].name,"","",[this,view,i]{
            back();auto selected=std::make_shared<ListenView>();selected->sources=view->sources;
            selected->server=i;selected->localLimit=view->localLimit;historyAccess(selected);
        });
    }
