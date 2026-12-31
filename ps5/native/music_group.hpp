// SPDX-License-Identifier: GPL-3.0-or-later
// Companion musicGroup v1. Keep clock offsets in the monotonic clock domain.
// A prepared follower owns only the specific player binding it opened.
    struct MusicGroup {
        string id,queue,revision;
        bool leader=false,ready=false,joined=false,opening=false,revoked=false;
        int64_t probe=-1,best=1001,deadline=0,next=0,sequence=0,ack=-1,position=0;
        double offset=0;
        unsigned serial=0;
        std::shared_ptr<MusicCheck> check;
        bool observe(int64_t sent,int64_t received,int64_t replied,int64_t now){
            if(sent<0 || sent!=probe || received<0 || replied<received || now<sent)return false;
            auto rtt=now-sent-(replied-received);
            if(rtt< -1 || rtt>1000)return false;
            probe=-1;rtt=std::max<int64_t>(0,rtt);
            if(rtt<=best){
                best=rtt;offset=double((received-sent)+(replied-now))/2.;
            }
            return true;
        }
    } group;
    std::deque<string> oldGroups;
    static int64_t groupNow(){
        return std::chrono::duration_cast<std::chrono::milliseconds>(HomeClock::now().time_since_epoch()).count();
    }
    string groupLabel()const{
        if(!companion.groupReady())return {};
        if(group.id.empty())return "Triangle   Start group playback";
        if(!group.joined)return "Connecting…   ·   Triangle   Cancel";
        return group.leader?"Triangle   End group playback":"Playing together   ·   Triangle   Leave group";
    }
    static string groupKey(cJSON *snapshot){
        if(!cJSON_IsArray(prop(snapshot,"items")) || !cJSON_IsArray(prop(snapshot,"order")) ||
           !cJSON_IsBool(prop(snapshot,"shuffled")))return {};
        return serviceScope(asJson(prop(snapshot,"items"))+"\n"+asJson(prop(snapshot,"order"))+
             (cJSON_IsTrue(prop(snapshot,"shuffled"))?"s":"-")+str(snapshot,"repeat"));
    }
    bool sendGroup(const string& op,const string& fields={}){
        if(group.id.empty() || !companion.groupReady() || group.revoked)return false;
        auto packet=R"({"t":45,"d":{"version":1,"group":")"+group.id+R"(","op":")"+op+"\""+fields+"}}";
        // Group v1 has no chunking. Never truncate a queue or overflow a
        // companion frame with pending ACKs.
        return packet.size()<=60000 && companion.roomFor(packet.size()+32) && companion.sendJson(packet);
    }
    template<class Player> void leaveGroup(Player *p,bool notify=true){
        if(group.id.empty())return;
        if(notify)sendGroup("leave");
        if(!group.leader && !group.check && group.serial==music.serial && p && p->isActive()){
            auto& src=p->getSource();
            string ref="evo://"+src.provider+"/"+src.item_id;
            bool owned=music.bound && music.expected==ref;
            if(startingMusic.groupStart){
                auto& o=startingMusic.offer;
                owned=o.index<o.songs.size() && o.songs[o.index].ref==ref;
            }
            if(owned && !p->isPaused())p->setPaused(true);
        }
        if(startingMusic.groupStart)startingMusic={};
        if(oldGroups.size()>=256)oldGroups.pop_front();
        oldGroups.push_back(group.id);group={};
    }
    template<class Player> bool groupSnapshot(Player *p,bool prepare){
        // Preflight the single-frame limit before constructing large JSON arrays.
        if(music.queue.size()>1000)return false;
        auto state=CompanionProtocol::parse(musicState(p,{}));
        auto snapshot=prop(state.get(),"queue");
        auto key=groupKey(snapshot);
        if(key.empty() || (!prepare && key!=group.queue))return false;
        group.queue=key;
        string fields=R"(,"snapshot":)"+asJson(snapshot);
        if(!prepare)fields+=R"(,"sequence":)"+std::to_string(++group.sequence)+R"(,"sent":)"+std::to_string(groupNow());
        return sendGroup(prepare?"prepare":"anchor",fields);
    }
    template<class Player> bool toggleGroup(Player *p){
        if(!group.id.empty()){leaveGroup(p);return true;}
        if(!companion.groupReady() || companionBlocked() || needsCatalogPin() || party.bound ||
           !music.bound || checking || !startingMusic.offer.songs.empty() || !p)return false;
        group.id=CompanionProtocol::randomId();group.leader=true;group.deadline=groupNow()+20000;
        if(!groupSnapshot(p,true)){group={};return false;}
        return true;
    }
    bool probeGroup(int64_t now){
        group.probe=now;group.next=now+10000;
        return sendGroup("probe",R"(,"sent":)"+std::to_string(now));
    }
    template<class Player> bool groupOpen(Player *p,MusicOffer offer,int position,bool play){
        if(!openMusic(p,std::move(offer),{}, {},position,play).empty())return false;
        startingMusic.groupStart=true;
        group.serial=music.serial;group.opening=true;
        return true;
    }
    template<class Player> bool groupAnchor(Player *p,cJSON *d,int64_t now){
        auto sequence=Party::number(d,"sequence",1LL<<31),sent=Party::number(d,"sent");
        if(!group.ready || group.opening || sequence<=group.ack || (group.sequence && sequence<=group.sequence) || sent<0 ||
           !MusicChannel::fields(d,{"version","group","op","sequence","sent","snapshot"}))return true;
        auto age=int64_t(std::round(now+group.offset-sent));
        if(age< -100 || age>3000)return true;
        auto snap=prop(d,"snapshot");
        MusicCheck decoded;decoded.action="prepare";
        if(!decodeMusic(snap,decoded) || groupKey(snap)!=group.queue ||
           group.revision!=musicRevision(p))return false;
        int pos=int(Party::number(snap,"position",musicDay));
        bool play=cJSON_IsTrue(prop(snap,"playing"));
        if(play && age>0)pos=std::min(musicDay,pos+int(age));
        if(decoded.offer.index!=music.index){
            // Wait for the new player and a fresh anchor before acknowledging.
            group.sequence=sequence;
            return groupOpen(p,std::move(decoded.offer),pos,false);
        }
        if(p->getDurationSeconds()>0)pos=std::min(pos,trackMillis(p->getDurationSeconds()));
        if(std::abs(trackMillis(p->getPositionSeconds())-pos)>250)p->seekTo(pos/1000.);
        if(p->isPaused()==play)p->setPaused(!play);
        if(p->isPaused()==play || std::abs(trackMillis(p->getPositionSeconds())-pos)>250)return true;
        group.revision=musicRevision(p);
        group.joined=true;group.ack=sequence;group.deadline=now+5000;
        return sendGroup("joined",R"(,"sequence":)"+std::to_string(sequence));
    }
    template<class Player> bool groupReceive(Player *p,cJSON *d,int64_t now){
        auto op=str(d,"op"),id=str(d,"group");
        if(Party::number(d,"version")!=1 || !CompanionProtocol::validHex(id))return true;
        if(op=="prepare"){
            if(!group.id.empty() || checking || !startingMusic.offer.songs.empty() ||
               std::find(oldGroups.begin(),oldGroups.end(),id)!=oldGroups.end() ||
               !MusicChannel::fields(d,{"version","group","op","snapshot"}))return true;
            auto snap=prop(d,"snapshot");
            auto check=std::make_shared<MusicCheck>();
            check->action="prepare";
            group.id=id;group.deadline=now+18000;group.check=check;
            loadMusic();group.revision=musicRevision(p);
            if(group.revision.empty() || !decodeMusic(snap,*check))return false;
            group.position=Party::number(snap,"position",musicDay);group.queue=groupKey(snap);
            return !group.queue.empty() && probeGroup(now) && check->send();
        }
        if(group.id.empty() || id!=group.id)return true;
        if(op=="leave" && MusicChannel::fields(d,{"version","group","op"})){
            leaveGroup(p,false);return true;
        }
        if(!group.leader){
            if(op=="clock" && MusicChannel::fields(d,{"version","group","op","sent","received","replied"}))
                group.observe(Party::number(d,"sent"),Party::number(d,"received"),Party::number(d,"replied"),now);
            if(op=="anchor")return groupAnchor(p,d,now);
        }else if(op=="probe" && MusicChannel::fields(d,{"version","group","op","sent"})){
            auto sent=Party::number(d,"sent");
            if(sent>=0)return sendGroup("clock",R"(,"sent":)"+std::to_string(sent)+
                R"(,"received":)"+std::to_string(now)+R"(,"replied":)"+std::to_string(groupNow()));
        }else if(op=="ready" && MusicChannel::fields(d,{"version","group","op"})){
            group.ready=true;
        }else if(op=="joined" && group.ready && MusicChannel::fields(d,{"version","group","op","sequence"})){
            auto seq=Party::number(d,"sequence",group.sequence);
            if(seq>0 && seq>group.ack){group.joined=true;group.ack=seq;group.deadline=now+5000;}
        }
        return true;
    }
    template<class Player> void groupTick(Player *p,const Companion::Event& event,bool opening,bool onPlayer,bool onHome){
        auto now=groupNow();
        if(!p || !companion.groupReady() || group.revoked || party.bound || needsCatalogPin() ||
           reading || mosaic.active || (!opening && !onPlayer && !onHome) ||
           (!group.id.empty() && now>=group.deadline)){
            leaveGroup(p);return;
        }
        if(event.action==Companion::MusicGroup && event.payload.find("\\u0000")==string::npos &&
           (!group.id.empty() || (!opening && !companionBlocked()))){
            auto msg=CompanionProtocol::parse(event.payload);
            if(!groupReceive(p,prop(msg.get(),"d"),now)){leaveGroup(p);return;}
        }
        if(group.id.empty())return;
        if(group.leader){
            if(group.ready && !opening && now>=group.next && companion.writable()){
                group.next=now+1000;
                if(!groupSnapshot(p,false))leaveGroup(p);
            }
            return;
        }
        if(auto check=group.check){
            if(check->waiting)return;
            if(check->failed){leaveGroup(p);return;}
            if(!check->remaining.empty()){if(!check->send())leaveGroup(p);return;}
            if(group.best>1000)return;
            if(opening || companionBlocked() || group.revision!=musicRevision(p) ||
               !groupOpen(p,std::move(check->offer),int(group.position),false)){
                leaveGroup(p);return;
            }
            group.check.reset();return;
        }
        if(music.serial!=group.serial){leaveGroup(p);return;}
        if(group.opening || opening)return;
        if(!group.ready){
            group.ready=true;
            if(!sendGroup("ready")){leaveGroup(p);return;}
        }
        if(now>=group.next && !probeGroup(now))leaveGroup(p);
    }
