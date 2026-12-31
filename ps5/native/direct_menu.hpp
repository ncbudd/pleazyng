// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. PC pairing never enters page history or the library JSON.
    PcStream computer;
    unsigned pcRevision=0;
    bool pcMenu=false,pcAlongside=false,legacyGateway=false;
    PcStream::Quality pcQuality;
    StreamControls padControls;
    void streamingControls(bool remember=true){
        show("Streaming controls","Touchpad + L3 pauses input. Use Touchpad + R3 in Multiview. Touchpad + Options closes the session.",remember);
        auto refresh=[this]{
            int pos=page.pos;pcQuality.mbps=padControls.mbps;bool saved=save();
            streamingControls(false);page.pos=pos;
            if(!saved)page.hint="Changes apply this session only. Check profile storage.";
        };
        auto toggle=[this,refresh](string title,string hint,bool *setting){
            add(title,hint,*setting?"On":"Off",[setting,refresh]{*setting=!*setting;refresh();});
        };
        add("Stick dead zone","Ignore small movements around the centre",padControls.deadZone?std::to_string(padControls.deadZone)+"%":"Default",[this,refresh]{
            padControls.deadZone=(padControls.deadZone+5)%35;refresh();
        });
        add("Button mapping","Assign face buttons, shoulders, sticks and D-pad","",[this]{buttonMapper();});
        toggle("Swap sticks","Exchange movement and camera sticks",&padControls.sticks);
        toggle("Swap triggers","Exchange L2 and R2 including analog pressure",&padControls.triggers);
        add("Trigger dead zone","Ignore light pressure",std::to_string(padControls.triggerZone)+"%",[this,refresh]{
            padControls.triggerZone=(padControls.triggerZone+5)%35;refresh();
        });
        add("Camera sensitivity","Right stick after swaps",std::to_string(padControls.sensitivity)+"%",[this,refresh]{
            padControls.sensitivity=padControls.sensitivity==200?50:padControls.sensitivity+25;refresh();
        });
        add("Vibration","Strength of direct host feedback",std::to_string(padControls.rumble)+"%",[this,refresh]{
            padControls.rumble=padControls.rumble?padControls.rumble-25:100;refresh();
        });
        toggle("Host light bar","Allow the host to set the controller colour",&padControls.light);
        toggle("Swap Cross and Circle","Change the buttons sent to the host",&padControls.swap);
        toggle("Invert right stick Y","Reverse vertical camera input",&padControls.invert);
        toggle("Touch input","Forward touch contacts on supported direct streams",&padControls.touch);
        toggle("Motion input","Forward motion sensors on supported direct streams",&padControls.motion);
        add("Reset controls","Restore controller defaults","",[this,refresh]{
            int rate=padControls.mbps;padControls={};padControls.mbps=rate;refresh();
        });
    }
    void buttonMapper(bool remember=true){
        show("Button mapping","Local shortcuts always use the original buttons. Cross and Circle swap applies last.",remember);
        for(int i=0;i<12;i++){
            add(streamButtons[i],"Sent to the host",streamButtons[buttonTarget(i)],[this,i]{
                show(streamButtons[i],"Choose a host button");
                for(int j=0;j<=12;j++)add(streamButtons[j],"",j==buttonTarget(i)?"Selected":"",[this,i,j]{
                    padControls.map[i]=j==12?'-':StreamControls::keys[j];
                    bool saved=save();back();buttonMapper(false);page.pos=i;
                    if(!saved)page.hint="Mapping changed for this session only.";
                });
                page.pos=buttonTarget(i);
            });
        }
    }
    string sunshine;
    static bool pcAddress(const string& value,string& host,int& port){
        size_t split=value.find(':');
        host=value.substr(0,split);port=47989;
        if(host.empty() || host.size()>127 || host.front()=='.' || host.back()=='.' ||
           host.find("..")!=string::npos ||
           host.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")!=string::npos)return false;
        if(split==string::npos)return true;
        auto digits=value.substr(split+1);
        if(digits.empty() || digits.size()>5 || digits.find_first_not_of("0123456789")!=string::npos)return false;
        port=std::atoi(digits.c_str());
        return port>0 && port<=65530;
    }
#include "game_library.hpp"
    void connectPc(const string& target,bool together,PlzGame shortcut={}){
        string host;int port=0;
        if(!target.empty() && !pcAddress(target,host,port)){
            page.hint="Enter a hostname or IPv4 address and an optional port";return;
        }
        if(together && (panes.empty() || panes.size()>3)){page.hint="Choose one to three other panes";return;}
        const auto& owner=profileStore.activeId();
        string dir=evo_data_path(owner=="default"?"game-hosts":("game-hosts-"+owner).c_str());
        struct stat st{};
        if((mkdir(dir.c_str(),0700) && errno!=EEXIST) || stat(dir.c_str(),&st) || !S_ISDIR(st.st_mode)){
            page.hint="Cannot open the game pairing directory";return;
        }
        if(!computer.start(dir,host,port,together?int(panes.size()):0,pcQuality)){
            page.hint="Previous connection is still closing. Try again shortly.";return;
        }
        pcShortcut=shortcut;pcTarget=target;
        pcMenu=true;pcAlongside=together;pcRevision=0;
        show(host.empty()?"Steam Remote Play":"Moonlight","Connecting");
        updatePc();
    }
    void updatePc(){
        if(!pcMenu && !game.direct)return;
        PcStream::State state;
        if(computer.changed(pcRevision,state)){
            pcRevision=state.revision;
            if(state.phase==PcStream::Finished){
                if(game.direct)endGame(state.message);
                else{pcMenu=false;back();page.hint=state.message;}
                return;
            }
            if(state.phase==PcStream::Playing && pcMenu){
                pcMenu=false;back();
                markGamePlayed();
                game={};game.direct=true;game.alongside=pcAlongside;game.large=!pcAlongside;
                picture.clear();pw=ph=0;page.hint=state.message;
                if(game.alongside){++generation;abandonResolution();busy=true;resolvePane(0);}
                else previewAudio.select(0);
            }else if(pcMenu){
                int pos=page.pos;
                page.rows.clear();page.hint=state.message;
                if(state.phase==PcStream::Choose){
                    if(!pcTarget.empty()){
                        if(pcShortcut.moon){
                            for(auto& choice:state.choices)if(choice.first>0 && uint64_t(choice.first)==pcShortcut.app &&
                               appLabel(choice.second)==pcShortcut.title){
                                computer.choose(choice.first);page.pos=0;page.hint="Connecting";
                                add("Cancel","Return to Games","",[this]{back();});return;
                            }
                            pcShortcut={};page.hint="The saved app changed. Select a current app.";
                        }
                        add("Save apps to library","Keep this PC’s titles for the current profile.","Save",
                            [this,apps=state.choices]{cacheSunshine(apps);});
                    }
                    for(auto& choice:state.choices){
                        int id=choice.first;
                        add(choice.second,state.message,"Connect",[this,id,name=choice.second]{
                            if(!pcTarget.empty())plz_game_make(&pcShortcut,pcTarget.c_str(),1,id,appLabel(name).c_str());
                            computer.choose(id,pcTarget.empty()?pcShortcut.app:0);page.rows.clear();page.pos=0;
                            page.hint="Connecting";add("Cancel","Return to Games","",[this]{back();});
                        });
                    }
                }else add(state.message,"Circle to cancel pairing or connection","",[this]{back();});
                page.pos=std::clamp(pos,0,std::max(0,int(page.rows.size())-1));
            }
        }
        if(game.direct && !busy){
            if(game.alongside && !mosaic.active){auto reason=page.hint;endGame(reason);return;}
            if(computer.picture(picture,pw,ph)){
                ++gameVersion;
                if(mosaic.active)mosaic.gameFrame(picture.data(),pw,ph);
            }
        }
    }
    void directChoices(){
        add("Saved games","Search this profile's Steam and Moonlight games.","Library",[this]{savedGames();});
        auto edit=[this]{
            prompt("Sunshine host or IPv4 address, optional :port",[this](string address){
                string host;int port;
                if(!pcAddress(address,host,port)){page.hint="Invalid Sunshine address";return;}
                sunshine=address;save();streaming(false);
                connectPc(address,false);
            });
        };
        add("Connect to Sunshine",sunshine.empty()?"Pair a Moonlight host":sunshine,"Direct",
            [this,edit]{if(sunshine.empty())edit();else connectPc(sunshine,false);});
        add("Connect to Steam","Discover local PCs with Remote Play enabled","Direct",[this]{connectPc("",false);});
        if(!panes.empty() && panes.size()<4){
            if(!sunshine.empty())add("Sunshine and Multiview",sunshine,"Direct",[this]{connectPc(sunshine,true);});
            add("Steam and Multiview","Choose a PC on this network","Direct",[this]{connectPc("",true);});
        }
        if(!sunshine.empty())add("Change Sunshine host",sunshine,"",edit);
        auto refresh=[this]{
            int index=page.pos;save();streaming(false);page.pos=index;
        };
        add("Direct stream quality","Request this size from Steam or Sunshine",std::to_string(pcQuality.height)+"p",[this,refresh]{
            int& h=pcQuality.height;
            h=h==2160?1440:h==1440?1080:h==1080?720:2160;refresh();
        });
        add("Frame rate","Requested rate, limited by the host and display",std::to_string(pcQuality.fps)+" fps",[this,refresh]{
            int& fps=pcQuality.fps;fps=fps==60?120:fps==120?30:60;refresh();
        });
        add("Legacy gateway fallback","Allow lower-resolution JPEG on old servers",legacyGateway?"Allowed":"Off",
            [this,refresh]{legacyGateway=!legacyGateway;refresh();});
        add("Streaming controls","Sticks, buttons, motion and touch","",[this]{streamingControls();});
        add("Stream bitrate","Direct Steam and Moonlight sessions",pcQuality.mbps?std::to_string(pcQuality.mbps)+" Mbps":"Automatic",[this,refresh]{
            show("Stream bitrate","Request a bitrate without changing resolution or frame rate.");
            for(int speed:{0,5,10,15,20,30,40,50,60,80,100,120,150}){
                add(speed?std::to_string(speed)+" Mbps":"Automatic",speed?"Maximum requested video bitrate":"Based on resolution and frame rate",
                    speed==pcQuality.mbps?"Selected":"",[this,speed,refresh]{
                        padControls.mbps=pcQuality.mbps=speed;back();refresh();
                    });
            }
        });
        add("Video codec","Stereo Opus   /   "+std::to_string(pcQuality.bitrate()/1000)+" Mbps",
            pcQuality.hevc?"HEVC or AVC":"AVC",[this,refresh]{pcQuality.hevc=!pcQuality.hevc;refresh();});
    }
