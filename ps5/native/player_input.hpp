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
    bool busy()const{return p->isScrubbing() || g_pp_pb.seek_discarding || plz_frame_busy();}
    bool step(int direction,uint64_t now)const{
        if(p->isMusicMode() || !g_pp_pb.gl_ready || !plz_frame_request(direction,now))return false;
        p->setPaused(true);
        return true;
    }
    int pollStep(uint64_t now)const{return plz_frame_poll(now);}
    double duration()const{return p->getDurationSeconds();}
    double position()const{return p->getPositionSeconds();}
    void pause()const{p->setPaused(true);}
    void seek(double t)const{p->seekTo(t);}
    int sound()const{return evo_av_get_audio_delay_ms();}
    void setSound(int v)const{evo_av_set_audio_delay_ms(v);}
    int subtitle()const{return prospero_subtitle_delay_ms;}
    void nudge(int v)const{prospero_subtitle_nudge_delay(v);}
    bool passthrough()const{return evo_pt_is_active();}
    const std::string& profile()const{return pleazyng_audio_profile();}
    PlzParametric readCorrection()const{return pleazyng_correction();}
    bool saveCorrection(const std::string& owner,const PlzParametric& value)const{
        return pleazyng_save_correction(owner,value);
    }
    void applyCorrection(const PlzParametric& value)const{pleazyng_set_parametric(&value);}
    void readCurve(int *values)const{pleazyng_profile_curve(values,false);}
    bool saveCurve(std::array<int,PLZ_EQ_VALUES>& values)const{return pleazyng_profile_curve(values.data(),true);}
    void applyCurve(const std::array<int,PLZ_EQ_VALUES>& values)const{pleazyng_set_curve(values.data());}
    int zoom()const{return pleazyng_zoom(0);}
    void setZoom(int v)const{pleazyng_zoom(v);}
    bool external()const{return prospero_subtitle_use_external!=0;}
    double scale()const{return external()?prospero_subtitle_time_scale:1.;}
    int cues()const{
        return external() || prospero_embedded_subtitle_stream_index>=0?prospero_subtitle_get_cue_count(0):0;
    }
    plztv::DialogueCue cue(int i)const{
        plztv::DialogueCue c;
        if(i<0)return {};
        if(external()){
            const auto *raw=pleazyng_external_cue(i);
            if(raw)return {raw->start_seconds,raw->end_seconds,raw->text};
        }else if(prospero_embedded_subtitle_stream_index>=0){
            char text[768]={};
            if(prospero_subtitle_get_cue_info(0,i,&c.start,&c.end,text,sizeof text))c.text=text;
        }
        return c;
    }
    void sync(double scale,int delay)const{
        if(external())prospero_subtitle_time_scale=scale;
        nudge(delay-subtitle());
    }
    std::string saveSrt(const std::string& data)const{
        int drive=pleazyng_export_srt(key().c_str(),data.c_str(),data.size());
        return drive<0?"Connect a writable USB drive":"Saved corrected SRT to USB "+std::to_string(drive);
    }
    bool pcm()const{return audio_stream_index>=0 && audio_handle>=1 && !passthrough();}
    int speed()const{return pleazyng_speed();}
    void setSpeed(int v)const{pleazyng_set_speed(v);}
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
