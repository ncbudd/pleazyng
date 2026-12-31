// SPDX-License-Identifier: GPL-3.0-or-later
// Inside App. Only the UI thread reads playback sessions.
    DispatcherTimer sampleTimer;
    PlzSoak soak{};
    hstring timedReport;
    void beginTiming() {
        soak={};
        soak.session=std::chrono::duration_cast<std::chrono::microseconds>(
            std::chrono::system_clock::now().time_since_epoch()).count();
        timedReport.clear();sampleTimer.Start();
    }
    void endTiming(bool failed) {
        if(!sampleTimer.IsEnabled())return;
        sampleTimer.Stop();
        char json[1024];
        if(plz_soak_json(&soak,json,sizeof json,1,failed))timedReport=to_hstring(json);
    }
    void samplePlayback() {
        samplePlaybackAt(std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count());
    }
    void samplePlaybackAt(int64_t nowMs) {
        PlzSample p{};
        p.at=nowMs;
        try {
            auto read=[&](MediaPlayer const& player,int index) {
                if(!player)return false;
                auto session=player.PlaybackSession();
                p.position[index]=session.Position().count()/10000;
                return session.PlaybackState()==MediaPlaybackState::Playing &&
                       plz_uhd(session.NaturalVideoWidth(),session.NaturalVideoHeight());
            };
            if(grid && tiles.size()==4 && zoom<0) {
                bool all=true,counted=true;
                for(int i=0;i<4;i++) {
                    auto &t=tiles[i];
                    if(t.path==PanePath::convert||!read(t.player,i))all=false;
                    if(!t.active) {counted=false;continue;}
                    const auto stats=t.active->pictures.snapshot();
                    p.timing[i]=stats.timing;
                    p.frames[i]=stats.delivered;
                    p.faults+=stats.missed;
                }
                if(all)p.kind=counted?PLZ_GRID:PLZ_GRID_CLOCK;
            } else if(!grid&&decoder&&!converted&&read(engine,0)) {
                if(nativeAttempt&&modeAccepted)p.kind=PLZ_DV_CLOCK;
                else if(!nativeAttempt) {
                    const auto stats=decoder->pictures.snapshot();
                    p.timing[0]=stats.timing;
                    p.frames[0]=stats.delivered;
                    p.fel=stats.enhanced;
                    p.midpoints=stats.generated;
                    p.faults=stats.missed;
                    if(decoder->motion)p.kind=PLZ_NEURAL;
                    else if(decoder->profile==7)p.kind=PLZ_FEL;
                }
            }
        }catch(...) {p.kind=0;}
        plz_observe(&soak,&p);
    }
