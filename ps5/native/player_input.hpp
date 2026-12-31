// SPDX-License-Identifier: GPL-3.0-or-later
// Included in the player translation unit inside namespace evo.
struct PlzEngine {
    IPlaybackController *p;
    bool active()const{return p->isActive();}
    std::string key()const{
        const auto& source=p->getSource();
        return source.provider.empty()?p->getCurrentFilePath():source.provider+"/"+source.item_id;
    }
    std::string title()const{
        auto title=p->getSource().title;
        return title.empty() || title.find("://")!=std::string::npos?"Now playing":title;
    }
    bool autoNext()const{
        auto s=Application::getInstance().getSettingsService();
        return s && s->isAutoPlayNextEnabled();
    }
    bool setAutoNext(bool enabled)const{return pleazyng_set_auto_next(enabled);}
    const char *aspect()const{
        return p->getViewMode()==ViewMode::Fit?"Fit":p->getViewMode()==ViewMode::Fill?"Fill":"Stretch";
    }
    void view(bool reset)const{
        if(reset)p->setViewMode(ViewMode::Fit);else p->cycleViewMode();
    }
    double bookmark()const{return pleazyng_bookmark(key().c_str(),-2);}
    bool store(double seconds)const{return pleazyng_bookmark(key().c_str(),seconds)==seconds;}
    bool inRoom()const{return pleazyng_room_bound();}
    bool live()const{return p->isLiveSource();}
    bool busy()const{return p->isScrubbing() || g_pp_pb.seek_discarding;}
    double duration()const{return p->getDurationSeconds();}
    double position()const{return p->getPositionSeconds();}
    void pause()const{p->setPaused(true);}
    void seek(double t)const{p->seekTo(t);}
    int sound()const{return evo_av_get_audio_delay_ms();}
    void setSound(int v)const{evo_av_set_audio_delay_ms(v);}
    int subtitle()const{return prospero_subtitle_delay_ms;}
    void nudge(int v)const{prospero_subtitle_nudge_delay(v);}
    bool passthrough()const{return evo_pt_is_active();}
    int gain()const{return evo_audio_gain_get_boost();}
    void setGain(int v)const{evo_audio_gain_set_boost(v);}
};
static bool plz_player_input(IPlaybackController *p,uint32_t pressed){
    using namespace PadButtons;
    using Tools=plztv::PlaybackTools;
    auto& tools=plztv::playbackTools;
    if(!tools.opened && !(pressed&L3))return false;
    PlzEngine engine{p};
    auto now=NowMs();
    tools.update(engine,now);
    if(pressed&L3)return tools.input(engine,Tools::Toggle,now);
    if(!tools.opened)return false;
    if(pressed&Circle)tools.input(engine,Tools::Back,now);
    else if(pressed&Up)tools.input(engine,Tools::Previous,now);
    else if(pressed&Down)tools.input(engine,Tools::Next,now);
    else if(pressed&Left)tools.input(engine,Tools::Decrease,now);
    else if(pressed&Right)tools.input(engine,Tools::Increase,now);
    else if(pressed&Cross)tools.input(engine,Tools::Select,now);
    else if(pressed&Square)tools.input(engine,Tools::Reset,now);
    return true;
}
