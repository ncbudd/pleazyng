// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. Local profile selection scopes the console's saved
// picks and watchlist; provider account switching remains in Connectors.
    void profileMenu(bool remember=true){
        const auto* active=profileStore.active();
        show("Profiles",active?"Active profile: "+active->name+
             ". Saved picks and Watchlist stay with each local profile.":
             "Local profile storage could not be opened.",remember);
        if(!profileStoreReady){
            add("Profile storage unavailable","Saved profile data was preserved. Check console storage before retrying.","Error",[]{});
            add("Pleazyng account","Manage sign-in and lifetime access","",[this]{account();});
            return;
        }
        for(const auto& profile:profileStore.profiles()){
            const auto id=profile.id;
            const bool selected=id==profileStore.activeId();
            add(profile.name,selected?"Active on this console":"Select this local profile",
                selected?"Active":"Switch",[this,id]{activateProfile(id);});
        }
        add("Add profile","Create a local profile with its own saved picks and Watchlist","",
            [this]{addLocalProfile();});
        add("Manage profiles","Rename profiles, set PINs or remove inactive profiles","",
            [this]{manageProfiles();});
        add("Pleazyng account","Manage sign-in and lifetime access","",[this]{account();});
    }

    void activateProfile(const string& id){
        const auto* profile=profileStore.find(id);
        if(!profile){page.hint="That profile is no longer available.";return;}
        if(id==profileStore.activeId()){profileMenu(false);return;}
        if(profile->pinHash.empty()){switchProfile(id);return;}
        const auto name=profile->name;
        const auto title="PIN for "+name;
        prompt(title.c_str(),[this,id](string pin){
            const auto* target=profileStore.find(id);
            const bool accepted=target && parental::verifyPin(pin,target->pinHash);
            if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
            if(!accepted){page.hint="Incorrect PIN. Try again.";return;}
            switchProfile(id);
        },true);
    }

    bool persistActiveProfilePreferences(){
        if(!profileStoreReady)return true;
        return profileStore.setPreferences(profileStore.activeId(),startup,homeOrder,
            vector<string>(hiddenBands.begin(),hiddenBands.end()),rotateHome);
    }

    void restoreActiveProfilePreferences(bool migrateLegacy){
        const auto* profile=profileStoreReady?profileStore.active():nullptr;
        if(!profile)return;
        if(profile->preferencesPresent){
            startup=profile->startup;
            homeOrder=profile->homeOrder;
            hiddenBands=std::set<string>(profile->hiddenHome.begin(),profile->hiddenHome.end());
            rotateHome=profile->rotateHome;
        }else if(migrateLegacy){
            profileStore.setPreferences(profile->id,startup,homeOrder,
                vector<string>(hiddenBands.begin(),hiddenBands.end()),rotateHome);
        }else{
            startup="discover";
            homeOrder={"resume","nextup","recent","latest","saved","favorites","libraries","browse"};
            hiddenBands.clear();
            rotateHome=true;
            profileStore.setPreferences(profile->id,startup,homeOrder,{},rotateHome);
        }
        dashboard.reset();
        refreshHome=true;
    }

    void switchProfile(const string& id){
        const string previousId=profileStore.activeId();
        if(id==previousId){profileMenu(false);return;}
        const auto oldPicks=picks,oldWatchlist=watchlist;
        const auto oldStartup=startup;
        const auto oldHomeOrder=homeOrder;
        const auto oldHiddenBands=hiddenBands;
        const bool oldRotateHome=rotateHome;
        if(!save()){page.hint="Could not save the current profile before switching.";return;}
        if(!profileStore.setActive(id)){
            page.hint="Could not activate that profile.";return;
        }
        restoreActiveProfilePreferences(false);
        const auto* profile=profileStore.active();
        if(!profile){profileStore.setActive(previousId);page.hint="That profile is no longer available.";return;}
        picks.clear();watchlist.clear();
        for(const auto& item:profile->picks)
            if(validPick(item.ref,item.title))picks.push_back({item.ref,item.title});
        for(const auto& item:profile->watchlist)
            if(validBookmark({item.ref,item.title}))watchlist.push_back({item.ref,item.title});
        removedBookmark={};watchlistQuery.clear();watchlistByTitle=false;deckDirty=true;dashboard.reset();history.clear();
        if(!save()){
            profileStore.setActive(previousId);
            picks=oldPicks;watchlist=oldWatchlist;
            startup=oldStartup;homeOrder=oldHomeOrder;hiddenBands=oldHiddenBands;rotateHome=oldRotateHome;
            dashboard.reset();refreshHome=true;
            page.hint="Could not save the new active profile. The previous profile remains active.";
            profileMenu(false);return;
        }
        profileMenu(false);
    }

    void addLocalProfile(){
        prompt("Profile name",[this](string name){
            std::string id;
            if(!profileStore.create(name,"",&id)){
                page.hint="Could not create that profile. Use a name up to 96 bytes and keep at most 16 profiles.";
                return;
            }
            profileMenu(false);
            page.hint="Profile created. Select it to make it active.";
        });
    }

    void manageProfiles(){
        show("Manage profiles","Profile PINs protect switching and profile changes.");
        for(const auto& profile:profileStore.profiles()){
            const auto id=profile.id;
            add(profile.name,profile.pinHash.empty()?"No profile PIN":"PIN protected",
                id==profileStore.activeId()?"Active":"Manage",[this,id]{profileActions(id);});
        }
        add("Back to profiles","Select the active local profile","",[this]{profileMenu(false);});
    }

    void profileActions(const string& id){
        const auto* profile=profileStore.find(id);
        if(!profile){page.hint="That profile is no longer available.";return;}
        const auto name=profile->name;
        const bool protectedProfile=!profile->pinHash.empty();
        show(name,profile->id==profileStore.activeId()?"Active local profile":"Manage this local profile");
        add("Rename","Change the profile name","",[this,id]{renameProfile(id);});
        add(protectedProfile?"Change profile PIN":"Set profile PIN","Use a four-digit PIN when switching profiles","",
            [this,id]{setProfilePin(id);});
        if(protectedProfile)add("Remove profile PIN","Allow profile switching without a PIN","",
            [this,id]{removeProfilePin(id);});
        if(id!=profileStore.activeId())add("Remove profile","Remove this profile and its saved picks and Watchlist","",
            [this,id]{removeProfile(id);});
        else add("Remove profile","Switch to another profile before removing this one","Unavailable",[]{});
        add("Manage profiles","Return to the profile list","",[this]{manageProfiles();});
    }

    void requireProfileAction(const string& id,Action action){
        const auto* profile=profileStore.find(id);
        if(!profile){page.hint="That profile is no longer available.";return;}
        if(profile->id==profileStore.activeId() || profile->pinHash.empty()){
            if(action)action();
            return;
        }
        const auto name=profile->name;
        const auto title="PIN for "+name;
        prompt(title.c_str(),[this,id,action=std::move(action)](string pin)mutable{
            const auto* current=profileStore.find(id);
            const bool accepted=current && parental::verifyPin(pin,current->pinHash);
            if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
            if(!accepted){page.hint="Incorrect PIN. Try again.";return;}
            if(action)action();
        },true);
    }

    void renameProfile(const string& id){
        requireProfileAction(id,[this,id]{
            const auto* profile=profileStore.find(id);
            if(!profile)return;
            const auto old=profile->name;
            const auto title="New name for "+old;
            prompt(title.c_str(),[this,id](string name){
                if(!profileStore.rename(id,name)){page.hint="Could not save that profile name.";return;}
                if(id==profileStore.activeId() && !save())page.hint="Profile name saved, but the library file could not be updated.";
                profileActions(id);
            });
        });
    }

    void setProfilePin(const string& id){
        requireProfileAction(id,[this,id]{
            prompt("New four-digit profile PIN",[this,id](string pin){
                const bool valid=pin.size()==4 && std::all_of(pin.begin(),pin.end(),[](unsigned char c){return c>='0'&&c<='9';});
                if(!valid){if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());page.hint="Use four digits.";return;}
                prompt("Confirm profile PIN",[this,id,pin=std::move(pin)](string repeat)mutable{
                    if(pin!=repeat){if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
                        if(!repeat.empty())OPENSSL_cleanse(repeat.data(),repeat.size());page.hint="PINs did not match.";return;}
                    const auto hash=parental::hashPin(pin);
                    if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
                    if(!repeat.empty())OPENSSL_cleanse(repeat.data(),repeat.size());
                    if(hash.empty() || !profileStore.setPinHash(id,hash)){page.hint="Could not save the profile PIN.";return;}
                    profileActions(id);
                },true);
            },true);
        });
    }

    void removeProfilePin(const string& id){
        requireProfileAction(id,[this,id]{
            confirmed("Remove profile PIN","Anyone using this console can switch to this profile.",[this,id]{
                if(!profileStore.setPinHash(id,"")){page.hint="Could not remove the profile PIN.";return;}
                profileActions(id);
            });
        });
    }

    void removeProfile(const string& id){
        requireProfileAction(id,[this,id]{
            const auto* profile=profileStore.find(id);
            if(!profile || id==profileStore.activeId()){page.hint="Switch away from this profile before removing it.";return;}
            const auto name=profile->name;
            confirmed("Remove "+name,"Its local saved picks and Watchlist will be deleted.",[this,id]{
                if(!profileStore.remove(id)){page.hint="Could not remove that profile.";return;}
                manageProfiles();
            });
        });
    }
