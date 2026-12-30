// SPDX-License-Identifier: GPL-3.0-or-later
#ifdef _WIN32
#include <winsock2.h>
#endif
#include "client.h"
#include "audio.h"
#include "control.h"
#include "steam_av1.h"
#include "http.h"
#include <algorithm>
#include <charconv>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <thread>

namespace steam = plezy::steam;
namespace moonlight = plezy::moonlight;
namespace direct = moonlight::direct;

namespace {
bool validIP(const char *p) {
    if(!p||!*p)return false;
    const char *end=p+strlen(p);
    for(int i=0;i<4;i++) {
        unsigned value=0;
        auto r=std::from_chars(p,end,value);
        if(r.ec!=std::errc{} || value>255 || (r.ptr-p>1 && *p=='0') ||
           (i==0 && (!value || value>=224 || value==127)) || (i==3 && value==255))return false;
        if(i==3)return r.ptr==end;
        if(r.ptr==end||*r.ptr!='.')return false;
        p=r.ptr+1;
    }
    return false;
}
struct Packet { std::vector<uint8_t> data; uint32_t id; int codec; };
struct Receiver final : steam::Sink {
    steam::H26xParser parser;
    int offer=0,active=-1;
    DirectAudio sound;
    std::vector<uint8_t> av1Config;
    std::mutex videoLock;
    std::deque<Packet> frames;
    size_t queued=0;
    bool video(int codec,int w,int h,const uint8_t *extra,size_t size) override {
        std::lock_guard guard(videoLock);
        active=-1;
        if(w<1||h<1||w>3840||h>2160||size>65536||(size&&!extra))return false;
        if(codec==IHS_StreamVideoCodecAV1&&offer==2) {
            av1Config.clear();
            if(size)av1Config.assign(extra,extra+size);
            active=2;
        } else {
            if(codec!=IHS_StreamVideoCodecH264&&!(offer==1&&codec==IHS_StreamVideoCodecHEVC))return false;
            if(!parser.configure(codec,extra,size))return false;
            active=codec==IHS_StreamVideoCodecHEVC?1:0;
        }
        return true;
    }
    bool frame(const uint8_t *data,size_t size,uint32_t id,bool key) override {
        if(!data||!size||size>(8u<<20))return false;
        std::lock_guard guard(videoLock);
        if(active<0||frames.size()>=6)return false;
        std::vector<uint8_t> unit;
        if(active==2)unit=steam::av1TemporalUnit({data,data+size},av1Config,key);
        else if(!parser.annexB(data,size,unit))return false;
        if(unit.empty()||unit.size()>(8u<<20)||queued+unit.size()>(16u<<20))return false;
        auto n=uint32_t(unit.size());
        Packet p{{uint8_t(n),uint8_t(n>>8),uint8_t(n>>16),uint8_t(n>>24)},id,active};
        p.data.insert(p.data.end(),unit.begin(),unit.end());
        frames.push_back(std::move(p));queued+=n;
        return true;
    }
    bool audio(int count,int rate) override {return sound.start(count,rate);}
    void audioUnavailable() override {sound.start(0,0);}
    void samples(const int16_t *pcm,size_t count) override {sound.push(pcm,count);}
};
struct Approval {
    std::mutex guard;
    steam::Credentials credentials;
    std::string ip;
    uint64_t host=0;
} steamApproval;
}

struct PlzDirect {
    std::string ip,pin,host;
    bool moon;
    std::shared_ptr<Receiver> receiver=std::make_shared<Receiver>();
    std::shared_ptr<steam::Runtime> runtime;
    steam::Runtime authorization;
    steam::Host target;
    steam::Credentials credentials;
    std::atomic<bool> stopped{};
    std::atomic<bool> started{};
    bool ready=false,feedback=false;
    unsigned seats=1;
    Packet current{};
    explicit PlzDirect(const char* address,bool isMoon):ip(address),pin(direct::pin()),moon(isMoon),
        runtime(std::make_shared<steam::Runtime>(moon?std::make_shared<moonlight::Transport>():nullptr)) {}
    bool findSteam() {
        direct::Random rng;
        auto bytes=rng.bytes(8);
        memcpy(&credentials.device,bytes.data(),8);
        if(!credentials.device)return false;
        target.address=ip;
        IHS_ClientConfig config{credentials.device,credentials.key.data(),"Pleazyng"};
        auto client=IHS_ClientCreate(&config);
        if(!client)return false;
        struct Search { const std::string *ip; std::atomic<uint64_t> found{0}; uint16_t port=0; } search{&ip};
        const IHS_ClientDiscoveryCallbacks callbacks{[](IHS_Client*,const IHS_HostInfo* h,void* opaque) {
            auto &s=*static_cast<Search*>(opaque);
            if(!h->clientId||s.found.load())return;
            if(char* address=IHS_IPAddressToString(&h->address.ip)) {
                if(*s.ip==address && h->address.port) { s.port=h->address.port;s.found=h->clientId; }
                std::free(address);
            }
        }};
        IHS_ClientSetDiscoveryCallbacks(client,&callbacks,&search);
        if(IHS_ClientStartDiscovery(client,750)) {
            for(int i=0;i<60&&!stopped&&!search.found.load();i++)
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            IHS_ClientStopDiscovery(client);
        }
        IHS_ClientStop(client);IHS_ClientThreadedJoin(client);IHS_ClientDestroy(client);
        target.id=search.found.load();target.port=search.port;
        return target.id&&!stopped;
    }
};

int plz_direct_address(const char *ip){return validIP(ip)?1:0;}
PlzDirect *plz_direct_new(const char *ip,int moon) {
    if(!validIP(ip))return nullptr;
    try {
#ifdef _WIN32
        WSADATA data;
        if(WSAStartup(MAKEWORD(2,2),&data))return nullptr;
#endif
        return new PlzDirect(ip,moon!=0);
    }catch(...) {
#ifdef _WIN32
        WSACleanup();
#endif
        return nullptr;
    }
}
void plz_direct_free(PlzDirect *s) {
    if(!s)return;
    delete s;
#ifdef _WIN32
    WSACleanup();
#endif
}
const char *plz_direct_pin(PlzDirect *s) {return s?s->pin.c_str():"";}
int plz_direct_pair(PlzDirect *s,PlzApp *apps,int capacity) {
    if(!s||!apps||capacity<1||s->ready||s->stopped)return -1;
    try {
        if(s->moon) {
            direct::RequestScope scope(s->stopped);
            direct::Computer pc{s->ip};
            auto host=direct::inspect(pc,"/session");
            s->host=host.id;
            if(s->stopped)return -1;
            if(!host.paired)direct::pair(pc,"/session",s->pin,host.id);
            if(s->stopped)return -1;
            auto list=direct::games(pc,"/session",host.id);
            int n=0;
            for(auto &item:list) {
                if(n>=capacity)break;
                uint64_t app=0;
                auto parsed=std::from_chars(item.id.data(),item.id.data()+item.id.size(),app);
                if(!app||parsed.ec!=std::errc{}||parsed.ptr!=item.id.data()+item.id.size())continue;
                apps[n].id=app;
                std::snprintf(apps[n].name,sizeof apps[n].name,"%s",item.title.c_str());++n;
            }
            s->ready=n>0&&!s->stopped;
            return s->ready?n:-3;
        }
        if(!s->findSteam())return -2;
        {
            std::lock_guard guard(steamApproval.guard);
            if(steamApproval.host==s->target.id&&steamApproval.ip==s->ip)s->credentials=steamApproval.credentials;
        }
        if(!s->credentials.user) {
            // Pair on the runtime used for cancellation, then create a fresh
            // streaming runtime after the authorization thread has stopped.
            if(s->authorization.pair(s->target,s->credentials,s->pin)!=0||s->stopped)return -1;
            std::lock_guard guard(steamApproval.guard);
            steamApproval.host=s->target.id;steamApproval.ip=s->ip;steamApproval.credentials=s->credentials;
        }
        apps[0]={0,"Steam Big Picture"};
        s->ready=!s->stopped;
        return s->ready?1:-1;
    }catch(...) {return -1;}
}
int plz_direct_configure(PlzDirect *s,int codec,unsigned seats,unsigned channels,int feedback) {
    if(!s||s->started||s->stopped||!s->ready||codec<0||codec>2||seats<1||seats>4||
       (channels!=2&&channels!=4&&channels!=6&&channels!=8))return 0;
    s->receiver->offer=codec;
    s->receiver->sound.output=channels;
    s->seats=seats;s->feedback=feedback!=0;
    return 1;
}
int plz_direct_run(PlzDirect *s,uint64_t app,int w,int h,int fps) {
    if(!s||!s->ready||s->stopped||s->started.exchange(true))return -1;
    try {
        steam::StreamOptions options{w,h,fps,w>1920?60000:30000};
        options.microphone=false;
        options.controllerCount=int(s->seats);
        options.audioChannels=int(s->receiver->sound.output);
        options.av1=s->receiver->offer==2;
        bool hevc=s->receiver->offer==1;
        if(s->feedback)s->runtime->controllerFeedbackEnabled(true);
        if(!options.valid())return -1;
        if(s->moon) {
            direct::RequestScope scope(s->stopped);
            auto launch=direct::launch({s->ip},"/session",s->host,std::to_string(app),options,hevc);
            if(s->stopped)return -1;
            return s->runtime->runMoonlight(launch,s->receiver);
        }
        return s->runtime->run(s->target,s->credentials,app,hevc,false,s->receiver,options);
    }catch(...) {return -1;}
}
void plz_direct_cancel(PlzDirect *s) {
    if(s&&!s->stopped.exchange(true)){s->authorization.cancel();s->runtime->cancel();}
}
void plz_direct_seat(PlzDirect *s,unsigned seat,unsigned buttons,const int16_t axes[6]) {
    if(!s||s->stopped||!axes||!s->started||seat>=s->seats)return;
    std::array<int16_t,6> pad;
    std::copy_n(axes,6,pad.begin());
    s->runtime->padSeat(seat,pad,buttons&0x7fff);
}
void plz_direct_detach(PlzDirect *s,unsigned seat) {
    if(!s||s->stopped||!s->started||seat>=s->seats)return;
    s->runtime->padSeat(seat,{},0);
    s->runtime->resetControllerFeedback(seat);
}
int plz_direct_feedback(PlzDirect *s,unsigned seat,int64_t values[8]) {
    if(!s||!values||!s->feedback||!s->started||s->stopped||seat>=s->seats)return 0;
    auto state=s->runtime->controllerFeedback(seat);
    std::copy(state.begin(),state.end(),values);
    return int(state[0]&3);
}
int plz_direct_codec(PlzDirect *s) {
    return !s||s->current.data.empty()?-1:s->current.codec;
}
size_t plz_direct_video(PlzDirect *s,const uint8_t **data,uint32_t *id) {
    if(!s||!data||!id||s->stopped)return 0;
    auto &r=*s->receiver;
    std::lock_guard guard(r.videoLock);
    if(r.frames.empty())return 0;
    s->current=std::move(r.frames.front());r.frames.pop_front();r.queued-=s->current.data.size()-4;
    *data=s->current.data.data();*id=s->current.id;return s->current.data.size();
}
void plz_direct_complete(PlzDirect *s,uint32_t id,int shown) {
    if(s&&!s->stopped)s->runtime->frameComplete(id,shown!=0);
}
int plz_direct_audio(PlzDirect *s,void *pcm,size_t bytes) {
    return s&&!s->stopped&&s->receiver->sound.read(pcm,bytes);
}
