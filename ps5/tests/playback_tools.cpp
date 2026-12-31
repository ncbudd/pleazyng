// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/playback_tools.hpp"
#include <cassert>

struct Engine {
    bool audio=false;
    bool music()const{return audio;}
    plztv::LyricView lyrics()const{
        auto sheet=std::make_shared<plztv::Lyrics>();
        sheet->parseText("[00:03.20]First\n[00:20]Second");
        return sheet;
    }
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
    bool queued=true,chapters=true,still=false;
    bool reduceMotion()const{return still;}
    bool hasChapters()const{return chapters;}
    bool episodeOrQueue()const{return queued;}
    bool busy()const{return scrub;}
    bool passthrough()const{return bitstream;}
    std::string key()const{return name;}
    double duration()const{return 100;}
    double position()const{return pos;}
    double bookmark()const{return mark;}
    bool store(double v){mark=v;return true;}
    void seek(double v){++seeks;pos=v;}
    void pause(){paused=true;}
    int direction=0;
    bool step(int sign,uint64_t){paused=true;direction=sign;return true;}
    int pollStep(uint64_t){return 0;}
    std::array<int,PLZ_EQ_VALUES> stored{},activeCurve{};
    void readCurve(int* v){std::copy(stored.begin(),stored.end(),v);}
    bool saveCurve(std::array<int,PLZ_EQ_VALUES> v){stored=v;return true;}
    void applyCurve(std::array<int,PLZ_EQ_VALUES> v){activeCurve=v;}
    std::string owner="one";
    PlzParametric preset{},applied{};
    bool writable=true;
    const std::string& profile()const{return owner;}
    PlzParametric readCorrection()const{return preset;}
    bool saveCorrection(const std::string& id,const PlzParametric& p){
        if(owner!=id || !writable || !plz_valid_param(&p))return false;
        preset=p;return true;
    }
    void applyCorrection(const PlzParametric& p){applied=p;}
    int magnification=100;
    int zoom()const{return magnification;}
    void setZoom(int v){magnification=v;}
    double factor=1.;
    double scale()const{return factor;}
    plztv::SubtitleReview::Cues lines{{10,11,"First"},{32,34,"Second"}};
    int cues()const{return int(lines.size());}
    bool external()const{return externalTrack;}
    bool externalTrack=true;
    plztv::DialogueCue cue(int i)const{
        if(i>=0 && i<cues())return lines[i];
        return {};
    }
    unsigned generation=1;
    unsigned track()const{return generation;}
    bool typing=false;
    std::string text,copy;
    void editText(const std::string&){typing=true;text.clear();}
    bool keyboard()const{return typing;}
    void editLanguage(const std::string& t){editText(t);}
    std::string languageCode(const std::string& t){return t=="fr"?"fra":"";}
    std::string serverName(){return "Jellyfin";}
    std::string scope="signed in";
    std::string uploadScope(){return scope;}
    std::shared_ptr<plztv::SubtitleReview::Receipt> sent;
    bool upload(const std::string& dst,const std::string& raw,const std::string& lang,bool forced,bool hearing,
                std::shared_ptr<plztv::SubtitleReview::Receipt> result){
        assert(scope==dst && raw==copy && lang=="fra" && forced && hearing && !sent);
        sent=result;return true;
    }
    std::string submittedText()const{return text;}
    bool changeLine(int i,const plztv::DialogueCue& c){lines.at(i)=c;return true;}
    bool attach(const plztv::SubtitleReview::Cues& v){
        lines=v;generation++;factor=1;delay=0;externalTrack=true;return true;
    }
    std::vector<std::string> revisions()const{
        if(copy.empty())return {};
        return {"one"};
    }
    bool writeVersion(const std::string& data){copy=data;return true;}
    std::string readVersion(const std::string&)const{return copy;}
    bool deleteVersion(const std::string&){copy.clear();return true;}
    std::string saved;
    std::string saveSrt(const std::string& data){saved=data;return "Saved";}
    void sync(double v,int ms){factor=v;delay=ms;}
    int rate=100;
    int speed()const{return rate;}
    bool pcm()const{return !bitstream;}
    void setSpeed(int v){rate=v;}
    int level=100;
    int volume()const{return level;}
    void setVolume(int v){level=v;}
    int gain()const{return boost;}
    void setGain(int v){boost=v;}
    int sound()const{return offset;}
    void setSound(int v){offset=v;}
    int subtitle()const{return delay;}
    void nudge(int v){delay+=v;}
};

namespace audio_fixture {
namespace PadButtons {
enum { Options=2048,Cross=1,Circle=2,Left=4,Right=8,Up=16,Down=32,L1=64,R1=128,L3=256,Triangle=512,Square=1024 };
}
using M=plztv::MusicPanel;
struct Fixture {
    struct Song {std::string title;int occurrence;std::string detail{};int seconds=0;};
    struct Queue {
        std::vector<Song> queue={{"repeat",1},{"B",2},{"repeat",3},{"D",4},{"E",5},{"F",6}};
        std::vector<size_t> original;
        std::string playlistTitle;
        size_t index=2;
        bool one=false,repeat=false,bound=true,exhausted=false;
    } music;
    struct Room {bool bound=false;} party;
    bool save=true;
    bool startSong(size_t i){music.index=i;return true;}
    bool saveMusic(){return save;}
} hub;
struct PlzEngine:Engine {
    PlzEngine* p=this;
    bool isPaused()const{return paused;}
    void togglePause(){paused=!paused;}
    bool playNextVideo(){return false;}
};
struct Tag {const char *value;};
static Tag* av_dict_get(void*,const char*,void*,int){return nullptr;}
struct Format {void* metadata;} *play_fmt=nullptr;
static struct Audio {int codec_id=1,sample_rate=44100,bits_per_raw_sample=16;} audio,*audio_ctx=&audio;
constexpr int AV_CODEC_ID_NONE=0;
static const char* avcodec_get_name(int){return "flac";}
static bool pleazyng_music_panel(M& panel,M::Command command){return command==M::SaveScene || panel.act(hub,command);}
static uint64_t NowMs(){return 100;}
static unsigned pleazyng_meter(int enabled){return enabled?0x70004000:0;}
#include "../native/music_input.hpp"

void test(){
    using namespace PadButtons;
    auto& panel=plztv::musicPanel;
    auto& tools=plztv::playbackTools;
    auto& q=hub.music;
    PlzEngine e;e.audio=true;
    auto press=[&](uint32_t key){
        tools.update(e,1);assert(plz_music_input(e,key,1));
    };
    press(Cross);assert(e.paused && panel.index==2);
    press(Left);press(Left);press(Cross);
    assert(panel.shuffled && q.index==0 && q.queue[0].occurrence==3);
    press(Cross);assert(!panel.shuffled && q.index==2 && q.queue[2].occurrence==3);
    for(int i=0;i<4;++i)press(Right);
    press(Cross);assert(panel.repeat==2 && q.repeat);
    press(Cross);assert(panel.repeat==1 && q.one && !q.repeat);
    press(Cross);assert(panel.repeat==0 && !q.repeat && !q.one);
    press(Right);press(Cross);assert(tools.lyrics && panel.focus==M::Lines);
    press(Down);press(Cross);assert(e.position()==20);
    press(L1);assert(tools.lyrics->offset==-100);
    press(Left);press(Cross);assert(!e.paused);
    press(Circle);assert(!tools.opened && !tools.lyrics);
    press(Right);press(Cross);assert(panel.focus==M::List);
    press(L1);assert(q.index==1 && q.queue[1].occurrence==3);
    press(Square);assert(q.queue.size()==6);
    press(Up);press(Square);assert(q.queue.size()==5 && !q.index && q.queue[0].occurrence==3);
    hub.save=false;press(R1);assert(!q.index && q.queue[0].occurrence==3);
    hub.save=true;press(Down);press(Cross);assert(q.index==1 && panel.focus==M::Controls);
    press(Down);press(Down);press(Cross);assert(q.index==3);
    press(Up);press(Left);assert(e.position()==10);
    press(Circle);assert(!plz_music_input(e,Circle,1));
    auto& viz=panel.visualizer;viz.open(1);
    press(Right);assert(viz.scene==1 && viz.level>0);
    press(Cross);press(Down);press(Cross);assert(!viz.locked);
    press(Circle);assert(!viz.menu && viz.visible);
    auto held=viz.phase;
    viz.tick(200,0,true,false);assert(held==viz.phase);
    viz.tick(300,0,false,true);assert(held==viz.phase);
    for(int i=1;i<=301;++i)viz.tick(300+i*100,0,false,false);
    assert(viz.scene==2 && viz.level<.001f);
    auto saved=viz.setting();viz.restore("19999");assert(viz.setting()==saved);
    viz.step(-1);viz.restore(saved);assert(viz.scene==2);
    press(Circle);assert(!viz.visible);
    hub.party.bound=true;assert(!panel.act(hub,M::ChangeShuffle));
    hub.music.bound=false;panel.refresh(hub);assert(!panel.total && panel.button==M::Play);
}
} // namespace audio_fixture

int main(){
    {
        using namespace audio_fixture;
        M view;
        view.albumTitle="Album";view.refresh(hub);assert(view.source=="Album");
        hub.music.playlistTitle="Road trip";view.refresh(hub);assert(view.source=="Road trip");
        hub.music.playlistTitle.clear();
        std::vector<uint32_t> art(64*192,0xffff0000);
        std::fill(art.begin()+64*64,art.begin()+64*128,0xff0000ff);
        view.sample(art.data(),64,192,1);
        for(auto pixel:view.backdrop)assert((pixel&0xffffff)==0xff);
        auto center=view.backdrop[view.backdrop.size()/2+M::backdropWidth/2];
        assert((center>>24)>(view.backdrop.front()>>24));
        assert((center>>24)>(view.backdrop.back()>>24));
        view.sample(art.data(),1,1,2);
        assert((view.backdrop.front()&0xffffff)==0xff0000);
    }
    audio_fixture::test();
    using T=plztv::PlaybackTools;
    T menu;Engine e;
    uint64_t now=1000;
    auto press=[&](T::Key k){menu.update(e,now);assert(menu.input(e,k,now));};
    press(T::Toggle);press(T::Next);press(T::Next);press(T::Select);assert(e.next);
    assert(!menu.visible(T::LyricPanel));
    e.audio=true;menu.selection=T::LyricPanel;press(T::Select);
    assert(menu.lyrics && menu.visible(T::LyricPanel));
    press(T::Increase);press(T::Next);assert(menu.lyrics->offset==100 && menu.lyrics->focus==1);
    press(T::Select);assert(e.pos==20.1 && menu.lyrics->follow);
    press(T::Back);assert(!menu.lyrics && menu.opened);
    menu.selection=T::Sleep;press(T::Select);
    assert(menu.items==5 && menu.choices[0]=="Off" && menu.choices[1]=="15 minutes" &&
           menu.choices[2]=="30 minutes" && menu.choices[3]=="60 minutes" && menu.choices[4]=="End of track");
    press(T::Next);press(T::Select);assert(menu.sleepAt==now+900000);
    auto timer=menu.carrySleep(e.owner);
    assert(timer.until && !menu.carrySleep("other").until);
    T nextSong;nextSong.key="next";nextSong.owner=e.owner;
    nextSong.restoreSleep(timer,e.owner);
    assert(!timer.until && nextSong.sleepAt==menu.sleepAt && nextSong.minutes==15);
    press(T::Select);assert(menu.choice==1);
    press(T::Next);press(T::Next);press(T::Next);press(T::Select);
    menu.update(e,now);assert(menu.value[T::Sleep]=="End of track" && !menu.carrySleep(e.owner).until);
    assert(menu.atEnd(e) && e.paused && !menu.atEnd(e));e.paused=false;
    menu.timedSleep(now,4300);assert(menu.sleepAt==now+4300);
    press(T::Reset);assert(!menu.endSleep && !menu.sleepAt);
    e.audio=false;e.pos=12.5;e.seeks=0;
    menu.selection=T::Speed;press(T::Select);assert(menu.choice==2);
    press(T::Next);press(T::Select);assert(e.rate==125 && menu.choice<0);
    for(int i=0;i<20;++i)press(T::Increase);
    assert(e.rate==700);
    press(T::Reset);press(T::Decrease);assert(e.rate==75);
    e.bitstream=true;press(T::Increase);assert(e.rate==100);
    e.bitstream=false;e.room=true;press(T::Increase);assert(e.rate==100);
    e.room=false;e.stream=true;press(T::Increase);assert(e.rate==100);
    assert(menu.selection==T::Sleep && menu.minutes==5);press(T::Reset);
    e.stream=false;
    menu.selection=T::Zoom;press(T::Select);press(T::Next);press(T::Select);
    assert(e.zoom()==110);press(T::Reset);assert(e.zoom()==100);
    menu.selection=T::Advanced;press(T::Select);assert(menu.selection==T::Jump);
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
    menu.selection=T::Sleep;press(T::Select);press(T::Next);press(T::Select);
    assert(menu.endSleep && menu.atEnd(e) && e.paused);e.paused=false;
    press(T::Select);for(int i=0;i<4;i++)press(T::Next);
    press(T::Select);assert(menu.sleepAt==now+900000);
    now+=900000;menu.update(e,now);assert(e.paused && !menu.sleepAt);
    menu.selection=T::Subtitle;press(T::Increase);assert(e.delay==100);
    press(T::Next);press(T::Decrease);assert(e.offset==-50);
    menu.selection=T::LoopStart;press(T::Reset);menu.selection=T::Subtitle;e.pos=10;press(T::Select);
    assert(menu.dialogue.index==0);
    menu.choice=plztv::Dialogue::First;press(T::Select);
    press(T::Increase);e.pos=30;press(T::Next);press(T::Select);
    assert(e.factor==1.1 && e.delay==1000);
    menu.choice=plztv::Dialogue::Export;press(T::Select);
    assert(e.saved=="1\n00:00:10,000 --> 00:00:10,909\nFirst\n\n2\n00:00:30,000 --> 00:00:31,818\nSecond\n\n");
    e.externalTrack=false;e.saved.clear();press(T::Select);assert(e.saved.empty());
    e.externalTrack=true;press(T::Reset);assert(e.factor==1. && !e.delay);
    press(T::Back);assert(menu.opened && menu.selection==T::Subtitle);
    menu.selection=T::Volume;press(T::Decrease);assert(e.level==95);
    press(T::Reset);assert(e.level==100);
    menu.selection=T::Gain;press(T::Increase);assert(e.boost==10);
    e.bitstream=true;press(T::Increase);assert(e.boost==10);
    menu.selection=T::Equalizer;press(T::Select);assert(menu.choice<0);
    e.bitstream=false;press(T::Select);press(T::Decrease);
    assert(e.activeCurve[0]==-1);press(T::Next);
    for(int i=0;i<20;i++)press(T::Increase);
    assert(e.activeCurve[1]==12);
    menu.choice=13;press(T::Select);assert(e.stored==e.activeCurve);
    menu.choice=11;press(T::Select);assert(e.activeCurve[1]==0);
    press(T::Next);press(T::Select);assert(e.activeCurve[1]==12);press(T::Back);
    using P=plztv::ParametricEditor;
    menu.selection=T::Parametric;press(T::Select);
    menu.choice=P::Enable;press(T::Select);menu.choice=P::Add;press(T::Select);
    menu.choice=P::Type;press(T::Decrease);
    menu.choice=P::Frequency;press(T::Select);press(T::Increase);
    menu.choice=P::Level;press(T::Decrease);
    menu.choice=P::Q;press(T::Increase);
    auto& band=menu.param.draft.bands[0];
    assert(band.hz==1010 && band.type==2 && band.db10==-10 && band.q100==110);
    assert(!e.preset.enabled && !e.applied.count);
    menu.choice=P::Save;e.writable=false;press(T::Select);
    assert(!e.applied.count && !menu.hint.empty());
    e.writable=true;press(T::Select);
    assert(e.applied.enabled && e.applied.count==1 && e.applied.bands[0].hz==1010);
    menu.choice=P::Add;
    for(int i=0;i<34;i++)press(T::Select);
    assert(menu.param.draft.count==32 && !menu.hint.empty());
    menu.choice=P::Band;press(T::Increase);assert(menu.param.index==0);
    menu.choice=P::Remove;press(T::Select);assert(menu.param.draft.bands[0].hz==1000);
    press(T::Back);press(T::Select);assert(menu.param.draft.count==1 && band.hz==1010);
    menu.choice=P::Remove;press(T::Select);assert(!menu.param.draft.count);
    menu.choice=P::Restore;press(T::Select);assert(menu.param.draft.count==1);
    e.owner="two";e.preset={};menu.update(e,now);
    assert(!menu.opened && !e.applied.enabled && !e.applied.count);
    press(T::Toggle);
    menu.selection=T::Step;press(T::Decrease);assert(e.paused && e.direction==-1);
    press(T::Increase);assert(e.direction==1);
    e.room=true;press(T::Decrease);assert(e.direction==1);
    e.room=false;e.stream=true;press(T::Decrease);assert(e.direction==1);e.stream=false;
    e.room=true;e.pos=80;menu.selection=T::Jump;press(T::Select);
    assert(e.pos==80 && menu.a<0 && menu.b<0);
    e.room=false;e.stream=true;press(T::Select);assert(e.pos==80);
    e.stream=false;press(T::Reset);press(T::Increase);press(T::Select);
    assert(e.pos==10 && !menu.opened);
    e.name="different";e.mark=-1;menu.update(e,now);
    assert(menu.mark==-1 && !menu.opened && menu.selection==T::Speed);
    using R=plztv::SubtitleReview;
    e.sync(1,0);e.externalTrack=true;e.pos=10;
    press(T::Toggle);menu.selection=T::Review;press(T::Select);
    assert(menu.choice==R::Line && menu.preview=="First");
    press(T::Next);press(T::Select);assert(e.typing);
    e.text="Bienvenue\nà tous";e.typing=false;menu.update(e,now);
    assert(e.lines[0].text==e.text);
    menu.choice=R::Start;press(T::Decrease);assert(e.cue(0).start==9.9);
    menu.choice=R::End;press(T::Increase);assert(e.cue(0).end==11.1);
    menu.choice=R::Undo;press(T::Select);assert(e.cue(0).end==11);
    menu.choice=R::Redo;press(T::Select);assert(e.cue(0).end==11.1);
    menu.choice=R::Save;e.delay=500;press(T::Select);
    assert(e.copy.find("00:00:10,400 --> 00:00:11,600")!=std::string::npos);
    auto before=e.copy;
    menu.choice=R::Export;press(T::Select);assert(e.saved==before);
    e.copy.pop_back();menu.choice=R::Load;press(T::Select);press(T::Select);
    assert(e.track()==1 && e.delay==500);
    e.copy=before;e.externalTrack=false;press(T::Select);
    press(T::Next);press(T::Previous);press(T::Select);assert(e.track()==1);
    press(T::Select);assert(e.track()==2 && e.cue(0).start==10.4 && !e.delay && menu.review.changes.empty());
    menu.choice=R::Upload;press(T::Select);
    assert(menu.review.sending && menu.choice==R::Language && menu.items==R::ServerCount);
    menu.choice=R::Send;press(T::Select);assert(!e.sent && menu.review.confirm<0);
    menu.choice=R::Language;press(T::Select);e.text="fr";e.typing=false;menu.update(e,now);
    press(T::Next);press(T::Select);press(T::Next);press(T::Select);
    press(T::Next);press(T::Select);assert(!e.sent);
    e.scope="other";press(T::Select);assert(!e.sent && menu.hint.find("changed")!=std::string::npos);
    e.scope="signed in";press(T::Select);press(T::Select);assert(e.sent);
    press(T::Select);press(T::Select);
    press(T::Back);assert(menu.choice==R::Upload && !menu.review.sending);
    e.sent->message="Refused";menu.update(e,now);assert(menu.hint=="Refused" && e.copy==before);
    assert(!menu.review.receipt);e.sent.reset();
    menu.choice=R::Delete;press(T::Select);assert(!e.copy.empty());
    press(T::Select);assert(e.copy.empty() && e.cue(0).text=="Bienvenue\nà tous");
    menu.choice=R::Edit;press(T::Select);e.text="late";e.typing=false;e.generation++;menu.update(e,now);
    assert(e.cue(0).text!="late");menu.update(e,now);
    press(T::Select);e.typing=false;menu.update(e,now);assert(e.cue(0).text=="Bienvenue\nà tous");
    assert(!R::valid({1,2,"\xc0\xaf"}) && !R::valid({1,2,"a\n\nb"}) && !R::valid({1,2,"\xf0\x9f"}));
    assert(!R::valid({1,2,std::string(512,'x')}) && R::valid({1,2,"👍"}));
    auto original=e.cue(0);
    assert(menu.review.change(e,original,{40,50,"out of order"})=="Keep lines in time order");
    assert(e.cue(0).text==original.text);
    press(T::Back);press(T::Toggle);
    e.scrub=true;assert(!menu.input(e,T::Toggle,now));
    e.name.clear();menu.update(e,now);assert(menu.key.empty());
    e.name="standalone";e.scrub=false;e.queued=e.chapters=false;
    press(T::Toggle);assert(menu.reveal==0 && !menu.visible(T::AutoNext));
    now+=125;menu.update(e,now);assert(menu.reveal>.8f && menu.reveal<1);
    now+=125;menu.update(e,now);assert(menu.reveal==1);
    press(T::Next);press(T::Next);assert(menu.selection==T::Zoom);
    press(T::Previous);assert(menu.selection==T::Sleep);
    menu.selection=T::SubtitleTracks;press(T::Next);assert(menu.selection==T::Information);
    press(T::Select);assert(!menu.opened && menu.redirect==T::Information);
    e.chapters=true;e.still=true;press(T::Toggle);assert(menu.reveal==1);
    press(T::Previous);press(T::Select);assert(menu.redirect==T::Chapters);
    menu.selection=T::Speed;e.stream=true;press(T::Toggle);
    assert(menu.selection==T::Sleep && !menu.visible(T::Speed));
    press(T::Previous);assert(menu.selection==T::Advanced);
    assert(T::speedText(125)=="1.25x" && T::speedText(150)=="1.5x");
    assert(T::offset(100)=="+100 ms" && T::offset(-10500)=="-10.5 s");
    assert(T::remaining(60001)=="Active (1m 1s)");
}
