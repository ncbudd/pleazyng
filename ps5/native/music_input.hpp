// SPDX-License-Identifier: GPL-3.0-or-later
// Included after PlzEngine in PlayerScreen. Resolve metadata once per track,
// while the open stream belongs to this playback controller.
static void plz_music_update(PlzEngine& engine){
    using Panel=plztv::MusicPanel;
    auto& m=plztv::musicPanel;
    if(!m.active || m.key!=plztv::playbackTools.key){
        auto scene=m.visualizer;
        m={};m.visualizer=scene;m.active=true;m.key=plztv::playbackTools.key;
        auto tag=[](const char *name)->std::string{
            auto entry=play_fmt?av_dict_get(play_fmt->metadata,name,nullptr,0):nullptr;
            if(!entry || !entry->value)return {};
            std::string s=entry->value;
            return s.size()<=256 && s.find("://")==std::string::npos && s.find_first_of("\r\n")==std::string::npos?s:"";
        };
        m.artist=tag("artist");m.albumTitle=m.album=tag("album");m.title=tag("title");
        if(audio_ctx && audio_ctx->codec_id!=AV_CODEC_ID_NONE){
            m.signal=avcodec_get_name(audio_ctx->codec_id);
            for(auto& c:m.signal)c=char(std::toupper(static_cast<unsigned char>(c)));
            if(audio_ctx->sample_rate>0){
                char rate[48];std::snprintf(rate,sizeof rate," %.1f kHz",audio_ctx->sample_rate/1000.);
                m.signal+=rate;
            }
            int bits=audio_ctx->bits_per_raw_sample;
            if(bits>0)m.signal+=" · "+std::to_string(bits)+" bit";
        }
        auto year=tag("date");
        if(year.size()>=4 && year.find_first_not_of("0123456789")>=4)
            m.album+=(m.album.empty()?"":"  ·  ")+year.substr(0,4);
    }
    m.seconds=engine.position();m.duration=engine.duration();m.paused=engine.p->isPaused();
    pleazyng_music_panel(m,Panel::Refresh);
    if(m.visualizer.visible){
        bool reduced=engine.reduceMotion();
        unsigned packed=pleazyng_meter(!reduced && engine.pcm() && !m.paused);
        m.visualizer.tick(NowMs(),packed,m.paused,reduced);
    }
}
static bool plz_music_input(PlzEngine& engine,uint32_t pressed,uint64_t now){
    using namespace PadButtons;
    using Panel=plztv::MusicPanel;
    using Tools=plztv::PlaybackTools;
    auto& tools=plztv::playbackTools;
    auto& m=plztv::musicPanel;
    auto p=engine.p;
    plz_music_update(engine);
    if(!pressed)return true;
    m.notice.clear();
    if(m.outputs.visible){
        auto& out=m.outputs;
        if(pressed&Circle)pleazyng_music_panel(m,Panel::CloseOutputs);
        else if(pressed&(Up|Down))out.cursor=std::clamp(out.cursor+(pressed&Up?-1:1),0,std::max(0,out.total-1));
        else if(pressed&Cross)pleazyng_music_panel(m,Panel::PickOutput);
        return true;
    }
    if(m.visualizer.visible){
        using V=plztv::Visualizer;
        auto& scene=m.visualizer;
        const auto old=scene.setting();
        if(pressed&Circle){
            if(scene.menu)scene.menu=false;
            else scene.visible=false;
        }else if(!scene.menu){
            if(pressed&(Left|Right))scene.step(pressed&Left?-1:1);
            if(pressed&(Cross|Options))scene.menu=true;
            if(pressed&Square)p->togglePause();
        }else if(pressed&(Up|Down)){
            scene.option=(scene.option+V::Options+(pressed&Up?-1:1))%V::Options;
        }else if(pressed&(Left|Right|Cross)){
            if(scene.option!=V::Return || (pressed&Cross))scene.change(pressed&Left?-1:1);
        }
        if(!scene.visible)pleazyng_meter(0);
        if(old!=scene.setting() && !pleazyng_music_panel(m,Panel::SaveScene))
            m.notice="Could not save visualizer settings";
        return true;
    }
    auto command=[&](Panel::Command kind){
        if(engine.busy() || !pleazyng_music_panel(m,kind)){
            m.notice="Queue action unavailable";return false;
        }
        return true;
    };
    auto play=[&]{
        if(m.button==Panel::Play)p->togglePause();
        else if(m.button==Panel::Previous){
            if(!m.index && m.repeat!=2){
                if(!engine.inRoom() && !engine.busy())engine.seek(0);
            }else command(Panel::Rewind);
        }else if(m.button==Panel::Next){
            if(!m.total){if(!engine.inRoom())p->playNextVideo();}
            else command(Panel::Advance);
        }
    };
    if(auto sheet=tools.lyrics){
        if(pressed&(Circle|L3)){
            tools.lyrics.reset();tools.opened=!m.directLyrics && !(pressed&L3);
            m.directLyrics=false;m.focus=Panel::Controls;m.button=Panel::Words;
        }else if(pressed&(L1|R1|Square)){
            tools.input(engine,pressed&L1?Tools::Decrease:pressed&R1?Tools::Increase:Tools::Reset,now);
            m.notice=Tools::offset(sheet->offset);
        }else if(m.focus==Panel::Transport){
            if((pressed&Right) && m.button==Panel::Next)m.focus=Panel::Lines;
            else if(pressed&(Left|Right))m.move(pressed&Left?-1:1);
            else if(pressed&Cross)play();
            else if(pressed&Up)m.focus=Panel::Follow;
        }else if(m.focus==Panel::Follow){
            if(pressed&Cross)sheet->follow=true;
            if(pressed&(Cross|Down))m.focus=Panel::Lines;
            if(pressed&Left){m.focus=Panel::Transport;m.button=Panel::Play;}
        }else if(pressed&Left){m.focus=Panel::Transport;m.button=Panel::Play;}
        else if(((pressed&Up) && sheet->focus==0) || (pressed&Triangle))m.focus=Panel::Follow;
        else if(pressed&(Up|Down))sheet->move(pressed&Up?-1:1);
        else if(pressed&Cross)tools.input(engine,Tools::Select,now);
        return true;
    }
    if(pressed&L3)return tools.input(engine,Tools::Toggle,now);
    if(m.focus==Panel::List){
        if(pressed&Circle){m.focus=Panel::Controls;m.button=Panel::Queue;}
        else if(pressed&(Up|Down))m.move(pressed&Up?-1:1);
        else if(pressed&L1)command(Panel::Earlier);
        else if(pressed&R1)command(Panel::Later);
        else if(pressed&Square)command(Panel::Remove);
        else if(pressed&Cross){
            if(m.selected==m.index || command(Panel::Jump))m.focus=Panel::Controls;
        }
        return true;
    }
    if(pressed&Circle){
        if(m.focus==Panel::Controls)return false;
        m.focus=Panel::Controls;return true;
    }
    if(m.focus==Panel::Controls && (pressed&Square) && m.cast){
        if(command(Panel::CastPicker))m.notice="Choose a Cast device on your phone";
        return true;
    }
    if(m.focus==Panel::Controls && (pressed&Triangle) && !m.group.empty()){
        command(Panel::ToggleGroup);return true;
    }
    if(m.focus==Panel::Upcoming){
        if((pressed&Up) && m.selected==m.index+1)m.focus=Panel::Controls;
        else if(pressed&(Up|Down))m.move(pressed&Up?-1:1);
        else if((pressed&Cross) && command(Panel::Jump))m.focus=Panel::Controls;
        return true;
    }
    if(m.focus==Panel::Bar){
        if(pressed&(Down|Cross))m.focus=Panel::Controls;
        if(pressed&(Left|Right)){
            if(!tools.canSeek || engine.busy())m.notice="Seeking unavailable";
            else engine.seek(std::clamp(engine.position()+(pressed&Left?-10.:10.),0.,tools.duration));
        }
        return true;
    }
    if(pressed&Up)m.focus=Panel::Bar;
    else if(pressed&Down){
        if(m.index+1<m.total){m.focus=Panel::Upcoming;m.selected=m.index+1;}
    }else if(pressed&(Left|Right))m.move(pressed&Left?-1:1);
    else if(pressed&Cross){
        switch(m.button){
        case Panel::Play:case Panel::Previous:case Panel::Next:play();break;
        case Panel::Queue:m.list();break;
        case Panel::Repeat:command(Panel::CycleRepeat);break;
        case Panel::Shuffle:command(Panel::ChangeShuffle);break;
        case Panel::Words:
            if(tools.input(engine,Tools::Toggle,now)){
                tools.selection=Tools::LyricPanel;
                tools.input(engine,Tools::Select,now);
                m.directLyrics=bool(tools.lyrics);m.focus=Panel::Lines;
            }
            break;
        case Panel::More:tools.input(engine,Tools::Toggle,now);break;
        }
    }else return false;
    return true;
}
