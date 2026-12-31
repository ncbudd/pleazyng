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
    void playerOptions(bool sound,bool remember=true,int focus=0){
        auto* service=Application::getInstance().getSettingsService();
        string data;
        if(!service || !service->exportPortableSettings(data)){page.hint="Player settings are unavailable.";return;}
        Json doc(cJSON_ParseWithLength(data.data(),data.size()),cJSON_Delete);
        if(!doc){page.hint="Could not load player preferences.";return;}
        show(sound?"Audio and subtitles":"Playback behavior","Changes apply to this profile when you next start playback.",remember);
        for(const auto& field:playerFields(sound)){
            int current=playerChoiceIndex(doc.get(),field);
            if(current<0)continue;
            add(field.label,"",field.options[current],[this,field,current,sound]{
                const int prior=page.pos;
                show(field.label,"Choose a value. Circle keeps the existing preference.");
                for(size_t i=0;i<field.options.size();++i){
                    add(field.options[i],"",int(i)==current?"Selected":"",[this,field,i,sound,prior]{
                        page.hint="Unable to apply this player setting.";
                        if(changePlayerChoice(field,int(i))){back();playerOptions(sound,false,prior);}
                    });
                }
                page.pos=current;
            });
        }
        add("Player settings","Open all embedded player preferences","",[this]{playerPreferences();});
        page.pos=std::clamp(focus,0,int(page.rows.size())-1);
    }
