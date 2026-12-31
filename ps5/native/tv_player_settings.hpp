// SPDX-License-Identifier: GPL-3.0-or-later
// Included by Hub. Use the embedded player's existing validated schema.
// Read the live document again at apply time so unrelated fields survive.
    struct PlayerChoice {
        string key,label;
        vector<string> options;
        int start=0,step=1;
        bool toggle=false;
    };
    static vector<PlayerChoice> playerFields(bool sound){
        const vector<string> languages={"Automatic","Italian","English","Spanish","French","German","Portuguese","Japanese"};
        const vector<string> sizes={"Small","Medium","Large","Extra large"};
        const vector<string> backgrounds={"Box","Shadow","Outline","None"};
        auto toggle=[](const char* key,const char* label){
            return PlayerChoice{key,label,{"Off","On"},0,1,true};
        };
        if(!sound)return {
            toggle("resumePlayback","Resume playback"),toggle("autoPlayNext","Play next episode automatically"),
            {"skipSegments","Intros and credits",{"Off","Ask","Automatic"}},
            {"networkBuffer","Network buffer",{"30 seconds","1 minute","2 minutes","5 minutes"}},
            toggle("matchVideoRate","Match video frame rate"),toggle("askStream","Ask which stream to use")
        };
        vector<string> delays;
        for(int ms=-500;ms<=500;ms+=50)delays.push_back(std::to_string(ms)+" ms");
        return {
            {"audioLanguage","Preferred audio",languages},
            {"audioOutputChannels","Audio channels",{"Automatic","Stereo"}},
            toggle("audioPassthrough","Audio passthrough"),toggle("stereoUpmix","Stereo upmix"),
            {"volumeBoost","Volume boost",{"Off","+50%","+100%","+200%","+300%"}},
            {"audioDelayMs","Audio delay",delays,-500,50},
            toggle("autoSubtitles","Automatic subtitles"),
            {"subtitleLanguage","Preferred subtitles",languages},
            {"subtitleFontFace","Subtitle typeface",{"Standard","Light","Rounded","Bold"}},
            {"subtitleSize","Subtitle size",sizes},
            {"subtitleColor","Subtitle color",{"White","Yellow","Cyan","Green"}},
            {"subtitleBackground","Subtitle background",backgrounds},
            {"subtitleLift","Subtitle position",{"Bottom","Raised","Higher"}},
            {"secondarySubtitlePosition","Secondary subtitle position",{"Above primary","Top"}},
            {"secondarySubtitleSize","Secondary subtitle size",sizes},
            {"secondarySubtitleColor","Secondary subtitle color",{"Yellow","Cyan","White"}},
            {"secondarySubtitleBackground","Secondary subtitle background",backgrounds}
        };
    }
    static int playerChoiceIndex(cJSON* root,const PlayerChoice& field){
        auto* value=prop(root,field.key.c_str());
        if(field.toggle)return cJSON_IsBool(value)?(cJSON_IsTrue(value)?1:0):-1;
        if(!cJSON_IsNumber(value) || value->valuedouble!=value->valueint ||
           value->valueint<field.start || value->valueint>field.start+field.step*(int(field.options.size())-1))return -1;
        int offset=value->valueint-field.start;
        return offset%field.step==0?offset/field.step:-1;
    }
    bool changePlayerChoice(const PlayerChoice& field,int index){
        auto* service=Application::getInstance().getSettingsService();
        string previous;
        if(!service || size_t(index)>=field.options.size() || !service->exportPortableSettings(previous))return false;
        Json root(cJSON_ParseWithLength(previous.data(),previous.size()),cJSON_Delete);
        if(!root || playerChoiceIndex(root.get(),field)<0)return false;
        auto* value=prop(root.get(),field.key.c_str());
        if(field.toggle)value->type=index?cJSON_True:cJSON_False;
        value->valueint=field.toggle?index:field.start+field.step*index;
        value->valuedouble=value->valueint;
        auto next=asJson(root.get());
        if(next.empty() || !service->validatePortableSettings(next))return false;
        if(service->importPortableSettings(next) && persistActiveProfilePreferences())return true;
        if(!service->importPortableSettings(previous))page.hint="Could not restore player settings. Check storage and reopen Settings.";
        else page.hint="Could not save this change. Previous settings restored.";
        return false;
    }
    bool nightMode=false;
    enum class SoundGroup { Root, Languages, Style, Music, Advanced };
    void playerOptions(bool sound,bool remember=true,int focus=0,SoundGroup group=SoundGroup::Root){
        auto* service=Application::getInstance().getSettingsService();
        string data;
        if(!service || !service->exportPortableSettings(data)){page.hint="Player settings are unavailable.";return;}
        Json doc(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
        if(!doc){page.hint="Could not load player preferences.";return;}
        const char* title=!sound?"Playback behavior":group==SoundGroup::Root?"Audio and subtitles":
            group==SoundGroup::Languages?"Subtitle languages":group==SoundGroup::Style?"Subtitle style":
            group==SoundGroup::Music?"Music sound":"Advanced";
        show(title,"Changes apply to this profile when you next start playback.",remember);
        const bool top=sound && group==SoundGroup::Root;
        if(top){
            add("Subtitle languages","","",[this]{playerOptions(true,true,0,SoundGroup::Languages);});
            add("Subtitle style","","",[this]{playerOptions(true,true,0,SoundGroup::Style);});
        }
        for(const auto& field:playerFields(sound)){
            int current=playerChoiceIndex(doc.get(),field);
            if(current<0)continue;
            if(sound){
                const auto& key=field.key;
                auto target=key=="subtitleLanguage" || key=="autoSubtitles"?SoundGroup::Languages:
                    key.rfind("subtitle",0)==0 || key.rfind("secondarySubtitle",0)==0?SoundGroup::Style:
                    key=="volumeBoost" || key=="stereoUpmix"?SoundGroup::Music:
                    key=="audioOutputChannels" || key=="audioPassthrough"?SoundGroup::Root:SoundGroup::Advanced;
                if(group!=target)continue;
                if(key=="audioPassthrough"){
                    add("Send sound untouched to the receiver","Only when the receiver supports it",current?"On":"Off",
                        [this,field,current]{
                            if(!current && nightMode){page.hint="Turn off Night mode first.";return;}
                            if(changePlayerChoice(field,!current))playerOptions(true,false,page.pos);
                        });
                    continue;
                }
            }
            add(top?"Sound channels":field.label,"",field.options[current],[this,field,current,sound,group]{
                const int prior=page.pos;
                show(field.label,"Choose a value. Circle keeps the existing preference.");
                for(size_t i=0;i<field.options.size();++i){
                    add(field.options[i],"",int(i)==current?"Selected":"",[this,field,i,sound,prior,group]{
                        page.hint="Unable to apply this player setting.";
                        if(changePlayerChoice(field,int(i))){back();playerOptions(sound,false,prior,group);}
                    });
                }
                page.pos=current;
            });
        }
        if(top){
            add("Night mode","Quieter peaks and clearer dialogue",nightMode?"On":"Off",[this]{
                auto* service=Application::getInstance().getSettingsService();
                string bytes;
                if(!service || !service->exportPortableSettings(bytes)){page.hint="Could not read audio settings.";return;}
                Json live(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
                if(!live || (!nightMode && cJSON_IsTrue(prop(live.get(),"audioPassthrough")))){
                    page.hint="Turn off audio passthrough first.";return;
                }
                nightMode=!nightMode;
                if(!persistActiveProfilePreferences()){nightMode=!nightMode;page.hint="Could not save Night mode.";return;}
                pleazyng_set_night(nightMode);playerOptions(true,false,page.pos);
            });
            add("Music sound","","",[this]{playerOptions(true,true,0,SoundGroup::Music);});
            add("Advanced","","",[this]{playerOptions(true,true,0,SoundGroup::Advanced);});
        }else if(!sound || group==SoundGroup::Advanced)
            add("Player settings","Open all embedded player preferences","",[this]{playerPreferences();});
        page.pos=std::clamp(focus,0,int(page.rows.size())-1);
    }
