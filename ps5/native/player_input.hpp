// SPDX-License-Identifier: GPL-3.0-or-later
// Included in the player translation unit inside namespace evo.
struct PlzEngine {
    IPlaybackController *p;
    bool music()const{return p->isMusicMode();}
    plztv::LyricView lyrics()const{
        const auto& source=p->getSource();
        return pleazyng_lyrics(source.provider,source.provider.empty()?p->getCurrentFilePath():source.item_id);
    }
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
    bool reduceMotion()const{return pleazyng_reduce_motion();}
    bool episodeOrQueue()const{
        const auto& src=p->getSource();
        if(provider_has_next(src) || parse_episode(src.title).ok)return true;
        if(src.isProvider())return false;
        const auto& path=p->getCurrentFilePath();
        return !path.empty() && (folder_next(src,path)>=0 ||
               parse_episode(last_component(path.front()=='/'?path:url_path(path))).ok);
    }
    bool hasChapters()const{
        auto meta=Application::getInstance().getMediaMetadataService();
        return meta && meta->getChapterCount()>0;
    }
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
    unsigned track()const{return pleazyng_subtitle_track();}
    inline static std::string draft;
    void editText(const std::string& text)const{
        draft.clear();
        evo_keyboard_open("Edit subtitle",text.c_str(),511,[](const char *value,void*){
            draft=value?value:"";
        },nullptr);
    }
    bool keyboard()const{return evo_keyboard_is_open();}
    void editLanguage(const std::string& lang)const{
        draft.clear();
        evo_keyboard_open("Subtitle language or ISO code",lang.c_str(),40,[](const char *value,void*){
            draft=value?value:"";
        },nullptr);
    }
    std::string languageCode(const std::string& name)const{
        char iso[4]{};
        if(evo_lang_normalize(name.empty()?evo_langpref_subtitle():name.c_str(),iso))return iso;
        if(name.size()==3 && name.find_first_not_of("abcdefghijklmnopqrstuvwxyz")==std::string::npos)return name;
        return {};
    }
    plztv::SubtitleUpload target()const{
        const auto& src=p->getSource();
        return pleazyng_upload_target(src.provider,src.item_id);
    }
    std::string serverName()const{
        auto& provider=p->getSource().provider;
        return provider=="plex"?"Plex":provider=="emby"?"Emby":"Jellyfin";
    }
    std::string uploadScope()const{return target().scope;}
    bool upload(const std::string& scope,const std::string& raw,const std::string& language,
                bool forced,bool hearing,const plztv::SubtitleUpload::Receipt& receipt)const{
        return target().send(scope,raw,language,forced,hearing,receipt);
    }
    std::string submittedText()const{return std::move(draft);}
    static bool convert(const plztv::DialogueCue& line,ProsperoSubtitleCue& cue){
        if(!plztv::SubtitleReview::valid(line) || line.text.size()>=sizeof(cue.text))return false;
        cue.start_seconds=line.start;cue.end_seconds=line.end;
        std::copy(line.text.begin(),line.text.end(),cue.text);
        cue.text[line.text.size()]=0;
        return true;
    }
    bool changeLine(int i,const plztv::DialogueCue& line)const{
        ProsperoSubtitleCue cue{};
        return convert(line,cue) && pleazyng_edit_cue(i,&cue);
    }
    bool attach(const plztv::SubtitleReview::Cues& lines)const{
        if(lines.empty() || lines.size()>8192)return false;
        std::vector<ProsperoSubtitleCue> raw(lines.size());
        for(size_t i=0;i<lines.size();i++)if(!convert(lines[i],raw[i]))return false;
        return pleazyng_restore_cues(raw.data(),int(raw.size()));
    }
    plztv::SubtitleStore versions()const{
        const auto& src=p->getSource();
        return pleazyng_subtitles(src.provider,src.item_id.empty()?p->getCurrentFilePath():src.item_id);
    }
    auto revisions()const{return versions().list();}
    std::string readVersion(const std::string& name)const{return pleazyng_read_subtitles(versions(),name);}
    bool writeVersion(const std::string& raw)const{return pleazyng_save_subtitles(versions(),raw);}
    bool deleteVersion(const std::string& name)const{return versions().remove(name);}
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
    int volume()const{return pleazyng_volume();}
    void setVolume(int level)const{pleazyng_set_volume(level);}
    int gain()const{return evo_audio_gain_get_boost();}
    void setGain(int v)const{evo_audio_gain_set_boost(v);}
};
#include "music_input.hpp"
static bool plz_player_input(IPlaybackController *p,uint32_t& pressed){
    using namespace PadButtons;
    using Tools=plztv::PlaybackTools;
    auto& tools=plztv::playbackTools;
    bool song=p->isMusicMode() && !p->isLiveSource();
    auto& panel=plztv::musicPanel;
    if(!song && panel.outputs.visible){
        auto& out=panel.outputs;
        if(pressed&Circle)pleazyng_music_panel(panel,plztv::MusicPanel::CloseOutputs);
        else if(pressed&(Up|Down))out.cursor=std::clamp(out.cursor+(pressed&Up?-1:1),0,std::max(0,out.total-1));
        else if(pressed&Cross)pleazyng_music_panel(panel,plztv::MusicPanel::PickOutput);
        return true;
    }
    if(!song && !tools.opened && !(pressed&L3))return false;
    PlzEngine engine{p};
    auto now=NowMs();
    tools.update(engine,now);
    if(song && (!tools.opened || tools.lyrics))return plz_music_input(engine,pressed,now);
    if(pressed&L3)return tools.input(engine,Tools::Toggle,now);
    if(!tools.opened)return false;
    if(pressed&Circle)tools.input(engine,Tools::Back,now);
    else if(pressed&Up)tools.input(engine,Tools::Previous,now);
    else if(pressed&Down)tools.input(engine,Tools::Next,now);
    else if(pressed&Left)tools.input(engine,Tools::Decrease,now);
    else if(pressed&Right)tools.input(engine,Tools::Increase,now);
    else if(pressed&Cross){
        tools.input(engine,Tools::Select,now);
        // Reuse the player's normal shortcuts, including modal navigation,
        // chapter checks and statistics state owned by PlayerScreen.
        switch(tools.redirect){
        case Tools::Speakers:
            if(!song){
                panel.videoRef="evo://"+engine.key();panel.videoTitle=engine.title();
                panel.videoText=plztv::castText(engine);
            }
            pleazyng_music_panel(plztv::musicPanel,plztv::MusicPanel::OpenOutputs);return true;
        case Tools::Scene:{
            auto& m=plztv::musicPanel;
            pleazyng_music_panel(m,plztv::MusicPanel::RestoreScene);
            m.visualizer.open(now);return true;
        }
        case Tools::AudioTracks:pressed=R2;return false;
        case Tools::SubtitleTracks:pressed=Down;return false;
        case Tools::Chapters:pressed=R3;return false;
        case Tools::Information:pressed=Square;return false;
        case Tools::Statistics:pressed=Options;return false;
        }
    }
    else if(pressed&Square)tools.input(engine,Tools::Reset,now);
    return true;
}
