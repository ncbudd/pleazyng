// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside App after the shared game view and sound queue.
    TextBox computer,steamApp;
    ComboBox streamSize;
    std::shared_ptr<PlzDirect> pendingPair;
    void cancelPair() {
        if(pendingPair)plz_direct_cancel(pendingPair.get());
        pendingPair.reset();
    }
    void directOptions() {
        append(label(L"Connect directly to a PC on your network",21));
        computer.PlaceholderText(L"PC IPv4 address");
        steamApp.PlaceholderText(L"Steam game ID (optional)");
        append(computer);
        if(!streamSize.Items().Size()) {
            for(auto name:{L"1080p • 60 fps",L"1080p • 30 fps",L"4K • 30 fps",L"720p • 60 fps"})
                streamSize.Items().Append(box_value(hstring(name)));
            streamSize.SelectedIndex(0);
        }
        append(streamSize);
        button(L"Moonlight • Connect to Sunshine or GameStream",[this]{pairPC(true);});
        append(steamApp);
        button(L"Steam • Connect to Remote Play",[this]{pairPC(false);});
        append(label(L"Direct pairing is kept until you close Pleazyng. Hold View and Menu to exit a game.",17));
    }
    fire_and_forget pairPC(bool moon) {
        if(game||pendingPair)co_return;
        auto id=++generation;
        try {
            uint64_t app=0;
            if(!moon&&!steamApp.Text().empty()) {
                auto value=to_string(steamApp.Text());
                auto parsed=std::from_chars(value.data(),value.data()+value.size(),app);
                if(parsed.ec!=std::errc{}||parsed.ptr!=value.data()+value.size()||!app) {
                    status.Text(L"Enter a numeric Steam game ID or leave it empty.");co_return;
                }
            }
            auto address=to_string(computer.Text());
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
            clear(L"Select a game");
            button(L"‹  Back",[this]{games();}).Focus(FocusState::Programmatic);
            if(!moon&&app)button(L"Play Steam game "+std::to_wstring(app),[this,pc,app]{startPC(pc,app);});
            for(int i=0;i<count;++i) {
                auto number=apps[i].id;
                button(S(to_hstring(apps[i].name)),[this,pc,number]{startPC(pc,number);});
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
            g->sound=std::make_unique<SoundQueue>();
            if(!g->sound->open())g->sound.reset();
            clear(L"Starting direct game session…");
            showGame(g,id);
            auto mode=streamSize.SelectedIndex();
            runPC(g,app,mode==2?3840:mode==3?1280:1920,mode==2?2160:mode==3?720:1080,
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
            while(game==g) {
                co_await resume_background();
                const uint8_t* bytes=nullptr;
                uint32_t id=0;
                auto n=plz_direct_video(g->direct.get(),&bytes,&id);
                bool ok=false;int w=0,h=0;std::vector<uint8_t> pixels;
                if(!n)co_await resume_after(std::chrono::milliseconds(2));
                else try {
                    if(plz_avc_decode(&g->decoder,bytes,n,1)) {
                        auto f=g->decoder.latest;
                        w=f->width;h=f->height;pixels.resize(size_t(w)*h*4);
                        plz_game_pixels(f,pixels.data(),1);ok=true;
                    }
                }catch(...){}
                co_await ui;
                if(game!=g)co_return;
                if(ok)presentGame(g,w,h,pixels);
                if(n)plz_direct_complete(g->direct.get(),id,ok);
            }
        }catch(...) {if(game==g)endGame(L"Could not present the game video.");}
    }
