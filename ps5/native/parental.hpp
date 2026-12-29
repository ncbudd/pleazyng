// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. Keep PIN state local to the console and playback gate.
    bool parentalEnabled=false;
    int parentalMaxAge=13;
    bool parentalBlockUnrated=true;
    string parentalPinHash;
    std::chrono::steady_clock::time_point parentalUnlockedUntil{};
    std::chrono::steady_clock::time_point parentalChannelsUnlockedUntil{};
    std::set<string> parentalLockedChannels;
    unsigned parentalGeneration=0;

    void parentalLockNow(){
        ++parentalGeneration;
        parentalUnlockedUntil={};
        parentalChannelsUnlockedUntil={};
    }
    bool parentalUnlocked()const{
        return parentalEnabled && std::chrono::steady_clock::now()<parentalUnlockedUntil;
    }
    bool parentalSave(bool enabled,int maxAge,bool blockUnrated,const string& pinHash){
        const bool oldEnabled=parentalEnabled,oldBlock=parentalBlockUnrated;
        const int oldAge=parentalMaxAge;
        const string oldHash=parentalPinHash;
        parentalEnabled=enabled;parentalMaxAge=maxAge;parentalBlockUnrated=blockUnrated;
        parentalPinHash=pinHash;
        if(save())return true;
        parentalEnabled=oldEnabled;parentalMaxAge=oldAge;parentalBlockUnrated=oldBlock;
        parentalPinHash=oldHash;
        page.hint="Could not save parental settings. Existing settings remain active.";
        return false;
    }
    void parentalRequirePin(Action approved){
        if(parentalPinHash.empty()){
            page.hint="Parental controls have no saved PIN. Enable them and create one first.";return;
        }
        const auto version=generation,lockVersion=parentalGeneration;
        prompt("Enter parental PIN",[this,version,lockVersion,approved=std::move(approved)](string pin)mutable{
            if(!visible || version!=generation || lockVersion!=parentalGeneration){
                if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
                return;
            }
            const bool accepted=parental::verifyPin(pin,parentalPinHash);
            if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
            if(!accepted){
                page.hint="Incorrect PIN. Try the action again.";return;
            }
            if(approved)approved();
        },true);
    }
    void parentalRequest(Action approved){
        if(!parentalEnabled){page.hint="Enable parental controls first.";return;}
        if(parentalUnlocked()){if(approved)approved();return;}
        parentalRequirePin([this,approved=std::move(approved)]()mutable{
            parentalUnlockedUntil=std::chrono::steady_clock::now()+std::chrono::minutes(15);
            if(approved)approved();
        });
    }
    void parentalAuthorize(bool video,const string& rating,Action approved){
        parentalAuthorize(video,rating,std::move(approved),"");
    }
    bool parentalChannelLocked(const string& ref)const{
        return !ref.empty() && parentalLockedChannels.count(ref)!=0;
    }
    static bool parentalValidChannelRef(const string& ref){
        if(ref.size()<9 || ref.size()>512 || ref.compare(0,6,"evo://"))return false;
        auto slash=ref.find('/',6);
        if(slash==string::npos || slash==6 || slash+1==ref.size())return false;
        for(size_t i=6;i<slash;i++){
            unsigned char c=static_cast<unsigned char>(ref[i]);
            if(!((c>='a' && c<='z') || (c>='0' && c<='9') || c=='_' || c=='-'))return false;
        }
        for(size_t i=slash+1;i<ref.size();i++){
            unsigned char c=static_cast<unsigned char>(ref[i]);
            if(c<0x20 || c==0x7f)return false;
        }
        return true;
    }
    bool parentalSetChannelLock(const string& ref,bool locked){
        if(!parentalValidChannelRef(ref)){
            page.hint="That channel reference is invalid.";return false;
        }
        const bool wasLocked=parentalChannelLocked(ref);
        if(wasLocked==locked)return true;
        if(locked && parentalLockedChannels.size()>=512){
            page.hint="The console already has 512 locked channels.";return false;
        }
        if(locked)parentalLockedChannels.insert(ref);
        else parentalLockedChannels.erase(ref);
        if(save())return true;
        if(locked)parentalLockedChannels.erase(ref);
        else parentalLockedChannels.insert(ref);
        page.hint="Could not save the channel lock. Existing settings remain active.";
        return false;
    }
    void parentalChannelRequest(Action approved){
        if(parentalEnabled){parentalRequest(std::move(approved));return;}
        if(std::chrono::steady_clock::now()<parentalChannelsUnlockedUntil){
            if(approved)approved();return;
        }
        parentalRequirePin([this,approved=std::move(approved)]()mutable{
            parentalChannelsUnlockedUntil=std::chrono::steady_clock::now()+std::chrono::minutes(10);
            if(approved)approved();
        });
    }
    bool parentalAuthorizeChannel(const string& ref,Action approved){
        if(!parentalValidChannelRef(ref))return false;
        if(parentalChannelLocked(ref) && parentalPinHash.empty()){
            page.hint="Parental controls have no saved PIN. Enable them and create one first.";
            return false;
        }
        parentalAuthorize(false,"",std::move(approved),ref);
        return true;
    }
    bool parentalToggleChannel(const string& ref,Action approved){
        if(!parentalValidChannelRef(ref))return false;
        if(parentalPinHash.empty()){
            page.hint="Enable parental controls and create a PIN before locking channels.";
            return false;
        }
        const bool locked=parentalChannelLocked(ref);
        parentalRequirePin([this,ref,locked,approved=std::move(approved)]()mutable{
            if(!parentalSetChannelLock(ref,!locked))return;
            parentalLockNow();
            if(approved)approved();
        });
        return true;
    }
    void parentalAuthorize(bool video,const string& rating,Action approved,const string& channelRef){
        const bool locked=parentalChannelLocked(channelRef);
        const bool restricted=video && parentalEnabled &&
                              !parental::allowed(rating,parentalMaxAge,parentalBlockUnrated);
        if(!locked && !restricted){
            if(approved)approved();
            return;
        }
        if(parentalEnabled){parentalRequest(std::move(approved));return;}
        parentalChannelRequest(std::move(approved));
    }
    static const char* parentalLimitName(int age){
        switch(age){case 0:return "All ages";case 7:return "7+";case 13:return "13+";
            case 16:return "16+";case 18:return "18+";default:return "13+";}
    }
    void parentalLimitMenu(){
        show("Maximum rating","Choose the highest rating allowed without a PIN.");
        for(int age:{0,7,13,16,18})add(parentalLimitName(age),"",age==parentalMaxAge?"Selected":"",[this,age]{
            if(!parentalSave(true,age,parentalBlockUnrated,parentalPinHash))return;
            parentalLockNow();parentalSettings(false);
        });
    }
    void parentalSetupPin(){
        prompt("Create a four-digit PIN",[this](string pin){
            if(pin.size()!=4 || !std::all_of(pin.begin(),pin.end(),[](unsigned char c){return c>='0' && c<='9';})){
                if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
                page.hint="Enter exactly four digits.";return;
            }
            prompt("Confirm the parental PIN",[this,pin=std::move(pin)](string confirmed)mutable{
                const bool matched=pin==confirmed;
                if(!matched){
                    if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
                    if(!confirmed.empty())OPENSSL_cleanse(confirmed.data(),confirmed.size());
                    page.hint="PINs did not match. Try again.";return;
                }
                const auto hash=parental::hashPin(pin);
                if(!pin.empty())OPENSSL_cleanse(pin.data(),pin.size());
                if(!confirmed.empty())OPENSSL_cleanse(confirmed.data(),confirmed.size());
                if(hash.empty()){page.hint="Could not create a secure PIN. Try again.";return;}
                if(!parentalSave(true,parentalMaxAge,parentalBlockUnrated,hash))return;
                parentalLockNow();page.hint="Parental controls are on.";
                parentalSettings(false);
            },true);
        },true);
    }
    void parentalSettings(bool remember=true){
        show("Parental controls","Restricted videos require a four-digit PIN. A successful PIN lasts 15 minutes.",remember);
        add("Lock with PIN",parentalEnabled?"Require a PIN for restricted videos":"Off",
            parentalEnabled?"On":"Off",[this]{
                if(!parentalEnabled){
                    if(parentalPinHash.empty()){parentalSetupPin();return;}
                    parentalRequirePin([this]{
                        if(!parentalSave(true,parentalMaxAge,parentalBlockUnrated,parentalPinHash))return;
                        parentalLockNow();parentalSettings(false);
                    });
                    return;
                }
                parentalRequirePin([this]{
                    const string retainedPin=parentalLockedChannels.empty()?"":parentalPinHash;
                    if(!parentalSave(false,parentalMaxAge,parentalBlockUnrated,retainedPin))return;
                    parentalLockNow();parentalSettings(false);
                });
            });
        add("Maximum rating",parentalLimitName(parentalMaxAge),parentalEnabled?"":"Off",[this]{
            parentalRequirePin([this]{parentalLimitMenu();});
        });
        add("Block unrated videos",parentalBlockUnrated?"Videos without a recognized rating require a PIN":"Allow unrated videos",
            parentalBlockUnrated?"On":"Off",[this]{
                parentalRequirePin([this]{
                    if(!parentalSave(true,parentalMaxAge,!parentalBlockUnrated,parentalPinHash))return;
                    parentalLockNow();parentalSettings(false);
                });
            });
        add("Change PIN","Replace the saved four-digit PIN",parentalEnabled?"":"Off",[this]{
            parentalRequirePin([this]{parentalSetupPin();});
        });
        add("Lock now","Require the PIN for the next restricted video","",[this]{
            parentalLockNow();page.hint="Parental controls locked.";
        });
    }
