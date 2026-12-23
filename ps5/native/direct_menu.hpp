// SPDX-License-Identifier: GPL-3.0-or-later
// Included in Hub. PC pairing never enters page history or the library JSON.
    PcStream computer;
    unsigned pcRevision=0;
    bool pcMenu=false,pcAlongside=false,pcFullHd=false;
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
    void connectPc(const string& target,bool together){
        string host;int port=0;
        if(!target.empty() && !pcAddress(target,host,port)){
            page.hint="Enter a hostname or IPv4 address and an optional port";return;
        }
        if(together && (panes.empty() || panes.size()>3)){page.hint="Choose one to three other panes";return;}
        string dir=evo_data_path("game-hosts");
        struct stat st{};
        if((mkdir(dir.c_str(),0700) && errno!=EEXIST) || stat(dir.c_str(),&st) || !S_ISDIR(st.st_mode)){
            page.hint="Cannot open the game pairing directory";return;
        }
        if(!computer.start(dir,host,port,together?int(panes.size()):0,pcFullHd)){
            page.hint="Previous connection is still closing. Try again shortly.";return;
        }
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
                game={};game.direct=true;game.alongside=pcAlongside;game.large=!pcAlongside;
                picture.clear();pw=ph=0;page.hint=state.message;
                if(game.alongside){++generation;abandonResolution();busy=true;resolvePane(0);}
                else previewAudio.select(0);
            }else if(pcMenu){
                int pos=page.pos;
                page.rows.clear();page.hint=state.message;
                if(state.phase==PcStream::Choose){
                    for(auto& choice:state.choices){
                        int id=choice.first;
                        add(choice.second,state.message,"Connect",[this,id]{
                            computer.choose(id);page.rows.clear();page.pos=0;
                            page.hint="Connecting";add("Cancel","Return to Games","",[this]{back();});
                        });
                    }
                }else add(state.message,"Circle to cancel pairing or connection","",[this]{back();});
                page.pos=std::clamp(pos,0,std::max(0,int(page.rows.size())-1));
            }
        }
        if(game.direct && !busy){
            if(game.alongside && !mosaic.active){auto reason=page.hint;endGame(reason);return;}
            if(computer.picture(picture,pw,ph) && mosaic.active)mosaic.gameFrame(picture.data(),pw,ph);
        }
    }
    void directChoices(){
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
        add("Direct stream quality","H.264 video and stereo sound",pcFullHd?"1080p":"720p",[this]{
            int index=page.pos;pcFullHd=!pcFullHd;save();streaming(false);page.pos=index;
        });
    }
