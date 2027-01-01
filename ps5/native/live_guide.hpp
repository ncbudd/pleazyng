// SPDX-License-Identifier: GPL-3.0-or-later
// Included by Hub. Use UTC bounds on the wire and the console clock for display.
    using Guide=plztv::Guide;
    using GuidePtr=std::shared_ptr<Guide>;
    static int64_t guideNow(){return int64_t(std::time(nullptr))/60*60-20*60;}
    static string guideDate(int64_t seconds){
        std::time_t now=seconds;
        std::tm t{};
        char text[32]{};
        return gmtime_r(&now,&t) && std::strftime(text,sizeof text,"%Y-%m-%dT%H:%M:%SZ",&t)?text:"";
    }
    static int64_t guideTime(const string& time){
        // Jellyfin can return fractional seconds with seven digits. Never
        // let the console's local timezone reinterpret a provider timestamp.
        if(time.size()<19 || time[4]!='-' || time[7]!='-' || time[10]!='T' ||
           time[13]!=':' || time[16]!=':')return -1;
        auto digits=[&](size_t start,int n){
            int number=0;
            for(int i=0;i<n;++i){
                char c=time[start+i];
                if(c<'0' || c>'9')return -1;
                number=10*number+c-'0';
            }
            return number;
        };
        int y=digits(0,4),m=digits(5,2),d=digits(8,2);
        int h=digits(11,2),minute=digits(14,2),s=digits(17,2);
        if(y<1970 || y>2199 || m<1 || m>12 || h<0 || h>23 || minute<0 || minute>59 || s<0 || s>59)return -1;
        const bool leap=y%4==0 && (y%100!=0 || y%400==0);
        int days[]={31,leap?29:28,31,30,31,30,31,31,30,31,30,31};
        if(d<1 || d>days[m-1])return -1;
        size_t at=19;
        if(at<time.size() && time[at]=='.'){
            size_t first=++at;
            while(at<time.size() && time[at]>='0' && time[at]<='9')++at;
            if(at==first)return -1;
        }
        int shift=0;
        if(time.size()==at+6 && (time[at]=='+' || time[at]=='-') && time[at+3]==':'){
            int hh=digits(at+1,2),mm=digits(at+4,2);
            if(hh<0 || hh>14 || mm<0 || mm>59 || (hh==14 && mm))return -1;
            shift=(time[at]=='-'?-1:1)*(hh*60+mm);
        }else if(at!=time.size() && time.substr(at)!="Z")return -1;
        auto leaps=[](int year){return year/4-year/100+year/400;};
        int64_t n=365*(y-1970)+leaps(y-1)-leaps(1969)+d-1;
        for(int i=1;i<m;++i)n+=days[i-1];
        return ((n*24+h)*60+minute-shift)*60+s;
    }
    static TvAccount guideAccount(const GuidePtr& g){return {g->provider,g->base,g->user};}
    void openGuide(TvAccount a,int64_t from,int offset,bool favorites,bool remember,string selected={}){
        if(offset<0 || offset>1000000)return;
        auto g=std::make_shared<Guide>();
        g->provider=a.id;g->name=a.name();g->base=a.base;g->user=a.user;g->clock=appearance.clockFormat;
        g->offset=offset;g->favorites=favorites;g->from=from;
        show("Program guide","Loading channels",remember,Route::LiveGrid);
        add("Retry","Refresh channels and programs","",[this,a,g]{openGuide(a,g->from,g->offset,g->favorites,false);});
        if(offset)add("Previous channels","Return to the previous group","",[this,a,g]{
            openGuide(a,g->from,std::max(0,g->offset-16),g->favorites,false);
        });
        if(favorites)add("All channels","Clear favorites filter","",[this,a,g]{openGuide(a,g->from,0,false,false);});
        string url="Channels?UserId="+a.user+"&StartIndex="+std::to_string(offset)+"&Limit=16"+tvChannelSort();
        if(favorites)url+="&IsFavorite=true";
        tvRequest(a,"GET",url,"",[this,a,g,selected](const string& body){
            Json root(cJSON_ParseWithLength(body.data(),body.size()),cJSON_Delete);
            auto items=prop(root.get(),"Items");
            if(!cJSON_IsArray(items)){page.hint="The server did not return a channel lineup.";return;}
            std::set<string> ids;
            for(auto r=items->child;r && g->stations.size()<16;r=r->next){
                auto id=tvId(r),name=str(r,"Name");
                if(id.empty() || name.empty() || !ids.insert(id).second)continue;
                if(id==selected)g->row=int(g->stations.size());
                g->stations.push_back({id,str(r,"Number"),name,{}});
            }
            if(g->stations.empty()){page.hint=g->favorites?"No favorite channels.":"No channels available.";return;}
            auto total=prop(root.get(),"TotalRecordCount");
            g->total=intField(root.get(),"TotalRecordCount",0);
            g->more=cJSON_IsNumber(total)?g->offset+16<total->valueint:cJSON_GetArraySize(items)>=16;
            guideListings(a,g,0);
        });
    }
    void guideListings(TvAccount a,GuidePtr g,int start){
        string ids;
        for(const auto& ch:g->stations){if(!ids.empty())ids+=",";ids+=ch.id;}
        string url="Programs?UserId="+a.user+"&Fields=Overview&SortBy=StartDate&SortOrder=Ascending&ChannelIds="+ids+
            "&MinEndDate="+guideDate(g->from)+"&MaxStartDate="+guideDate(g->from+Guide::span)+
            "&StartIndex="+std::to_string(start)+"&Limit=250";
        tvRequest(a,"GET",url,"",[this,a,g,start](const string& body){
            Json root(cJSON_ParseWithLength(body.data(),body.size()),cJSON_Delete);
            auto items=prop(root.get(),"Items");
            if(!cJSON_IsArray(items)){page.hint="Schedule unavailable. Refresh the guide.";return;}
            int n=0;
            for(auto r=items->child;r && n<250;r=r->next,++n){
                auto id=tvId(r),channel=tvId(r,"ChannelId");
                auto begin=guideTime(str(r,"StartDate")),end=guideTime(str(r,"EndDate"));
                if(id.empty() || begin<0 || end<=begin || begin>=g->from+Guide::span || end<=g->from)continue;
                auto ch=std::find_if(g->stations.begin(),g->stations.end(),[&](auto& c){return c.id==channel;});
                if(ch==g->stations.end() || std::any_of(ch->shows.begin(),ch->shows.end(),[&](auto& p){return p.id==id;}))continue;
                string title=str(r,"Name");
                ch->shows.push_back({id,title.empty()?"Untitled":title,str(r,"EpisodeTitle"),str(r,"Overview").substr(0,4096),
                    str(r,"OfficialRating"),tvId(r,"TimerId"),tvId(r,"SeriesTimerId"),begin,end,
                    cJSON_IsTrue(prop(r,"IsSeries")) || !tvId(r,"SeriesId").empty(),
                    cJSON_IsTrue(prop(r,"IsPremiere")) || cJSON_IsTrue(prop(r,"IsNew"))});
            }
            auto total=prop(root.get(),"TotalRecordCount");
            if(n && cJSON_IsNumber(total) && start+n<total->valueint){
                if(start+n<1000){guideListings(a,g,start+n);return;}
                g->notice="Some listings were omitted by the guide limit.";
            }
            for(auto& ch:g->stations)std::stable_sort(ch.shows.begin(),ch.shows.end(),[](auto& x,auto& y){return x.start<y.start;});
            g->nearest(std::clamp(int64_t(std::time(nullptr)),g->from,g->from+Guide::span-1));
            page.hint.clear();page.guide=g;
        });
    }
    void guideOptions(GuidePtr g,bool search=false){
        auto a=guideAccount(g);
        show("Program guide",g->name+"   ·   "+Guide::label(g->from,g->clock,true));
        auto move=[this,a,g](int64_t from,int offset,bool favorites){
            back();openGuide(a,from,offset,favorites,false,g->stations[g->row].id);
        };
        add("Now","Jump to the current program","",[move,g]{move(guideNow(),g->offset,g->favorites);});
        auto searchWindow=[this,g]{
            prompt("Channel, program or episode",[this,g](string q){
                show("Guide results",q);
                auto jump=[this,g](int row,int col){back();back();if(page.guide==g){g->row=row;g->col=col;}};
                for(int i=0;i<int(g->stations.size());++i){
                    auto& ch=g->stations[i];
                    if(matchAt(ch.name,q)!=string::npos || ch.number==q)
                        add(ch.name,ch.number,"Channel",[jump,i]{jump(i,-1);},{},nullptr,"Station");
                    for(int j=0;j<int(ch.shows.size());++j){
                        auto& v=ch.shows[j];
                        if(matchAt(v.title,q)!=string::npos || matchAt(v.episode,q)!=string::npos)
                            add(v.title,ch.name,Guide::label(v.start,g->clock),[jump,i,j]{jump(i,j);},{},nullptr,"Program");
                    }
                }
                if(page.rows.empty())add("No results","Return to the guide options","",[this]{back();});
            });
        };
        add("Search guide","Find a channel or program in this two-hour window","",searchWindow);
        if(search)searchWindow();
        add(g->favorites?"All channels":"Favorite channels","Filter the lineup","",[move,g]{move(g->from,0,!g->favorites);});
        if(g->offset)add("Previous channels","Previous group","",[move,g]{move(g->from,g->offset-16,g->favorites);});
        if(g->more)add("Next channels","Next group","",[move,g]{move(g->from,g->offset+16,g->favorites);});
        add("Refresh","Reload these channels","",[move,g]{move(g->from,g->offset,g->favorites);});
        for(int i=0;i<7;++i){
            auto at=guideNow()+86400*i;
            add(Guide::label(at,g->clock,true),"Same time on this day",Guide::label(at,g->clock),[move,g,at]{move(at,g->offset,g->favorites);});
        }
    }
    bool guideInput(uint32_t keys){
        using namespace PadButtons;
        auto g=page.guide;
        if(!g || g->stations.empty())return false;
        if(keys&Circle){
            if(g->control<0)return false;
            g->control=-1;return true;
        }
        auto& ch=g->stations[g->row];
        auto a=guideAccount(g);
        auto move=[this,g,a,&ch](int delta,int offset){
            auto from=std::clamp<int64_t>(g->from+delta,guideNow(),guideNow()+86400*7);
            if(from!=g->from || offset!=g->offset)openGuide(a,from,offset,g->favorites,false,ch.id);
        };
        if(keys&Options){g->control=-1;guideOptions(g);return true;}
        if(g->control>=0){
            auto& focus=g->control;
            bool tools=focus>=3;
            if(keys&Down){focus=tools?0:-1;return true;}
            if(keys&Up){if(!tools)focus=3;return true;}
            if(keys&Left){focus=std::max(tools?3:0,focus-1);return true;}
            if(keys&Right){focus=std::min(tools?9:2,focus+1);return true;}
            if(tools && (keys&Cross)){
                int tab=std::exchange(focus,-1);
                if(tab==4)tvList(a,TvList::Now,"On now");
                else if(tab==5)tvList(a,TvList::Recordings,"Recordings");
                else if(tab==6)tvList(a,TvList::Entertainment,"Movies and shows");
                else if(tab==7)tvList(a,TvList::Sports,"Sports");
                else if(tab==8 || tab==9)guideOptions(g,tab==8);
                return true;
            }
        }
        if(keys&Triangle){move(int(guideNow()-g->from),g->offset);return true;}
        if(keys&(L1|R1)){move((keys&L1)?-Guide::span:Guide::span,g->offset);return true;}
        if(keys&(L2|R2)){move((keys&L2)?-86400:86400,g->offset);return true;}
        if(keys&(Up|Down)){
            int next=g->row+((keys&Up)?-1:1);
            if(next<0){g->control=0;return true;}
            if(size_t(next)>=g->stations.size()){if(g->more)move(0,g->offset+16);return true;}
            int64_t anchor=g->col<0?g->from:std::max(g->from,ch.shows[g->col].start);
            g->row=next;if(g->col>=0)g->nearest(anchor);
        }else if(keys&Left){
            if(g->col<0)openDrawer();else --g->col;
        }else if(keys&Right){
            if(g->col+1<int(ch.shows.size()))++g->col;else move(Guide::span,g->offset);
        }else if(keys&Cross){
            string auth;
            if(!a.read(auth)){g->notice="Account changed. Refresh the guide.";return true;}
            const auto now=std::time(nullptr);
            const auto* selected=g->col<0?nullptr:&ch.shows[g->col];
            if(selected && selected->end<=now){g->notice="Program ended. Refresh the guide.";return true;}
            const bool future=selected && selected->start>now;
            if(!selected)for(auto& on:ch.shows)if(on.start<=now && on.end>now){selected=&on;break;}
            Guide::Program empty;
            const auto& v=selected?*selected:empty;
            int action=std::exchange(g->control,-1);
            if(action==1){
                if(v.id.empty()){g->notice="No program available to record.";return true;}
                if(!v.timer.empty())tvCancel(a,v.timer,v.title,false);
                else tvRecord(a,ch.id,v.id,v.title,false);
                return true;
            }
            if(action==0 && !future){
                tvProgram(a,ch.id,ch.name,v.title,v.id,v.timer,v.series,v.info,v.rating,v.repeat,true,true);
                return true;
            }
            tvProgram(a,ch.id,ch.name,v.title,v.id,v.timer,v.series,v.info,v.rating,v.repeat,!future);
            if(selected)page.hint=ch.name+"   "+Guide::label(v.start,g->clock)+" – "+Guide::label(v.end,g->clock)+"   "+v.episode;
        }
        return true;
    }
