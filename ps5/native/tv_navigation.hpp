// SPDX-License-Identifier: GPL-3.0-or-later
// The rail can open over a library without tearing down the current screen.
    Page destinations;
    bool inList=false,overlay=false,startPending=false;
    int section=0,railCursor=0;
    string startup="discover";
    int tabIndex(const string& id)const{
        for(size_t i=0;i<std::size(pleazyng_tv_tabs);i++)
            if(pleazyng_tv_tabs[i]==id)return id=="settings"?int(destinations.rows.size())-1:int(i);
        return 0;
    }
    void startupMenu(){
        show("Startup section","Choose where Pleazyng opens.");
        for(string id:plztv::startup){
            const Row& row=destinations.rows[tabIndex(id)];
            add(row.label,row.detail,id==startup?"Selected":"",[this,id]{
                startup=id;save();back();
            });
            if(id==startup)page.pos=int(page.rows.size())-1;
        }
    }
    void start(){
        home();
        startPending=true;
    }
    void activateTab(int i){
        if(i<0 || i>=int(destinations.rows.size()))return;
        if(overlay && section==i){overlay=false;return;}
        if(overlay){
            remoteAuth.clear();remoteBase.clear();remotePages.clear();
            ++generation;history.clear();page=destinations;overlay=false;
        }
        page.pos=section=i;
        Action fn=destinations.rows[i].choose;
        fn();
    }
    bool railInput(uint32_t keys){
        using namespace PadButtons;
        if(!overlay && !rail()){
            if(!busy && !game.live() && !pcMenu && !sensitive && !reading && !mosaic.active &&
                !destinations.rows.empty() && (keys&Square)){
                overlay=true;railCursor=section;return true;
            }
            return false;
        }
        int& pos=overlay?railCursor:page.pos;
        if(keys&(Circle|Right|Square)){
            if(overlay)overlay=false;
            else {section=0;back();}
            return true;
        }
        if(keys&Triangle){if(overlay)overlay=false;search();return true;}
        int end=int(destinations.rows.size())-1;
        if(keys&L1)pos=0;
        if(keys&R1)pos=end;
        if(keys&Up)pos=std::max(0,pos-1);
        if(keys&Down)pos=std::min(end,pos+1);
        if(keys&Cross)activateTab(pos);
        return true;
    }
