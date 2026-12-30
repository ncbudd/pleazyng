// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside App after the shared game view and sound queue.
    TextBox computer,steamApp;
    ComboBox streamSize,streamCodec,streamPads,streamAudio;
    std::vector<int> directFormats;
    std::shared_ptr<PlzDirect> pendingPair;
    void cancelPair() {
        if(pendingPair)plz_direct_cancel(pendingPair.get());
        pendingPair.reset();
    }
    #include "GameLibrary.h"
    void directOptions() {
        button(L"Saved games   •   Favorites and recent games",[this]{gameFilter=0;gameQuery.Text(L"");savedGames();});
        append(label(L"Connect directly to a PC on your network",21));
        computer.PlaceholderText(L"PC IPv4 address");
        steamApp.PlaceholderText(L"Steam game ID (optional)");
        append(computer);
        if(!streamSize.Items().Size()) {
            streamSize.Header(box_value(L"Resolution and frame rate"));
            for(auto name:{L"1080p • 60 fps",L"1080p • 30 fps",L"4K • 30 fps",L"720p • 60 fps",L"4K • 60 fps"})
                streamSize.Items().Append(box_value(hstring(name)));
            streamSize.SelectedIndex(0);
            streamCodec.Header(box_value(L"SDR video"));
            auto offer=[&](int id,const wchar_t *name){
                if(!plz_game_codec(id))return;
                directFormats.push_back(id);
                streamCodec.Items().Append(box_value(hstring(name)));
            };
            offer(0,L"H.264");offer(1,L"Prefer HEVC");offer(2,L"Prefer AV1");
            streamCodec.SelectedIndex(0);
            streamPads.Header(box_value(L"Controllers"));
            for(int seat=1;seat<=4;++seat)streamPads.Items().Append(box_value(to_hstring(seat)));
            streamPads.SelectedIndex(0);
            streamAudio.Header(box_value(L"Game audio"));
            for(auto name:{L"Stereo",L"Quad",L"5.1 surround",L"7.1 surround"})
                streamAudio.Items().Append(box_value(hstring(name)));
            streamAudio.SelectedIndex(0);
        }
        append(streamSize);append(streamCodec);append(streamPads);append(streamAudio);
        button(L"Moonlight • Connect to Sunshine or GameStream",[this]{pairPC(true);});
        append(steamApp);
        button(L"Steam • Connect to Remote Play",[this]{pairPC(false);});
        steamLabel.PlaceholderText(L"Steam game title for your library");append(steamLabel);
        button(L"Save Steam game on this Xbox",[this]{saveSteamTitle();});
        append(label(L"Direct pairing is kept until you close Pleazyng. Hold View and Menu to exit a game.",17));
    }
    fire_and_forget pairPC(bool moon,PlzGame shortcut={}) {
        if(game||pendingPair)co_return;
        auto id=++generation;
        try {
            openingGame=shortcut;
            uint64_t app=shortcut.app;
            if(!moon&&!shortcut.title[0]&&!steamApp.Text().empty()) {
                auto value=to_string(steamApp.Text());
                auto parsed=std::from_chars(value.data(),value.data()+value.size(),app);
                if(parsed.ec!=std::errc{}||parsed.ptr!=value.data()+value.size()||!app) {
                    status.Text(L"Enter a numeric Steam game ID or leave it empty.");co_return;
                }
            }
            std::string address=shortcut.title[0]?std::string(shortcut.host):to_string(computer.Text());
            auto pc=std::shared_ptr<PlzDirect>(plz_direct_new(address.c_str(),moon),plz_direct_free);
            if(!pc){status.Text(L"Check the PC's IPv4 address.");co_return;}
            pendingPair=pc;
            clear(L"Connecting to your PC");
            button(L"‹  Cancel",[this]{games();}).Focus(FocusState::Programmatic);
            append(label(moon?L"If prompted, enter this PIN on your Sunshine or GameStream host.":
                              L"In Steam open Settings → Remote Play → Pair Steam Link. Enter this PIN.",22));
            append(label(S(to_hstring(plz_direct_pin(pc.get()))),46));
            std::vector<PlzApp> apps(256);
            apartment_context ui;
            co_await resume_background();
            int count=plz_direct_pair(pc.get(),apps.data(),int(apps.size()));
            co_await ui;
            if(generation!=id||pc!=pendingPair)co_return;
            if(count<=0) {
                games();
                status.Text(count==-2?L"Steam PC not found. Enable Remote Play and check the local network.":
                    count==-3?L"No apps are available on this host.":L"Pairing failed or expired. Verify the host and try again.");
                co_return;
            }
            apps.resize(size_t(count));
            if(shortcut.title[0]) {
                if(!moon||std::any_of(apps.begin(),apps.end(),[&](auto const& a){
                        return a.id==app && !strcmp(a.name,shortcut.title);})){
                    startPC(pc,app);co_return;
                }
                openingGame={};
            }
            clear(shortcut.title[0]?L"Saved game changed. Select a current app.":L"Select a game");
            button(L"‹  Back",[this]{games();}).Focus(FocusState::Programmatic);
            if(moon)button(L"Save this PC’s app list",[this,address,apps]{importApps(address,apps);});
            if(!moon&&app)button(L"Play Steam game "+std::to_wstring(app),[this,pc,app,address]{
                plz_game_make(&openingGame,address.c_str(),0,app,"Steam");startPC(pc,app);});
            for(int i=0;i<count;++i) {
                auto number=apps[i].id;
                button(S(to_hstring(apps[i].name)),[this,pc,number,moon,address,a=apps[i]]{
                    openingGame={};
                    if(moon)plz_game_make(&openingGame,address.c_str(),1,number,a.name);
                    startPC(pc,number);
                });
            }
        } catch(...) {if(generation==id){games();status.Text(L"Cannot connect to this PC.");}}
    }
    void startPC(std::shared_ptr<PlzDirect> pc,uint64_t app) {
        if(game||pc!=pendingPair)return;
        pendingPair.reset();
        auto id=++generation;
        try {
            auto g=game=std::make_shared<RemoteGame>();
            g->direct=pc;
            g->seats=std::clamp(streamPads.SelectedIndex()+1,1,4);
            g->channels=2*std::clamp(streamAudio.SelectedIndex()+1,1,4);
            g->sound=std::make_unique<SoundQueue>();
            if(!g->sound->open(g->channels)) {
                g->sound=std::make_unique<SoundQueue>();g->channels=2;
                if(!g->sound->open())g->sound.reset();
            }
            int index=streamCodec.SelectedIndex();
            int format=index>=0&&size_t(index)<directFormats.size()?directFormats[index]:0;
            if(!plz_direct_configure(pc.get(),format,g->seats,g->channels,1)) {
                endGame(L"Could not set up the requested game format.");return;
            }
            clear(L"Starting direct game session…");
            showGame(g,id);
            auto mode=streamSize.SelectedIndex();
            bool uhd=mode==2||mode==4;
            runPC(g,app,uhd?3840:mode==3?1280:1920,uhd?2160:mode==3?720:1080,
                  mode==2||mode==1?30:60);
            receivePC(g);
        }catch(...) {endGame(L"Could not start the game session.");}
    }
    fire_and_forget runPC(std::shared_ptr<RemoteGame> g,uint64_t app,int w,int h,int fps) {
        apartment_context ui;
        co_await resume_background();
        int result=plz_direct_run(g->direct.get(),app,w,h,fps);
        co_await ui;
        if(game==g)endGame(result?L"The PC could not stream this game. Check host settings.":L"Game ended.");
    }
    fire_and_forget receivePC(std::shared_ptr<RemoteGame> g) {
        apartment_context ui;
        try {
            std::vector<uint8_t> pixels;
            int failures=0;
            while(game==g) {
                co_await resume_background();
                const uint8_t* bytes=nullptr;
                uint32_t id=0;
                auto n=plz_direct_video(g->direct.get(),&bytes,&id);
                bool ok=false;int w=0,h=0;
                if(!n)co_await resume_after(std::chrono::milliseconds(2));
                else try {
                    if(plz_game_decode(&g->decoder,bytes,n,plz_direct_codec(g->direct.get()))) {
                        auto f=g->decoder.latest;
                        w=f->width;h=f->height;pixels.resize(size_t(w)*h*4);
                        plz_game_pixels(f,pixels.data(),1);ok=true;
                    }
                }catch(...){}
                co_await ui;
                if(game!=g)co_return;
                if(ok){presentGame(g,w,h,pixels);if(openingGame.title[0])rememberGame();}
                if(n) {
                    plz_direct_complete(g->direct.get(),id,ok);
                    if(ok)failures=0;
                    else if(++failures>=30){endGame(L"Video decoding failed. Try H.264 or a lower frame rate.");co_return;}
                }
            }
        }catch(...) {if(game==g)endGame(L"Could not present the game video.");}
    }
