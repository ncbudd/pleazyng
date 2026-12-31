// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. Hand off media IDs through the authenticated server.
// No stream URL, API key, or console file is sent to the receiving player.
    struct Receiver {
        string session,device,name,item;
        bool playing=false;
    };
    using ReceiverResult=std::function<void(vector<Receiver>)>;
    bool receiverAuth(const Song& song,string& base,string& credential,string& user,string& id){
        string provider;
        if(!safeSong(song) || !splitSource(song.ref,provider,id) ||
           (provider!="jellyfin" && provider!="emby") || song.scope!=songIdentity(song.ref) ||
           !albumAuth(provider,base,credential,user)){
            page.hint="Reconnect this track's music server.";return false;
        }
        id=id.substr(2);return true;
    }
    void receivers(Song song,ReceiverResult done){
        string base,credential,user,id;
        if(!receiverAuth(song,base,credential,user,id))return;
        fetch(base+"/Sessions?ControllableByUserId="+encode(user),"",credential,
            [this,song,user,done](const string& data){
                if(songIdentity(song.ref)!=song.scope){page.hint="Account changed. Reopen Speakers.";return;}
                Json root(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
                if(!cJSON_IsArray(root.get())){page.hint="Could not read devices.";return;}
                vector<Receiver> devices;
                for(auto row=root->child;row && devices.size()<100;row=row->next){
                    if(str(row,"UserId")!=user || !cJSON_IsTrue(prop(row,"SupportsRemoteControl")) ||
                       cJSON_IsFalse(prop(row,"IsActive")))continue;
                    auto types=prop(row,"PlayableMediaTypes");
                    if(!types)types=prop(prop(row,"Capabilities"),"PlayableMediaTypes");
                    bool audio=false;
                    for(auto t=cJSON_IsArray(types)?types->child:nullptr;t;t=t->next)
                        if(cJSON_IsString(t) && string(t->valuestring)=="Audio")audio=true;
                    if(!audio)continue;
                    Receiver device;
                    device.session=safeId(str(row,"Id"));device.device=str(row,"DeviceId");
                    device.name=str(row,"DeviceName");device.item=str(prop(row,"NowPlayingItem"),"Id");
                    device.playing=cJSON_IsFalse(prop(prop(row,"PlayState"),"IsPaused"));
                    if(device.session.empty() || device.session.size()>180 || device.device.empty() ||
                       !Party::validText(device.device,256) || device.name.empty() || !Party::validText(device.name,120))continue;
                    devices.push_back(device);
                }
                done(std::move(devices));
            },true,2u<<20,"Accept: application/json");
    }
    void checkReceiver(Song song,Receiver target,bool move,unsigned revision){
        receivers(song,[this,song,target,move,revision](vector<Receiver> devices){
            string provider,id;splitSource(song.ref,provider,id);
            for(auto &r:devices)if(r.session==target.session && r.device==target.device &&
                                    r.item==id.substr(2) && r.playing){
                if(move && music.serial==revision && music.bound && music.expected==song.ref)
                    music.pauseOnAck=true;
                page.hint="Playing on "+r.name;return;
            }
            page.hint="Playback unconfirmed. Use Check playback to retry.";
        });
    }
    void sendToSpeaker(Song song,Receiver target,string command,bool move,unsigned revision){
        receivers(song,[this,song,target,command,move,revision](vector<Receiver> devices){
            string base,auth,user,id;
            if(!receiverAuth(song,base,auth,user,id))return;
            auto match=std::find_if(devices.begin(),devices.end(),[&](const Receiver& r){
                return r.session==target.session && r.device==target.device;
            });
            if(match==devices.end()){page.hint="Device disconnected. Refresh Speakers.";return;}
            if(move && (!music.bound || music.expected!=song.ref || music.serial!=revision)){
                page.hint="The current track changed.";return;
            }
            string path=base+"/Sessions/"+target.session+"/Playing";
            bool play=command=="PlayNow" || command=="PlayNext" || command=="PlayLast";
            if(play){
                path+="?PlayCommand="+command+"&ItemIds="+encode(id);
                if(move)path+="&StartPositionTicks="+std::to_string(music.ticks);
                path+="&";
            }else{
                if(match->item!=id){page.hint="That device is playing something else.";return;}
                path+="/"+command+"?";
            }
            request("POST",path+"ControllingUserId="+encode(user),"",auth,
                [this,song,target,command,move,revision](const string&){
                    if(song.scope!=songIdentity(song.ref))return;
                    if(command=="PlayNow"){
                        if(revision==music.serial)music.moveRequested=move?target.session:"";
                        checkReceiver(song,target,move,revision);
                    }
                    else page.hint="Command sent to "+target.name;
                },true,65536,"Content-Type: application/json");
        });
    }
    void speakerActions(Song song,Receiver target){
        show(target.name,song.title);page.outputSheet=true;
        auto revision=music.serial;
        bool move=music.bound && music.expected==song.ref;
        auto option=[this,song,target,revision](string label,string cmd,bool transfer){
            add(label,target.name,"",[this,song,target,cmd,transfer,revision]{
                sendToSpeaker(song,target,cmd,transfer,revision);
            });
        };
        if(move)option("Move playback","PlayNow",true);
        option("Play now","PlayNow",false);option("Play next","PlayNext",false);
        option("Add to device queue","PlayLast",false);
        add("Check playback","Confirm this track is playing","",[this,song,target,move,revision]{
            checkReceiver(song,target,move && music.moveRequested==target.session,revision);
        });
        option("Pause","Pause",false);option("Resume","Unpause",false);option("Stop","Stop",false);
    }
    void speakers(Song song,bool remember=true){
        receivers(song,[this,song,remember](vector<Receiver> devices){
            show("Speakers",devices.empty()?"No controllable audio players for this user":song.title,remember);
            page.outputSheet=true;
            add("Refresh","Look for available devices","",[this,song]{speakers(song,false);});
            for(auto &r:devices)add(r.name,"Server playback","",[this,song,r]{speakerActions(song,r);});
        });
    }
    void speakerLink(const Song& song){
        if(!song.scope.empty() && safeSong(song))
            add("Play on","Play on another device",song.title,[this,song]{castPicker(song);});
    }
