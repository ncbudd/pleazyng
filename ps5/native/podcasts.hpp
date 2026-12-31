// SPDX-License-Identifier: GPL-3.0-or-later
// Only public feeds belong in subscriptions and OPML. Never send an entered
// private feed address or library credentials to the directory.
    std::map<string,string> feedNames;
    string podcastCountry="US";
    std::chrono::steady_clock::time_point lastDirectory{};
    string feedName(const string& url)const{
        auto it=feedNames.find(url);
        return it==feedNames.end() || it->second.empty()?url:it->second;
    }
    void podcastDirectory(string term){
        auto start=term.find_first_not_of(" \r\n\t");
        if(start==string::npos || term.size()>200){page.hint="Enter a show or host name.";return;}
        term=term.substr(start,term.find_last_not_of(" \r\n\t")-start+1);
        string lookup;
        if(term.rfind("https://podcasts.apple.com/",0)==0 || term.rfind("https://itunes.apple.com/",0)==0){
            auto pos=term.rfind("/id");
            if(pos!=string::npos){
                lookup=term.substr(pos+3);
                lookup=lookup.substr(0,lookup.find_first_of("?#/"));
            }
            if(lookup.empty() || lookup.size()>19 || lookup[0]=='0' || lookup.find_first_not_of("0123456789")!=string::npos){
                page.hint="Use an Apple Podcasts show link.";return;
            }
        }else if(term.find_first_of(":/@?#\\")!=string::npos ||
                 (term.find('.')!=string::npos && term.find(' ')==string::npos)){
            page.hint="Use Subscribe for URLs or search by show name.";return;
        }
        auto now=std::chrono::steady_clock::now();
        if(lastDirectory.time_since_epoch().count() && now-lastDirectory<std::chrono::seconds(3)){
            page.hint="Wait three seconds before another directory search.";return;
        }
        lastDirectory=now;
        string path=lookup.empty()?"search?term="+encode(term):"lookup?id="+lookup;
        fetch("https://itunes.apple.com/"+path+"&country="+podcastCountry+"&media=podcast&entity=podcast&limit=40",
              "","",[this](const string& raw){
            Json j(cJSON_ParseWithLength(raw.data(),raw.size()),cJSON_Delete);
            auto results=prop(j.get(),"results");
            if(!cJSON_IsArray(results)){page.hint="Podcast directory unavailable";return;}
            show("Podcast search","Open a show before deciding whether to subscribe.");
            std::set<string> seen;int count=0;
            for(auto v=results->child;v && count++<100 && seen.size()<40;v=v->next){
                auto url=str(v,"feedUrl"),name=str(v,"collectionName"),artist=str(v,"artistName");
                if(!publicSubscription(url) || name.empty() || name.size()>300 || !seen.insert(url).second)continue;
                bool subscribed=std::find(feeds.begin(),feeds.end(),url)!=feeds.end();
                add(name,artist,subscribed?"Subscribed":"Podcast",[this,url,name,subscribed]{
                    show(name,url);
                    add("Browse episodes","Listen without changing subscriptions","",[this,url]{feed(url,false);});
                    if(!subscribed)add("Subscribe","Add to this profile","",[this,url]{feed(url,true);});
                },{},nullptr,"Podcast");
            }
            if(page.rows.empty())add("No results","Try a different show or host","",[this]{back();});
        },false,2u<<20);
    }
    void reviewSubscriptions(const string& data){
        auto preview=std::make_shared<PodcastImport>(podcastImport(data,feeds));
        if(!preview->valid){page.hint="Choose a valid OPML file.";return;}
        show("Import subscriptions",std::to_string(preview->feeds.size())+" new   ·   "+
            std::to_string(preview->skipped)+" duplicate, unsupported or over the limit");
        add("Cancel","Keep current subscriptions","",[this]{back();});
        if(!preview->feeds.empty())add("Import","Add these public feeds to this profile","",[this,preview]{
            auto old=feeds;auto names=feedNames;
            for(const auto& item:preview->feeds){
                if(feeds.size()>=64 || std::find(feeds.begin(),feeds.end(),item.first)!=feeds.end())continue;
                feeds.push_back(item.first);
                if(!item.second.empty())feedNames[item.first]=item.second;
            }
            if(!save()){feeds=std::move(old);feedNames=std::move(names);page.hint="Could not save subscriptions.";return;}
            back();back();podcasts(false);page.hint="Subscriptions imported";
        });
        for(const auto& item:preview->feeds)
            add(item.second.empty()?item.first:item.second,item.first,"Preview",[this,item]{
                show("Subscription preview",item.first);add("Back","","",[this]{back();});
            },{},nullptr,"Podcast");
    }
    void subscriptionsFile(){
        show("Import or export OPML","Use pleazyng-podcasts.opml at the root of a USB drive.");
        add("Import from URL","Preview a public HTTPS OPML file","",[this]{
            prompt("Public OPML URL",[this](string url){
                if(!publicSubscription(url)){page.hint="Use a public HTTPS URL without a query.";return;}
                fetch(url,"","",[this](const string& data){reviewSubscriptions(data);},false,1u<<20);
            });
        });
        for(int i=0;i<4;++i){
            string path="/mnt/usb"+std::to_string(i)+"/pleazyng-podcasts.opml";
            if(settingsBackupUsb(i,false))add("Import from USB "+std::to_string(i),path,"",[this,path]{
                string data;
                if(readSettingsBackupFile(path,data,1u<<20))reviewSubscriptions(data);
                else page.hint="Could not read the OPML file. Maximum size is 1 MiB.";
            });
            if(!feeds.empty() && settingsBackupUsb(i,true))add("Export to USB "+std::to_string(i),path,"",[this,path]{
                show("Export subscriptions","Replace "+path+" with this profile’s public feed URLs?");
                add("Cancel","Leave the drive unchanged","",[this]{back();});
                add("Export","Write subscriptions only","",[this,path]{
                    bool ok=writeSettingsBackupFile(path,podcastExport(feeds,feedNames),1u<<20);
                    back();page.hint=ok?"Subscriptions exported":"Could not export subscriptions.";
                });
            });
        }
    }
    void podcasts(bool remember=true){
        show("Podcasts","Public RSS and Atom feeds",remember,Route::Podcasts);
        add("Search podcasts","Apple Podcasts directory","",[this]{
            prompt("Show, host or Apple Podcasts link",[this](string term){podcastDirectory(term);});
        });
        add("Subscribe","Add a public HTTPS feed","",[this]{
            prompt("Public podcast feed URL",[this](string url){
                if(!publicSubscription(url)){page.hint="Use a public HTTPS feed without a query.";return;}
                feed(url,true);
            });
        });
        add("Import or export OPML","Review subscriptions before importing","",[this]{subscriptionsFile();});
        add("Directory country","Two-letter country code",podcastCountry,[this]{
            prompt("Country code",[this](string code){
                if(code.size()!=2 || code.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")!=string::npos){
                    page.hint="Use two letters, such as CA or US.";return;
                }
                for(char& ch:code)ch=char(std::toupper(static_cast<unsigned char>(ch)));
                auto previous=podcastCountry;podcastCountry=code;
                if(!save()){podcastCountry=previous;page.hint="Could not save the country code.";return;}
                podcasts(false);
            });
        });
        for(auto url:feeds)add(feedName(url),"Open latest episodes","RSS",[this,url]{feed(url,false);},{},nullptr,"Podcast");
        if(!feeds.empty())add("Manage feeds","Select a feed to unsubscribe","",[this]{
            show("Manage feeds","Choose a subscription to remove");
            for(auto url:feeds)add(feedName(url),url,"",[this,url]{
                show("Unsubscribe",feedName(url));
                add("Cancel","Keep this subscription","",[this]{back();});
                add("Unsubscribe","Keep previously downloaded episodes","",[this,url]{
                    auto old=feeds;auto oldNames=feedNames;auto oldRules=downloads.rules;
                    feedNames.erase(url);feeds.erase(std::remove(feeds.begin(),feeds.end(),url),feeds.end());
                    auto it=std::find_if(downloads.rules.begin(),downloads.rules.end(),[&](auto& rule){return rule.key()=="rss/"+url;});
                    if(it!=downloads.rules.end()){cancelDownloads();downloads.rules.erase(it);}
                    if(!save()){
                        feeds=std::move(old);feedNames=std::move(oldNames);downloads.rules=std::move(oldRules);
                        page.hint="Could not save subscriptions.";return;
                    }
                    back();back();podcasts(false);
                });
            },{},nullptr,"Podcast");
        });
    }
    using PodcastEpisodes=std::shared_ptr<vector<Episode>>;
    void episodeInfo(const Episode& e){
        show(e.title,e.date+(e.duration.empty()?"":"   ·   "+e.duration));
        double at=recent_lookup(e.url.c_str());
        if(at>0)add("Resume","Continue listening","",[this,e,at]{play(e.url,e.title,at);});
        add("Play from start",e.date,e.duration,[this,e]{play(e.url,e.title,0);});
        if(canSaveEpisode(e))add("Save episode","Listen offline","",[this,e]{saveEpisode(e);});
        if(!e.notes.empty())add("Show notes","Read the episode description","",[this,e]{
            show("Show notes",e.title);
            auto text=lines(e.notes,e.notes.find('<')!=string::npos,74);
            for(size_t i=0;i<text.size();i+=2)
                add(text[i],i+1<text.size()?text[i+1]:"","",[this]{back();},{},nullptr,"Notes");
            if(page.rows.empty())add("Back","No description","",[this]{back();});
        });
    }
    void episodePage(string url,string title,PodcastEpisodes items,string query,int start,bool remember){
        show(title.empty()?"Episodes":title,"Cross plays. Options opens episode details and show notes.",remember);
        page.options=[this,items]{
            if(size_t(page.pos)<page.rows.size()){
                int i=page.rows[page.pos].index;
                if(i>=0 && size_t(i)<items->size())episodeInfo(items->at(i));
            }
        };
        page.hold=page.options;
        page.find=[this,url,title,items]{
            prompt("Episode title or notes",[this,url,title,items](string q){episodePage(url,title,items,q,0,false);});
        };
        add("Search episodes","Search titles and show notes",query,page.find);
        if(!query.empty())add("Clear search","Show the entire feed","",[this,url,title,items]{
            episodePage(url,title,items,"",0,false);
        });
        bool subscribed=std::find(feeds.begin(),feeds.end(),url)!=feeds.end();
        if(!subscribed)add("Subscribe","Add this show to your profile","",[this,url]{feed(url,true);});
        if(std::any_of(items->begin(),items->end(),canSaveEpisode)){
            if(subscribed)autoAction("rss",url,feedName(url));
            add("Save episodes","Choose an episode to save in Downloads","",[this,items]{
                show("Save episodes","Choose an episode. Circle cancels an active download.");
                for(auto &e:*items)if(canSaveEpisode(e))add(e.title,e.date,"Save",[this,e]{saveEpisode(e);},{},nullptr,"Episode");
            });
        }
        if(start>0)add("Previous episodes","Previous page","",[this,url,title,items,query,start]{
            episodePage(url,title,items,query,start-50,false);
        });
        int matched=0;
        for(int i=0;i<int(items->size());++i){
            const auto& e=items->at(i);
            if(!query.empty() && matchAt(e.title,query)==string::npos && matchAt(e.notes,query)==string::npos)continue;
            if(matched++<start)continue;
            if(matched>start+50){
                add("More episodes","Next page","",[this,url,title,items,query,start]{
                    episodePage(url,title,items,query,start+50,false);
                });
                break;
            }
            add(e.title,e.date,e.duration.empty()?"Play":e.duration,[this,items,i]{
                const auto& e=items->at(i);
                double start=recent_lookup(e.url.c_str());play(e.url,e.title,start>0?start:-1);
            },{},nullptr,"Episode");
            page.rows.back().index=i;
        }
        if(!matched)page.hint="No matches in this feed.";
    }
    void feed(string url,bool subscribe){
        if(!publicSubscription(url)){page.hint="Unsupported subscription address.";return;}
        bool found=std::find(feeds.begin(),feeds.end(),url)!=feeds.end();
        if(subscribe && !found && feeds.size()>=64){page.hint="Maximum 64 feeds.";return;}
        fetch(url,"","",[this,url,subscribe,found](const string& data){
            string name;
            auto items=std::make_shared<vector<Episode>>(episodes(data,&name));
            if(items->empty()){page.hint="No playable episodes in this feed";return;}
            if((subscribe && !found) || (found && !name.empty() && feedName(url)!=name)){
                auto oldNames=feedNames;
                if(!found)feeds.push_back(url);
                if(!name.empty())feedNames[url]=name;
                if(!save()){
                    if(!found)feeds.pop_back();
                    feedNames=std::move(oldNames);page.hint="Could not save subscriptions.";return;
                }
                if(subscribe){
                    while(!history.empty() && page.route!=Route::Podcasts)back();
                    podcasts(false);
                }
            }
            episodePage(url,name,items,"",0,true);
        },false);
    }
