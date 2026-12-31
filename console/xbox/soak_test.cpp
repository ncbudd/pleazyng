// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the production Xbox sampler with simulated player clocks.
#include "../common/soak.h"
#include "PictureStats.h"
#include <array>
#include <cassert>
#include <string>

using hstring=std::string;
static hstring to_hstring(const char *text){return text;}
struct DispatcherTimer {
    bool running=false;
    bool IsEnabled() const{return running;}
    void Start(){running=true;}
    void Stop(){running=false;}
};
enum class MediaPlaybackState { Playing };
struct MediaPlayer {
    int64_t ms=0;
    explicit operator bool() const{return true;}
    const MediaPlayer& PlaybackSession() const{return *this;}
    auto Position() const{return std::chrono::duration<int64_t,std::ratio<1,10000000>>(ms*10000);}
    MediaPlaybackState PlaybackState() const{return MediaPlaybackState::Playing;}
    int NaturalVideoWidth() const{return 3840;}
    int NaturalVideoHeight() const{return 2160;}
};
enum class PanePath { direct, convert };
struct Decoder {PictureProgress pictures;bool motion=false;int profile=7;};
struct Tile {MediaPlayer player;PanePath path=PanePath::direct;Decoder *active=nullptr;};
struct App {
    bool grid=false,converted=false,nativeAttempt=false,modeAccepted=false;
    int zoom=-1;
    MediaPlayer engine;
    Decoder *decoder=nullptr;
    std::array<Tile,4> tiles{};
#include "Soak.h"
};

static void simulate(int route,bool stall=false){
    App app;
    Decoder decoders[4];
    app.grid=route==PLZ_GRID || route==PLZ_GRID_CLOCK;
    app.nativeAttempt=app.modeAccepted=route==PLZ_DV_CLOCK;
    app.decoder=decoders;
    app.decoder->motion=route==PLZ_NEURAL;
    if(route==PLZ_GRID)for(int i=0;i<4;i++)app.tiles[i].active=&decoders[i];
    app.beginTiming();
    for(int frame=0;frame<=43200;frame++){
        int64_t now=int64_t(frame)*1000000/24;
        app.engine.ms=now/1000;
        for(int i=0;i<(app.grid?4:1);i++){
            app.tiles[i].player.ms=now/1000;
            PictureStats p{};
            p.enhanced=route==PLZ_FEL;
            p.generated=route==PLZ_NEURAL && frame>0;
            // Hold twelve frames halfway through a timer window and
            // release them together before the next UI observation.
            bool held=stall && i==3 && frame>=1210 && frame<1222;
            decoders[i].pictures.publishAt(p,held?int64_t(1222)*1000000/24:now);
        }
        if(frame%120==0)app.samplePlaybackAt(now/1000);
    }
    app.endTiming(false);
    assert(app.soak.breaks==unsigned(stall));
    assert(app.soak.minMilliFps==(route<=PLZ_GRID?24000u:0u));
    assert(!app.timedReport.empty());
    std::fputs(app.timedReport.c_str(),stdout);
}
int main(){
    simulate(PLZ_FEL);
    simulate(PLZ_NEURAL);
    simulate(PLZ_GRID);
    simulate(PLZ_GRID,true);
    simulate(PLZ_GRID_CLOCK);
    simulate(PLZ_DV_CLOCK);
}
