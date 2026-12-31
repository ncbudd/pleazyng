// SPDX-License-Identifier: GPL-3.0-or-later
// Included by Hub. The input model and renderer share the same page and cursor.
    bool firstRun=false;
    void welcome(){
        show("Welcome to Pleazyng","Your movies, shows and music on the big screen. Connect a library to begin.",true,Route::Setup);
        auto choice=[this](string kind,string title,string description,Action open){
            add(title,description,"",std::move(open));
            page.rows.back().kind=std::move(kind);
        };
        for(string id:{"plex","jellyfin","emby"}){
            auto p=evo_provider_find(id.c_str());
            if(!p || !p->id || id!=p->id || !p->is_configured || !p->name)continue;
            if(id=="plex"){
                choice("plex","Plex","Sign in with a code or your phone’s camera",[this,p]{chooseConnector(p);});
                if(!p->is_signed_in || !p->is_signed_in())
                    choice("address","Plex server by address","For a server you reach without a Plex account",
                           [this,p]{plexAddress(p);});
            }else choice("server",id=="jellyfin"?"Connect to Jellyfin":"Connect to Emby",
                         "Server address, then your name and password",[this,p]{chooseConnector(p);});
        }
        choice("files","Files on this TV or your network","Folders, USB drives and shared folders",[this]{
            shelf("Files",false,true);
            add("Remote libraries","Browse a remote catalog","",[this]{remote();});
        });
        choice("music","Music","",[this]{musicHome();});
        choice("radio","Podcasts","",[this]{podcasts();});
        choice("live","Live TV","",[this]{liveSources();});
        choice("game","Games","",[this]{streaming();});
        choice("private","Private connections","",[this]{privateConnection();});
        choice("other","Other services","Streaming, live TV, books and remote libraries",[this]{connectors();});
        choice("skip","Continue without a server","You can add a connection later in Settings",[this]{
            firstRun=false;save();selectDestination(tabIndex("discover"),true);
        });
        choice("privacy","Privacy policy","",[this]{
            legalDocument("Privacy policy","/app0/assets/licenses/pleazyng/PRIVACY.md");
        });
    }
    void settingsRoot(){
        activeProfileAction([this]{settingsMenu();});
    }
    void playerPreferences(){
        if(auto sm=Application::getInstance().getScreenManager())sm->navigateTo(ScreenId::Settings);
        else page.hint="Player settings are unavailable.";
    }
    void settingsMenu(){
        show("Settings","Choose a category",true,Route::Settings);
        // Keep this order synchronized with NgSettingsCategory in ng_settings.dart.
        add("Profiles","Switch profiles, manage names and PINs",profileStore.active()?profileStore.active()->name:"",[this]{profileMenu();});
        add("Servers","Add a connection, manage sources and test connectivity",std::to_string(connected(false).size()),[this]{connectors();});
        add("Playback","Dolby Vision, motion smoothing and display output",autoFel?"Automatic":"Manual",[this]{playbackSettings();});
        add("Audio and subtitles","Audio output, tracks, language and subtitle presentation","",[this]{playerOptions(true);});
        add("Home and sidebar","Startup destination, visible rows and library order","",[this]{
            show("Home and sidebar","Personalize your starting screen");
            add("Startup section","Choose where Pleazyng opens",destinations.rows[tabIndex(startup)].label,[this]{startupMenu();});
            add("Sidebar shortcuts","Move destinations under More","",[this]{sidebarMenu();});
            add("Home layout","Show, hide and reorder shelves","",[this]{customizeHome();});
            if(!dashboard)beginFeed();
            add("Library layout","Order and hide library shortcuts","",[this]{libraryLayout();});
            add("Group by server","Group the libraries in the navigation menu",groupByServer?"On":"Off",[this]{
                groupByServer=!groupByServer;
                if(!save())groupByServer=!groupByServer;
                page.rows[page.pos].badge=groupByServer?"On":"Off";
            });
        });
        add("Appearance","Posters, clock, accessibility and focus",plztv::textSizeName(appearance.textSize),[this]{appearanceMenu();});
        add("Remote and buttons","Controller navigation and shortcuts","",[this]{
            show("Remote and buttons","DualSense controls");
            add("Square","Open or close the navigation menu","",[this]{openDrawer();});
            add("Home shortcuts","Change or reset the four buttons on Home","",[this]{homeButtonMenu();});
            add("Search from Home","Open the TV keyboard","",[this]{search();});
            add("Options","Manage a selected title or filter the current library","",[this]{help();});
            add("Multiview","Switch panes, move a picture and mix audio","",[this]{paneMenu();});
            add("Player settings","Adjust playback controls","",[this]{playerPreferences();});
            add("Companion remote","Control this console from another device","",[this]{companionSettings();});
        });
        add("Live TV","Manage sources, schedules and recordings","",[this]{liveSources();});
        add("Downloads","Manage saved copies, rules and active transfers",std::to_string(downloads.rules.size()),[this]{
            show("Downloads","Offline files and subscriptions");
            add("Download queue","Active rules and pending downloads",downloads.active?"Active":"Idle",[this]{downloadQueue();});
            add("Saved downloads","Browse files stored on this console","",[this]{destinations.rows[tabIndex("downloads")].choose();});
            add("Sync playback","Review offline progress and send it to the original account","",[this]{offlineMenu();});
            add("Automatic downloads","Manage subscriptions and run a check","",[this]{downloadRules();});
        });
        add("Services","Accounts, private connections and streaming services","",[this]{
            show("Services","Choose a service");
            add("Pleazyng account","Account and lifetime access","",[this]{account();});
            add("Private connection","Use a saved phone route on this console","",[this]{privateConnection();});
            add("Seerr","Connect a request server","",[this]{seerr();});
            add("Watch Together","Rooms and relay settings","",[this]{partyMenu();});
            add("Games","Moonlight and Steam Remote Play","",[this]{streaming();});
            add("Remote libraries","Connect a book or audiobook catalog","",[this]{remote();});
        });
        add("Parental controls","Rating limits, unrated content and channel locks",parentalEnabled?"On":"Off",[this]{parentalSettings();});
        add("Language","Choose the display language",appLanguage,[this]{languageMenu();});
        add("Notifications","Review automatic downloads, recordings and activity","",[this]{
            show("Notifications","Activity on this console");
            add("Automatic downloads",downloads.note.empty()?"Review download status":downloads.note,"",[this]{downloadRules();});
            add("Recordings","Review recording status",recorder.active()?"Recording":"",[this]{recordingMenu();});
            add("Activity log","Review recent activity","",[this]{activityLog();});
        });
        add("System","Player preferences, backup and reset","",[this]{
            show("System","Manage preferences on this console");
            add("Player settings","Display, audio, controls and subtitles","",[this]{playerPreferences();});
            add("Settings backup","Export or restore portable preferences on USB","",[this]{settingsBackup();});
            add("Restore default settings","Reset native and embedded player preferences","",[this]{restoreSettings();});
        });
        add("Help","Guides, activity log and problem reports","",[this]{help();});
        add("About","Application version, diagnostics, privacy and licenses","PS5",[this]{about();});
    }
    void searchEditor(string text={},bool remember=true){
        show("Search","Search connected servers and this console",remember,Route::Search);
        page.queryText=std::move(text);
        for(const auto& q:recentQueries)add(q,"Search again","",[this,q]{submitSearch(q,true);},{},nullptr,"Query");
        add("System keyboard","Enter text in your preferred language","",[this]{systemSearch();});
        if(!recentQueries.empty())add("Recent searches","Manage or clear saved searches","",[this]{historyMenu();});
        add("Connectors","Add a source to search","",[this]{connectors();});
    }
    void submitSearch(string query,bool split){
        if(query.find_first_not_of(" \t\r\n")==string::npos){page.hint="Enter a title to search.";return;}
        const int key=page.key;
        if(page.route==Route::SearchResults && !history.empty() && history.back().route==Route::Search)back();
        page.queryText=query;
        runSearch(std::move(query));
        if(page.route==Route::SearchResults && page.browse){
            page.key=key;page.queryText=page.browse->query;
            page.splitSearch=split;page.keyboard=false;
        }
    }
    void systemSearch(){
        prompt("Search servers, local libraries and recent items",[this](string q){
            submitSearch(std::move(q),false);
        });
    }
    bool sectionInput(uint32_t keys){
        if(page.route==Route::Setup && !overlay && !page.rows.empty()){
            int policy=int(page.rows.size())-1;
            if(page.pos==policy){
                if(keys&(PadButtons::Left|PadButtons::Up)){page.pos=page.listFocus;return true;}
            }else{
                if(keys&PadButtons::Right){page.listFocus=page.pos;page.pos=policy;return true;}
                if((keys&PadButtons::Down) && page.pos==policy-1)page.listFocus=page.pos;
            }
        }
        if(page.listStart>0 && !overlay){
            int n=int(page.rows.size()),split=page.listStart;
            bool horizontal=page.transferList || !page.downloadsDir.empty() || page.historyTab>=0;
            if(page.historyTab>=0 && page.pos==split && (keys&PadButtons::Up)){
                page.listFocus=0;page.pos=page.historyTab;return true;
            }
            if(page.pos>=split)page.listFocus=page.pos-split;
            if(horizontal && page.pos<split){
                if(keys&PadButtons::Left){if(page.pos>0)--page.pos;else openDrawer();return true;}
                if(keys&PadButtons::Right){page.pos=std::min(split-1,page.pos+1);return true;}
                if(keys&PadButtons::Down){if(n>split)page.pos=std::min(n-1,split+page.listFocus);return true;}
                if(keys&PadButtons::Up)return true;
            }else if(!horizontal){
                if(page.pos>=split && (keys&PadButtons::Left)){page.pos=0;return true;}
                if(page.pos<split && (keys&PadButtons::Right)){
                    if(n>split)page.pos=std::min(n-1,split+page.listFocus);
                    return true;
                }
            }
        }
        using namespace PadButtons;
        if(page.route==Route::Search || page.splitSearch){
            if(keys&Triangle){systemSearch();return true;}
            if(page.splitSearch && !page.keyboard){
                if(keys&(Left|Circle)){page.keyboard=true;return true;}
                if(keys&Options){browseMenu();return true;}
                if(keys&(L2|R2)){cycleKind(keys&L2?-1:1);return true;}
                if((keys&Right) && !page.rows.empty()){
                    page.splitSearch=false;syncGallery();return true;
                }
                const int last=std::max(0,int(page.rows.size())-1);
                if(keys&Up)page.pos=std::max(0,page.pos-1);
                if(keys&Down)page.pos=std::min(last,page.pos+1);
                if(keys&L1)page.pos=std::max(0,page.pos-6);
                if(keys&R1)page.pos=std::min(last,page.pos+6);
                if(keys&Cross){
                    if(!page.rows.empty()){auto fn=page.rows[page.pos].choose;fn();}
                    else if(page.browse->errors)submitSearch(page.browse->query,true);
                    else page.keyboard=true;
                }
                return true;
            }
            if(!page.keyboard){
                if(keys&(Left|Circle)){page.keyboard=true;return true;}
                if((keys&Options) && page.pos<int(recentQueries.size())){
                    removeRecentQuery(size_t(page.pos));searchEditor(page.queryText,false);
                    page.keyboard=false;return true;
                }
                return false;
            }
            if(keys&Circle)return false;
            auto& k=page.key;
            if(keys&Right){if(k%6==5)page.keyboard=false;else ++k;}
            if(keys&Left){if(k%6==0)openDrawer();else --k;}
            if((keys&Up) && k>=6)k-=6;
            if((keys&Down) && k<36)k+=6;
            if(keys&Options){submitSearch(page.queryText,true);return true;}
            if(keys&Cross){
                auto& q=page.queryText;
                if(k<36 && q.size()<260)q+=plztv::keyboardKeys[k];
                else if(k==36 && q.size()<260)q+=' ';
                else if(k==37 && !q.empty()){
                    size_t i=q.size()-1;
                    while(i && (static_cast<unsigned char>(q[i])&0xc0)==0x80)--i;
                    q.resize(i);
                }else if(k==38)q.clear();
                else if(k==39)systemSearch();
                else if(k==40)page.keyboard=false;
                else if(k==41)submitSearch(q,true);
            }
            return true;
        }
        if(page.route==Route::SearchResults && page.browse && (keys&Left) &&
           (!hasGallery() || page.pos%plztv::GridLayout(appearance.scale()).columns==0)){
            page.splitSearch=true;page.keyboard=true;page.queryText=page.browse->query;
            return true;
        }
        if(!history.empty() && history.back().route==Route::Settings && (keys&Left) &&
           !page.gallery && !page.homeFeed && !page.details){back();return true;}
        if(page.route==Route::Settings || page.route==Route::Profiles ||
           page.route==Route::Libraries){
            if(keys&Left){openDrawer();return true;}
            if((keys&Right) && size_t(page.pos)<page.rows.size()){
                Action fn=page.rows[page.pos].choose;fn();return true;
            }
        }
        return false;
    }

    bool panelView(plztv::Panel& out)const{
        if(!visible || busy || game.live() || pairing.provider || sensitive || !privatePairCode.empty() ||
           page.details || page.homeFeed || hasGallery() || rail() || page.route==Route::Report ||
           (reading && !toolsOpen) || mosaic.active)return false;
        out={};
        out.title=page.title;out.hint=page.hint;
        if(page.outputSheet){
            out.outputSheet=true;out.total=int(page.rows.size());
            int count=appearance.textSize?9:12;
            out.first=std::clamp(page.pos-count/2,0,std::max(0,out.total-count));
            for(int i=out.first;i<std::min(out.total,out.first+count);++i){
                auto &r=page.rows[i];
                out.rows.push_back({r.label,r.detail,r.kind,i==page.pos});
            }
            if(!appearance.still && page.sheetOpened!=HomeClock::time_point{}){
                float t=std::clamp(std::chrono::duration<float>(HomeClock::now()-page.sheetOpened).count()*4,0.f,1.f);
                // NgKit.ease is Cubic(0.2, 0, 0, 1). Invert the x-coordinate.
                float low=0,high=1;
                for(int i=0;i<14;i++){
                    float k=(low+high)*.5f;
                    if(.6f*k*(1-k)*(1-k)+k*k*k<t)low=k;else high=k;
                }
                out.sheetProgress=t>=1?1:low*low*(3-2*low);
            }
            return true;
        }
        if(page.route==Route::Setup && page.rows.size()>1){
            out.setup=true;
            out.total=int(page.rows.size())-1;
            out.policy=page.pos==out.total;
            out.key=out.policy?page.listFocus:page.pos;
            out.query=page.rows.back().label;
            std::time_t now=std::time(nullptr);std::tm local{};
            if(appearance.clock && localtime_r(&now,&local))out.clock=plztv::formatClock(local,appearance.clockFormat);
            float available=728;
            for(int i=out.key;i>=0;i--){
                available-=page.rows[i].detail.empty()?67.2f:76.8f;
                if(available<0){out.first=i+1;break;}
            }
            for(int i=out.first;i<out.total;i++){
                const auto &row=page.rows[i];
                out.rows.push_back({row.label,row.detail,row.kind,i==page.pos});
            }
            const auto &kind=page.rows[out.key].kind;
            auto step=[&](string value){out.steps.push_back(i18n::text(value,appLanguage));};
            if(kind=="plex"){
                out.heading="With Plex, what happens next";
                step("Sign in with a code or your phone");
                step("Pick the server to watch from");
                step("Choose a library");
            }else if(kind=="address"){
                out.heading="With a server address, what happens next";
                step("Enter the HTTPS server address");
                step("Add an access token if the server asks");
                step("Choose a library");
            }else if(kind=="server"){
                out.heading="With Jellyfin or Emby, what happens next";
                step("Type the server address");
                step("Sign in with your name and password, or Quick Connect");
                step("Choose a library");
            }else if(kind=="files"){
                out.heading="With files, what happens next";
                step("Choose a folder, USB drive or remote library");
                step("Select a file to open");
            }
            out.heading=i18n::text(out.heading,appLanguage);
            return true;
        }
        if(page.listStart>0 && size_t(page.listStart)<=page.rows.size()){
            out.queue=page.transferList;out.downloads=out.queue || !page.downloadsDir.empty();
            out.total=int(page.rows.size())-page.listStart;
            out.historyTab=page.historyTab;out.historyTabs=page.historyTabs;
            out.historyCount=page.historyCount;
            if(page.historyTab>=0 && appearance.clock){
                std::time_t now=std::time(nullptr);std::tm local{};
                if(localtime_r(&now,&local))out.clock=plztv::formatClock(local,appearance.clockFormat);
            }
            int count=appearance.textSize?6:page.historyTab>=0?9:out.downloads?8:10;
            out.first=std::clamp(page.pos-page.listStart-count/2,0,std::max(0,out.total-count));
            if(page.historyImages)page.historyImages(out);
            for(int i=0;i<page.listStart;i++){
                const auto& r=page.rows[i];
                out.actions.push_back({r.label,r.detail,r.badge,i==page.pos});
                if(i==page.pos)out.heading=r.detail;
            }
            for(int i=out.first;i<std::min(out.first+count,out.total);++i){
                const auto& r=page.rows[i+page.listStart];
                out.rows.push_back({r.label,r.detail,r.badge,i+page.listStart==page.pos});
                if(out.queue && !i && downloads.active && downloader){
                    out.percent=downloader->transferPercent;
                    out.rows.back().description=out.percent<0?downloader->loading:"Saving to Downloads";
                    if(out.percent>=0)out.rows.back().badge=std::to_string(out.percent)+"%";
                }
            }
            return true;
        }
        out.search=page.route==Route::Search || page.splitSearch;
        out.keyboard=page.keyboard;out.key=page.key;out.query=page.queryText;
        const Page* categories=page.route==Route::Settings?&page:
            (!history.empty() && history.back().route==Route::Settings?&history.back():nullptr);
        out.settings=categories==&page;
        if(categories){
            for(size_t i=0;i<categories->rows.size();i++){
                const auto& r=categories->rows[i];
                out.sections.push_back({r.label,r.detail,r.badge,int(i)==categories->pos});
            }
            if(out.settings && size_t(page.pos)<page.rows.size()){
                const auto& row=page.rows[page.pos];
                out.heading=row.label;out.hint=row.detail;
            }
        }else if(out.search){
            out.heading=i18n::text("Recent searches",appLanguage);
            if(page.splitSearch){
                out.hint=page.browse->errors?"Some servers could not be reached. Options opens retry and filters.":
                    std::to_string(page.rows.size())+" results   ·   "+page.browse->summary;
                if(!page.keyboard)out.heading=catalogList?"Left   Edit      Right   List      Options   Filter":"Left   Edit      Right   Grid      Options   Filter";
            }
        }else if(size_t(page.pos)<page.rows.size()){
            out.heading=page.rows[page.pos].label;
        }
        out.total=int(page.rows.size());
        const int count=appearance.textSize?6:8;
        out.first=std::clamp(page.pos-count/2,0,std::max(0,out.total-count));
        for(int i=out.first;i<std::min(out.total,out.first+count);++i){
            const auto& r=page.rows[i];
            out.rows.push_back({r.label,r.detail,r.badge,i==page.pos && !(out.search && out.keyboard)});
        }
        return true;
    }
