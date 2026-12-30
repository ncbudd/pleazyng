// SPDX-License-Identifier: GPL-3.0-or-later
// An explicit library action binds one seekable Xbox source to one room.
// Socket callbacks post messages to the UI thread. Only that thread controls playback.
    struct Session {
        together::Room room;
        S name,url,title,lastState;
        int64_t duration{},lastPing{},lastPong{},pingId{},lastStatus{},hold{},started{};
        bool create{},connected{},requested{},writing{},prepared{},following{};
        Windows::Networking::Sockets::MessageWebSocket socket;
        Windows::Storage::Streams::DataWriter writer{nullptr};
        std::deque<hstring> outgoing;
    };
    using Party=std::shared_ptr<Session>;
    Party party;
    DispatcherTimer heartbeat;
    TextBlock roomLabel;
    bool choosingRoom{};
    void leaveRoom() {
        heartbeat.Stop();
        roomLabel.Visibility(Visibility::Collapsed);
        auto old=std::move(party);
        if(old)try{old->socket.Close(1000,L"Leaving");}catch(...){}
    }
    void partyError(S reason) {
        leaveRoom();
        if(playing)stop(false);
        status.Text(reason);
    }
    fire_and_forget sendRoom(Party p,JsonObject payload) {
        if(p!=party)co_return;
        try {
            together::check(p->outgoing.size()<12);
            p->outgoing.push_back(payload.Stringify());
            if(p->writing)co_return;
            p->writing=true;
            while(p==party&&!p->outgoing.empty()){
                p->writer.WriteString(p->outgoing.front());
                p->outgoing.pop_front();
                co_await p->writer.StoreAsync();
            }
            p->writing=false;
        }catch(...){if(p==party)partyError(L"Watch Together connection lost.");}
    }
    void tickRoom() {
        auto p=party;
        if(!p)return;
        try {
            auto t=together::now();
            if(t-p->lastPong>15000||(!p->room.revision&&t-p->started>20000)){
                partyError(L"The relay did not answer in time.");return;
            }
            if(!p->connected)return;
            if(t-p->lastPing>=(p->pingId<3?500:5000)||!p->pingId) {
                auto ping=together::msg(L"ping");
                together::put(ping,L"id",++p->pingId);p->lastPing=t;sendRoom(p,ping);
            }
            auto& r=p->room;
            if(!r.revision||!engine||!p->prepared||party!=p)return;
            auto playback=engine.PlaybackSession();
            auto state=playback.PlaybackState();
            bool buffering=state==MediaPlaybackState::Buffering||state==MediaPlaybackState::Opening;
            S player=!r.matched?L"idle":buffering?L"buffering":L"ready";
            if(player!=p->lastState||t-p->lastStatus>=10000) {
                p->lastStatus=t;p->lastState=player;
                sendRoom(p,r.status(player,p->duration));
            }
            if(!r.matched||buffering||t<p->hold||party!=p)return;
            auto here=position()/10000;
            bool running=state==MediaPlaybackState::Playing;
            bool shouldPlay=r.phase==L"playing"&&t+r.shift>=r.at;
            auto drift=std::abs(here-r.target(t));
            // Commands come only from the host's transport. Guests follow snapshots.
            if(!p->following && r.host && r.phase!=L"waiting" && t+r.shift>=r.at && (running!=shouldPlay||drift>1600)) {
                auto control=together::msg(running==shouldPlay?L"seek":running?L"play":L"pause");
                if(!running||running==shouldPlay)together::put(control,L"positionMs",std::clamp<int64_t>(here,0,r.length));
                p->hold=t+1000;sendRoom(p,control);return;
            }
            if(!shouldPlay&&running)engine.Pause();
            if(drift>650) {playback.Position(TimeSpan{10000*r.target(t)});p->hold=t+800;}
            if(playback.PlaybackRate()!=r.rate)playback.PlaybackRate(r.rate);
            if(shouldPlay&&!running)engine.Play();
            if(r.phase!=L"playing"||shouldPlay)p->following=false;
        }catch(...){if(p==party)partyError(L"Could not synchronize this source.");}
    }
    void receiveRoom(Party p,hstring data) {
        if(p!=party)return;
        try {
            auto t=together::now();
            auto m=JsonObject::Parse(data);auto kind=str(m,L"type");
            auto& r=p->room;
            if(kind==L"pong") {
                if(together::number(m,L"id")!=p->pingId||t-p->lastPing>1500)return;
                p->lastPong=t;r.shift=together::number(m,L"serverTime")-(t+p->lastPing)/2;
                if(!p->requested) {
                    p->requested=true;
                    auto hello=together::msg(p->create?L"create":L"join");
                    if(!p->create)hello.SetNamedValue(L"code",JsonValue::CreateStringValue(r.code));
                    hello.SetNamedValue(L"name",JsonValue::CreateStringValue(p->name));
                    hello.SetNamedValue(L"client",JsonValue::CreateStringValue(L"Pleazyng-Xbox/1"));
                    sendRoom(p,hello);
                }
                return;
            }
            if(kind==L"closed"||kind==L"error"){partyError(L"Room closed or request declined. Check the code and reconnect.");return;}
            bool joined=kind==L"joined";
            if(!joined&&kind!=L"room")return;
            if(!p->requested||joined!=(!r.revision))return;
            bool wasMatched=r.matched;
            if(!r.accept(m,joined,p->title,p->duration))return;
            roomLabel.Text(L"  "+r.code+L"   •   "+std::to_wstring(r.count)+
                (r.host?L" connected   •   Hosting  ":L" connected   •   Following  "));
            if(joined&&p->create) {
                together::check(r.host);
                sendRoom(p,together::describe(p->title,p->duration,position()/10000));
                return;
            }
            if(!r.matched){if(wasMatched)partyError(L"The host cleared the title.");return;}
            if(!wasMatched){p->lastState.clear();p->hold=t+750;}
            p->following=true;
            if(p->prepared&&engine) {
                auto session=engine.PlaybackSession();
                if(r.phase!=L"playing"||t+r.shift<r.at)engine.Pause();
                if(std::abs(position()/10000-r.target(t))>650)session.Position(TimeSpan{r.target(t)*10000});
                if(r.phase==L"playing"&&t+r.shift>=r.at)engine.Play();
                p->hold=t+500;
            }
        }catch(...){if(p==party)partyError(L"Room or media mismatch. Choose the same title and edition as the host.");}
    }
    fire_and_forget connectRoom(Party p) {
        using namespace Windows::Networking::Sockets;
        try {
            auto playback=engine.PlaybackSession();
            p->duration=playback.NaturalDuration().count()/10000;
            together::check(p->duration>0&&p->duration<=604800000&&playback.CanSeek());
            p->prepared=true;
            if(p->connected){p->following=true;p->hold=together::now()+750;co_return;}
            auto dispatch=root.Dispatcher();
            auto weak=std::weak_ptr<Session>(p);
            p->socket.Control().MessageType(SocketMessageType::Utf8);
            p->socket.Control().MaxMessageSize(65536);
            p->socket.MessageReceived([this,weak,dispatch](auto const&,MessageWebSocketMessageReceivedEventArgs const& args){
                hstring data;
                try {
                    auto reader=args.GetDataReader();
                    if(args.MessageType()==SocketMessageType::Utf8&&reader.UnconsumedBufferLength()<=65536)
                        data=reader.ReadString(reader.UnconsumedBufferLength());
                }catch(...){}
                try {dispatch.RunAsync(CoreDispatcherPriority::Normal,[this,weak,data]{
                    if(auto active=weak.lock())receiveRoom(active,data);
                });}catch(...){}
            });
            p->socket.Closed([this,weak,dispatch](auto const&,auto const&){
                try {dispatch.RunAsync(CoreDispatcherPriority::Normal,[this,weak]{
                    if(auto active=weak.lock();active&&party==active)partyError(L"Watch Together disconnected.");
                });}catch(...){}
            });
            roomLabel.Visibility(Visibility::Visible);roomLabel.Text(L"  Connecting to Watch Together…  ");
            p->started=p->lastPong=together::now();heartbeat.Start();
            co_await p->socket.ConnectAsync(Uri(p->url));
            if(p!=party)co_return;
            p->writer=Windows::Storage::Streams::DataWriter(p->socket.OutputStream());
            p->connected=true;tickRoom();
        }catch(...){if(p==party)partyError(L"Watch Together needs a reachable relay and seekable media.");}
    }
    void roomSetup(Entry e) {
        ++generation;
        choosingRoom=true;
        clear(L"Watch Together   •   "+e.title);
        button(L"‹  Back",[this]{back();}).Focus(FocusState::Programmatic);
        append(label(L"Each viewer opens their own copy of the same title. The public Open Watch Party relay receives your display name and playback state. Hosting also shares this title and its duration. B leaves the room.",19));
        TextBox name,code;
        name.PlaceholderText(L"Display name");name.MaxLength(32);append(name);
        code.PlaceholderText(L"Six-character room code to join");code.MaxLength(10);append(code);
        auto start=[this,e,name,code](S endpoint){
            try {
                auto p=std::make_shared<Session>();
                p->name=name.Text();p->title=e.title;p->create=!endpoint.empty();
                together::check(!p->name.empty()&&p->name.find_first_not_of(L" \t")!=S::npos);
                if(!p->create){p->room.code=together::normalize(S(code.Text()));endpoint=together::endpoint(p->room.code);}
                else together::describe(e.title,1,0);
                p->url=endpoint;
                leaveRoom();party=p;
                clear(L"Opening media…");
                button(L"Cancel",[this]{back();}).Focus(FocusState::Programmatic);
                open(e,false);
            }catch(...){status.Text(L"Check your name and the room code.");}
        };
        button(L"Join room",[start]{start(L"");});
        button(L"Host   •   North America",[start]{start(L"wss://na.relay.openwatch.party/v1/ws");});
        button(L"Host   •   Europe",[start]{start(L"wss://eu.relay.openwatch.party/v1/ws");});
        button(L"Host   •   Asia",[start]{start(L"wss://asia.relay.openwatch.party/v1/ws");});
    }
