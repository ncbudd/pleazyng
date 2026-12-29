// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. Keep PIN state local to the console and playback gate.
    bool parentalEnabled=false;
    int parentalMaxAge=13;
    bool parentalBlockUnrated=true;
    string parentalPinHash;
    std::chrono::steady_clock::time_point parentalUnlockedUntil{};
    unsigned parentalGeneration=0;

    void parentalLockNow(){++parentalGeneration;parentalUnlockedUntil={};}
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
        if(!parentalEnabled){page.hint="Enable parental controls first.";return;}
        if(parentalPinHash.empty()){
            page.hint="Parental controls have no saved PIN. Restricted playback is blocked.";return;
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
        if(!video || !parentalEnabled || parental::allowed(rating,parentalMaxAge,parentalBlockUnrated)){
            if(approved)approved();return;
        }
        parentalRequest(std::move(approved));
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
                if(!parentalEnabled){parentalSetupPin();return;}
                parentalRequirePin([this]{
                    if(!parentalSave(false,parentalMaxAge,parentalBlockUnrated,""))return;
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
