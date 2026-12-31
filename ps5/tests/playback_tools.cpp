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

int main(){
    using T=plztv::PlaybackTools;
    T menu;Engine e;
    uint64_t now=1000;
    auto press=[&](T::Key k){menu.update(e,now);assert(menu.input(e,k,now));};
    press(T::Toggle);press(T::Next);press(T::Next);press(T::Select);assert(e.next);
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
