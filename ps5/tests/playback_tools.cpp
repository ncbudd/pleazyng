// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/playback_tools.hpp"
#include <cassert>

struct Engine {
    bool room=false,stream=false,bitstream=false,paused=false,scrub=false;
    std::string name="movie";
    int boost=0,offset=0,delay=0,seeks=0;
    double pos=12.5,mark=-1;
    bool next=false,filled=false;
    bool autoNext()const{return next;}
    bool setAutoNext(bool enabled){next=enabled;return true;}
    void view(bool reset){filled=!reset;}
    const char* aspect()const{return filled?"Fill":"Fit";}
    std::string title()const{return name;}
    bool active()const{return !name.empty();}
    bool inRoom()const{return room;}
    bool live()const{return stream;}
    bool busy()const{return scrub;}
    bool passthrough()const{return bitstream;}
    std::string key()const{return name;}
    double duration()const{return 100;}
    double position()const{return pos;}
    double bookmark()const{return mark;}
    bool store(double v){mark=v;return true;}
    void seek(double v){++seeks;pos=v;}
    void pause(){paused=true;}
    int gain()const{return boost;}
    void setGain(int v){boost=v;}
    int sound()const{return offset;}
    void setSound(int v){offset=v;}
    int subtitle()const{return delay;}
    void nudge(int v){delay+=v;}
};

int main(){
    using T=plztv::PlaybackTools;
    T menu;Engine e;
    uint64_t now=1000;
    auto press=[&](T::Key k){menu.update(e,now);assert(menu.input(e,k,now));};
    press(T::Toggle);press(T::Next);press(T::Next);press(T::Select);assert(e.next);
    press(T::Next);press(T::Select);assert(e.filled);
    press(T::Reset);assert(!e.filled);
    menu.selection=T::Save;press(T::Select);
    assert(e.mark==12.5);
    e.pos=64;press(T::Next);press(T::Select);
    assert(!menu.opened && e.pos==12.5);
    press(T::Toggle);press(T::Next);press(T::Select);press(T::Next);press(T::Select);
    assert(menu.b<0);
    e.pos=16;press(T::Select);assert(e.pos==12.5 && menu.b==16);
    e.pos=16;menu.update(e,now);assert(e.pos==16);
    now+=1200;menu.update(e,now);assert(e.pos==12.5);
    menu.selection=T::Sleep;press(T::Increase);assert(menu.sleepAt==now+900000);
    now+=900000;menu.update(e,now);assert(e.paused && !menu.sleepAt);
    menu.selection=T::Subtitle;press(T::Increase);assert(e.delay==100);
    press(T::Next);press(T::Decrease);assert(e.offset==-50);
    press(T::Next);press(T::Increase);assert(e.boost==10);
    e.bitstream=true;press(T::Increase);assert(e.boost==10);
    e.room=true;e.pos=80;menu.selection=T::Jump;press(T::Select);
    assert(e.pos==80 && menu.a<0 && menu.b<0);
    e.room=false;e.stream=true;press(T::Select);assert(e.pos==80);
    e.stream=false;press(T::Reset);press(T::Increase);press(T::Select);
    assert(e.pos==10 && !menu.opened);
    e.name="different";e.mark=-1;menu.update(e,now);
    assert(menu.mark==-1 && !menu.opened && menu.selection==T::Jump);
    e.scrub=true;assert(!menu.input(e,T::Toggle,now));
    e.name.clear();menu.update(e,now);assert(menu.key.empty());
}
