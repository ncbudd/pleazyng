// SPDX-License-Identifier: GPL-3.0-or-later
#include <algorithm>
#include <cstdlib>
#include <cstdio>
#include <map>
#include <set>
#include <vector>
#include "party_socket.hpp"
#include "party_port.h"
#include "cJSON.h"

namespace {
using std::string;
using std::vector;
using Json=std::unique_ptr<cJSON,decltype(&cJSON_Delete)>;
struct TitleItem {
    string title,series,provider;
    int year=-1,season=-1,episode=-1;
    int64_t duration=0;
    bool movie=false;
};
using TitlePtr=std::shared_ptr<TitleItem>;
cJSON *prop(cJSON *o,const char *name){return cJSON_GetObjectItemCaseSensitive(o,name);}
string str(cJSON *o,const char *name){
    const char *s=cJSON_GetStringValue(prop(o,name));
    return s?s:"";
}
string asJson(cJSON *item) {
    char *data=cJSON_PrintUnformatted(item);
    string s=data?data:"";cJSON_free(data);return s;
}
#include "party.hpp"

struct Viewing {
    Party party;
    TitlePtr source;
    bool creator=false,sent=false,wasOnline=false;
    int64_t duration=0,lastRev=-1,cooldown=0;
    int64_t lastUpdate=0;
    string status;
    bool apply(PlzPartyFrame& f) {
        auto t=Party::now();
        auto& p=party;
        auto& room=p.room;
        if(!p.network(t)){
            f.paused=1;wasOnline=false;
            status=p.notice.empty()?"Connecting…":p.notice;
            return p.state!=Party::Off;
        }
        if(creator && !sent && room.host && !room.duration) {
            Json msg=Party::message("setMedia");
            auto media=Party::descriptor(*source);
            cJSON_SetNumberValue(prop(media.get(),"durationMs"),duration);
            cJSON_AddItemToObject(msg.get(),"media",media.release());
            cJSON_AddNumberToObject(msg.get(),"positionMs",std::clamp<int64_t>(f.position,0,duration));
            p.send(msg);sent=true;
        }
        status=room.code+"   ·   "+std::to_string(room.peers.size())+" viewers   ·   "+
               (room.host?"Hosting":"Following")+"   ·   "+room.phase;
        if(!p.notice.empty()){status=p.notice;return false;}
        if(!room.duration) {
            f.paused=1;p.status("idle",0,t);
            if(wasOnline){status="The host cleared the title.";return false;}
            return true;
        }
        if(std::abs(room.duration-duration)>1500||room.media!=source->title) {
            status="Choose the same title and edition as the host.";return false;
        }
        p.selected=source;
        bool fresh=lastRev!=room.rev||!wasOnline;
        lastRev=room.rev;wasOnline=true;
        int64_t target=p.target(t);
        bool running=room.phase=="playing"&&t+p.shift>=room.at;
        auto drift=std::abs(target-f.position);
        bool stalled=f.loading||t-lastUpdate>1500;
        lastUpdate=t;
        p.status(f.loading?"buffering":drift>650?"loading":"ready",duration,t);
        if(fresh||stalled||room.phase=="waiting"||t+p.shift<room.at)cooldown=t+600;
        if(room.host && t>=cooldown && !stalled) {
            if(bool(f.paused)==running) {
                if(f.paused)p.control("pause",f.position);else p.control("play");
                cooldown=t+800;return true;
            }
            if(drift>1600){p.control("seek",f.position);cooldown=t+800;return true;}
        }
        if(!fresh && t<cooldown && room.host && room.phase!="waiting" && t+p.shift>=room.at &&
           !f.loading && t-p.lastSeek<400)return true;
        f.speed=int(1000*room.rate+.5);
        f.paused=!running;
        if(!f.loading&&drift>650&&(fresh||t-p.lastSeek>=1200)) {
            f.seek=target;p.lastSeek=t;cooldown=t+1200;
        }
        return true;
    }
};
std::unique_ptr<Viewing> active;
}

extern "C" int plz_party_begin(const char *name,const char *choice,const char *title,int64_t duration) {
    if(active||duration<=0||duration>Party::maximum||!Party::validText(name,32)||
       !Party::validText(title,512)||strstr(title,"://")||strchr(title,'\\')||
       strchr(title,'?')||strchr(title,'='))return 0;
    string region=choice,join;
    if(region!="na"&&region!="eu"&&region!="asia") {
        join=Party::code(choice);region=Party::region(join);
        if(region.empty())return 0;
    }
    Party::Relay relay;
#ifdef PLZ_RELAY_TEST
    if(!relay.configure(std::getenv("PLZ_TEST_RELAY")))return 0;
#else
    if(!relay.configure("https://"+region+".relay.openwatch.party"))return 0;
#endif
    auto v=std::make_unique<Viewing>();
    v->source=std::make_shared<TitleItem>();
    v->source->title=title;v->duration=duration;v->source->duration=duration/1000;
    v->creator=join.empty();
    v->party.begin(name,join,relay);
    if(v->party.state==Party::Off)return 0;
    active=std::move(v);return 1;
}
extern "C" void plz_party_end(void){
    if(active){active->party.leave();active.reset();}
}
extern "C" int plz_party_tick(PlzPartyFrame *f) {
    if(!active)return 0;
    f->seek=-1;
    bool ok=active->apply(*f);
    snprintf(f->note,sizeof f->note,"%s",active->status.c_str());
    return ok;
}
