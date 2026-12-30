// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside App. Independent, bounded polls keep audio and input moving
// while the gateway waits for a new video frame. Keys never enter the URL.
    struct SoundQueue {
        com_ptr<IXAudio2> xa;
        IXAudio2MasteringVoice *output{};
        IXAudio2SourceVoice *input{};
        uint8_t clips[3][19200]{};
        unsigned slot{};
        bool open(unsigned channels=2) {
            if(channels!=2&&channels!=4&&channels!=6&&channels!=8)return false;
            WAVEFORMATEXTENSIBLE wave{};
            auto &format=wave.Format;
            format.wFormatTag=channels==2?WAVE_FORMAT_PCM:WAVE_FORMAT_EXTENSIBLE;
            format.nSamplesPerSec=48000;format.nChannels=WORD(channels);
            format.wBitsPerSample=16;format.nBlockAlign=WORD(channels*2);
            format.nAvgBytesPerSec=format.nSamplesPerSec*format.nBlockAlign;
            if(channels>2) {
                format.cbSize=sizeof(wave)-sizeof(format);
                wave.Samples.wValidBitsPerSample=16;
                // PCM order FL FR FC LFE BL BR [SL SR].
                wave.dwChannelMask=channels==4?0x33:channels==6?0x3f:0x63f;
                wave.SubFormat=GUID{1,0,0x10,{0x80,0,0,0xaa,0,0x38,0x9b,0x71}};
            }
            return SUCCEEDED(XAudio2Create(xa.put())) &&
                   SUCCEEDED(xa->CreateMasteringVoice(&output)) &&
                   SUCCEEDED(xa->CreateSourceVoice(&input,&format)) &&
                   SUCCEEDED(input->Start());
        }
        void play(uint8_t const *pcm,unsigned size=19200) {
            XAUDIO2_VOICE_STATE state{};
            input->GetState(&state,XAUDIO2_VOICE_NOSAMPLESPLAYED);
            if(state.BuffersQueued>=3||size>sizeof clips[0])return;
            memcpy(clips[slot],pcm,size);
            XAUDIO2_BUFFER buffer{};
            buffer.AudioBytes=size;buffer.pAudioData=clips[slot];
            if(SUCCEEDED(input->SubmitSourceBuffer(&buffer)))slot=(slot+1)%3;
        }
        ~SoundQueue() {
            if(input)input->DestroyVoice();
            if(output)output->DestroyVoice();
        }
    };
    struct Seat {
        Windows::Gaming::Input::Gamepad pad{nullptr};
        Windows::Gaming::Input::GamepadVibration motors{};
        std::chrono::steady_clock::time_point until[2]{};
        void reset() {
            if(pad)try {pad.Vibration(Windows::Gaming::Input::GamepadVibration{});}catch(...) {}
            pad=nullptr;motors={};until[0]=until[1]={};
        }
        void feedback(PlzDirect *pc,unsigned seat) {
            int64_t rumble[8]{};
            int changed=plz_direct_feedback(pc,seat,rumble);
            auto now=std::chrono::steady_clock::now();
            bool update=false;
            for(int i=0;i<2;++i) {
                int at=i*3+1;
                bool fresh=(changed&(1<<i))!=0;
                if(!fresh&&(until[i]==std::chrono::steady_clock::time_point{}||now<until[i]))continue;
                auto duration=fresh?std::clamp<int64_t>(rumble[at+2],0,1000):0;
                double a=duration?rumble[at]/65535.0:0,b=duration?rumble[at+1]/65535.0:0;
                if(i){motors.LeftTrigger=a;motors.RightTrigger=b;}
                else {motors.LeftMotor=a;motors.RightMotor=b;}
                until[i]=duration?now+std::chrono::milliseconds(duration):std::chrono::steady_clock::time_point{};
                update=true;
            }
            if(update)try {pad.Vibration(motors);}catch(...) {}
        }
    };
    struct RemoteGame {
        Seat players[4];
        unsigned seats=1,channels=2;
        S host,key;
        std::shared_ptr<PlzDirect> direct;
        Image picture;
        DispatcherTimer tick;
        std::unique_ptr<SoundQueue> sound;
        bool analog{},sending{},avc{};
        PlzAVC decoder{};
        ~RemoteGame(){plz_avc_close(&decoder);}
        std::string last;
        std::deque<std::string> events;
    };
    std::shared_ptr<RemoteGame> game;
    TextBox gateway;
    PasswordBox gatewayKey;
    #include "Direct.h"
    void games() {
        cancelPair();
        ++generation;pairing=true;
        clear(L"Game streaming");
        button(L"‹  Back",[this]{home();}).Focus(FocusState::Programmatic);
        directOptions();
        append(label(L"Use the HTTPS address of your paired Pleazyng gateway. Hold View and Menu to end a game.",19));
        gateway.PlaceholderText(L"https://host:port");
        gatewayKey.PlaceholderText(L"Gateway key");
        append(gateway);append(gatewayKey);
        button(L"Moonlight",[this]{launchGame(true);});
        button(L"Steam",[this]{launchGame(false);});
    }
    IAsyncOperation<HttpResponseMessage> gatewayPost(S host,S key,S op,S json) {
        HttpRequestMessage req(HttpMethod::Post(),Uri(host+L"/roku/"+op));
        req.Headers().Authorization(Headers::HttpCredentialsHeaderValue(L"Bearer",key));
        req.Headers().Insert(L"X-Pleazyng-Video",L"720p");
        if(op==L"start")req.Headers().Insert(L"X-Pleazyng-Codec",L"h264");
        req.Content(HttpStringContent(json,Windows::Storage::Streams::UnicodeEncoding::Utf8,L"application/json"));
        auto res=co_await client.SendRequestAsync(req,HttpCompletionOption::ResponseHeadersRead);
        res.EnsureSuccessStatusCode();co_return res;
    }
    IAsyncOperation<Windows::Storage::Streams::IBuffer> bounded(HttpResponseMessage response,unsigned limit,uint64_t recordingId=0) {
        using namespace Windows::Storage::Streams;
        auto input=co_await recordingRead(recordingId,response.Content().ReadAsInputStreamAsync());
        DataWriter output;
        for(;;) {
            auto chunk=co_await recordingRead(recordingId,input.ReadAsync(Buffer(32768),32768,InputStreamOptions::Partial));
            if(!chunk.Length())break;
            if(chunk.Length()>limit-output.UnstoredBufferLength())throw hresult_invalid_argument();
            output.WriteBuffer(chunk);
        }
        co_return output.DetachBuffer();
    }
    fire_and_forget releaseGame(S host,S key) {
        try {co_await gatewayPost(host,key,L"end",L"{}");}catch(...){}
    }
    void endGame(S note) {
        if(!game)return;
        auto previous=std::move(game);
        ++generation;
        for(auto &seat:previous->players)seat.reset();
        if(previous->direct)plz_direct_cancel(previous->direct.get());
        previous->tick.Stop();previous->sound.reset();
        uint32_t index;
        if(root.Children().IndexOf(previous->picture,index))root.Children().RemoveAt(index);
        if(!previous->key.empty())releaseGame(previous->host,previous->key);
        scroll.Visibility(Visibility::Visible);page.IsHitTestVisible(true);
        games();status.Text(note);
    }
    fire_and_forget receiveGame(std::shared_ptr<RemoteGame> g,bool sound) {
        uint64_t last=0;
        try {
            while(game==g) {
                auto reply=co_await gatewayPost(g->host,g->key,sound?L"audio":L"frame",
                    L"{\"after\":"+std::to_wstring(last)+L"}");
                if(game!=g)co_return;
                if(reply.StatusCode()==HttpStatusCode::NoContent)continue;
                auto raw=to_string(reply.Headers().Lookup(sound?L"X-Audio-Sequence":L"X-Frame-Sequence"));
                auto seq=plz_sequence(raw.data(),raw.size());
                auto bytes=co_await bounded(reply,sound?19244:g->avc?PLZ_BATCH_MAX:524288);
                if(game!=g)co_return;
                if(!sound&&g->avc) {
                    apartment_context ui;
                    co_await resume_background();
                    std::vector<uint8_t> pixels;
                    int w=0,h=0;
                    try {
                        if(seq>last&&plz_avc_decode(&g->decoder,bytes.data(),bytes.Length(),seq-last)) {
                            auto f=g->decoder.latest;
                            w=f->width;h=f->height;pixels.resize(size_t(w)*h*4);
                            plz_game_pixels(f,pixels.data(),1);
                        }
                    }catch(...){pixels.clear();}
                    co_await ui;
                    if(game!=g)co_return;
                    if(pixels.empty())throw hresult_invalid_argument();
                    presentGame(g,w,h,pixels);
                    last=seq;continue;
                }
                if(!plz_media(bytes.data(),bytes.Length(),seq,last,sound))throw hresult_invalid_argument();
                if(sound)g->sound->play(bytes.data()+44);
                else {
                    Windows::Storage::Streams::InMemoryRandomAccessStream stream;
                    co_await stream.WriteAsync(bytes);stream.Seek(0);
                    Media::Imaging::BitmapImage image;image.DecodePixelWidth(1280);
                    co_await image.SetSourceAsync(stream);
                    if(game!=g)co_return;
                    g->picture.Source(image);
                }
                last=seq;
            }
        }catch(...){if(game==g)endGame(L"Game stream ended. Check the gateway and paired host.");}
    }
    fire_and_forget sendPad(std::shared_ptr<RemoteGame> g) {
        g->sending=true;
        try {
            while(g==game&&!g->events.empty()) {
                auto next=g->events.front();g->events.pop_front();
                co_await gatewayPost(g->host,g->key,L"input",S(to_hstring(next)));
            }
            g->sending=false;
        }catch(...){if(game==g)endGame(L"Game controller connection failed.");}
    }
    void presentGame(const std::shared_ptr<RemoteGame>& g,int w,int h,const std::vector<uint8_t>& pixels) {
        auto bitmap=g->picture.Source().try_as<Media::Imaging::WriteableBitmap>();
        if(!bitmap||bitmap.PixelWidth()!=w||bitmap.PixelHeight()!=h) {
            bitmap=Media::Imaging::WriteableBitmap(w,h);g->picture.Source(bitmap);
        }
        auto buffer=bitmap.PixelBuffer();
        if(buffer.Capacity()<pixels.size())throw hresult_invalid_argument();
        memcpy(buffer.data(),pixels.data(),pixels.size());bitmap.Invalidate();
    }
    void showGame(const std::shared_ptr<RemoteGame>& g,uint64_t id) {
        g->picture.Stretch(Media::Stretch::Uniform);
        page.IsHitTestVisible(false);scroll.Visibility(Visibility::Collapsed);root.Children().Append(g->picture);
        g->tick.Interval(std::chrono::milliseconds(16));
        g->tick.Tick([this,id](auto const&,auto const&){
            if(id==generation)try {readPad();}catch(...){endGame(L"Game controller unavailable.");}
        });
        g->tick.Start();
    }
    void readPad() {
        auto g=game;
        if(!g)return;
        using namespace Windows::Gaming::Input;
        using B=GamepadButtons;
        auto list=Gamepad::Gamepads();
        if(!list.Size()){endGame(L"Controller disconnected.");return;}
        // Track controller identities, so removing player two never moves
        // players three and four into different virtual controller slots.
        if(g->direct) {
            for(unsigned i=0;i<g->seats;++i) {
                auto &entry=g->players[i];
                uint32_t pos=0;
                if(entry.pad&&!list.IndexOf(entry.pad,pos)) {
                    plz_direct_detach(g->direct.get(),i);entry.reset();
                }
            }
            for(auto const& controller:list) {
                Seat *empty=nullptr;bool owned=false;
                for(unsigned i=0;i<g->seats;++i) {
                    auto &entry=g->players[i];
                    if(entry.pad==controller)owned=true;
                    if(!entry.pad&&!empty)empty=&entry;
                }
                if(!owned&&empty)empty->pad=controller;
            }
        }
        auto maskFor=[](auto const& pad){
            const B buttons[]={B::A,B::B,B::X,B::Y,B::View,B::None,B::Menu,B::LeftThumbstick,B::RightThumbstick,
                B::LeftShoulder,B::RightShoulder,B::DPadUp,B::DPadDown,B::DPadLeft,B::DPadRight};
            unsigned mask=0;
            for(unsigned i=0;i<15;++i)if(uint32_t(pad.Buttons)&uint32_t(buttons[i]))mask|=1u<<i;
            return mask;
        };
        auto closing=[](unsigned mask){return (mask&0x50)==0x50;};
        if(g->direct) {
            auto axis=[](double value){return int16_t(plz_axis(int(32767*value)));};
            for(unsigned i=0;i<g->seats;++i) {
                auto &entry=g->players[i];
                if(!entry.pad)continue;
                auto pad=entry.pad.GetCurrentReading();
                unsigned mask=maskFor(pad);
                if(closing(mask)){endGame(L"Game closed.");return;}
                int16_t axes[]={axis(pad.LeftThumbstickX),axis(-pad.LeftThumbstickY),axis(pad.RightThumbstickX),
                    axis(-pad.RightThumbstickY),axis(pad.LeftTrigger),axis(pad.RightTrigger)};
                plz_direct_seat(g->direct.get(),i,mask,axes);
                entry.feedback(g->direct.get(),i);
            }
            uint8_t samples[960*8*2];
            unsigned bytes=960*g->channels*2;
            if(g->sound&&plz_direct_audio(g->direct.get(),samples,bytes))g->sound->play(samples,bytes);
            return;
        }
        auto pad=list.GetAt(0).GetCurrentReading();
        unsigned mask=maskFor(pad);
        if(closing(mask)){endGame(L"Game closed.");return;}
        char state[160];
        plz_pad(state,mask,g->analog,int(32767*pad.LeftThumbstickX),int(-32767*pad.LeftThumbstickY),
                int(32767*pad.RightThumbstickX),int(-32767*pad.RightThumbstickY),
                int(32767*pad.LeftTrigger),int(32767*pad.RightTrigger));
        if(g->last==state)return;
        if(g->events.size()>=12){endGame(L"Game controller queue stalled.");return;}
        g->last=state;g->events.emplace_back(state);
        if(!g->sending)sendPad(g);
    }
    fire_and_forget launchGame(bool moon) {
        if(game)co_return;
        auto id=++generation;
        try {
            S host(gateway.Text()),key(gatewayKey.Password());gatewayKey.Password(L"");
            if(!host.empty()&&host.back()==L'/')host.pop_back();
            if(!plz_gateway(to_string(hstring(host)).c_str())||!plz_key(to_string(hstring(key)).c_str()))
                throw hresult_invalid_argument();
            clear(L"Starting game…  Press B to cancel.");
            auto reply=co_await gatewayPost(host,key,L"start",moon?L"{\"audio\":true,\"mode\":\"moonlight\"}":
                                                                  L"{\"audio\":true,\"mode\":\"steam\"}");
            auto bytes=co_await bounded(reply,4096);
            auto json=JsonObject::Parse(to_hstring(std::string_view((char*)bytes.data(),bytes.Length())));
            S session=str(json,L"session");
            if(!plz_key(to_string(hstring(session)).c_str()))throw hresult_invalid_argument();
            if(id!=generation){releaseGame(host,session);co_return;}
            game=std::make_shared<RemoteGame>();game->host=host;game->key=session;game->analog=flag(json,L"gamepad");
            game->avc=flag(json,L"h264");
            if(flag(json,L"audio")) {
                game->sound=std::make_unique<SoundQueue>();
                if(!game->sound->open())game->sound.reset();
            }
            showGame(game,id);
            if(game->sound)receiveGame(game,true);
            if(game)receiveGame(game,false);
        }catch(...) {
            if(game&&id==generation)endGame(L"Cannot start this game.");
            else if(id==generation){games();status.Text(L"Check the HTTPS gateway, 64-character key and paired host.");}
        }
    }
