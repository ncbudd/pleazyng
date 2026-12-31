// SPDX-License-Identifier: GPL-3.0-or-later
// Included in evo::kit. Match NgPlexLink on the 1200 x 675 Flutter stage.
static void pleazyngPlexLink(DrawList& list,const ui::Fonts& f,const plztv::LinkView& v,
                            float now,bool still){
    using Mode=plztv::LinkView::Mode;
    const auto bg=Color::rgb(plztv::canvas),fg=Color::rgb(plztv::platinum);
    const auto secondary=Color::rgb(plztv::textSecondary);
    const bool expired=v.mode==Mode::Expired,failed=v.mode==Mode::Failed;
    const float scale=ui::pleazyngTextScale();
    auto tr=[](const char* value){return std::string(ui::pleazyngLocalizedText(value));};
    auto label=[&](const ui::FontRef& font,const std::string& text,float x,float y,float size,
                   float width,Color color,Align align=Align::left){
        // Keep the two columns and QR quiet zone clear at large text sizes.
        float actual=std::min(size,std::max(16.f/scale,size*width/std::max(1.f,font.measure(text,size))));
        ui::text(list,font,font.fit(text,actual,width),x,y,actual,color,align);
    };
    list.rounded_rect({0,0,1920,1080},0,bg);
    ui::text(list,f.semibold,"Pleazyng",129,72,25.6f,fg);
    if(!v.clock.empty())label(f.semibold,v.clock,1843,66,20.8f,430,fg,Align::right);
    label(f.semibold,tr("Sign in to Plex"),76.8f,174,41.6f,1550,fg);

    if(failed){
        list.circle(115,262,38.4f,fg.with_alpha(.08f));
        auto alert=Color::rgb(0xEAC179);
        list.arc(115,275,13,2,-2.35f,1.57f,alert);
        list.arc(115,275,21,2,-2.35f,1.57f,alert);
        list.line(102,249,128,275,2,alert);
        label(f.semibold,tr("Could not sign in"),76.8f,354,32,850,fg);
        label(f.regular,v.notice,76.8f,397,22.4f,1550,secondary);
        if(v.seconds>0){
            list.arc(89,577,10,2,0,4.8f,secondary);
            label(f.regular,tr("Trying again in")+" "+std::to_string(v.seconds)+" s",115,584,20.8f,650,secondary);
        }
    }else{
        label(f.regular,tr("On your phone or computer, go to"),76.8f,232,22.4f,650,secondary);
        ui::text(list,f.semibold,"plex.tv/link",76.8f,291,54.4f/scale,fg);
        label(f.regular,tr("and enter this code"),76.8f,344,22.4f,650,secondary);
        for(int i=0;i<4;i++){
            Rect box{76.8f+137.6f*i,364.8f,121.6f,147.2f};
            list.bordered_rect(box,19.2f,bg,1.6f,fg.with_alpha(expired?.08f:.16f));
            if(!expired && v.code.size()==4)
                ui::text(list,f.semibold,v.code.substr(i,1),box.cx(),474,96/scale,fg,Align::center);
        }
        std::string status;
        if(expired)status=tr("This code has run out. Get a new one to carry on.");
        else if(v.code.empty())status=tr("Getting a code…");
        else{
            status=v.notice.empty() || v.notice=="Waiting for approval"?tr("Waiting for you to sign in."):v.notice;
            const std::string time=std::to_string(v.seconds/60)+":"+(v.seconds%60<10?"0":"")+std::to_string(v.seconds%60);
            if(status=="Waiting for you to sign in." && std::string(pleazyng_app_language())=="en")
                status+=" Code runs out in "+time+".";
            else status+="  "+time;
        }
        list.circle(89.6f,553.6f,12.8f,fg.with_alpha(.16f));
        list.circle(89.6f,553.6f,8.8f,bg);
        list.arc(89.6f,553.6f,12.8f,4,still || expired?0.f:now*4.f,1.8f,fg);
        label(f.regular,status,115,562,22.4f,625,secondary);

        if(v.qr || expired || v.code.empty()){
            list.rounded_rect({761.6f,208,1.6f,451.2f},0,fg.with_alpha(.1f));
            list.rounded_rect({745.6f,412.8f,33.6f,38.4f},0,bg);
            label(f.semibold,tr("or"),762.4f,440,20.8f,32,secondary,Align::center);
            label(f.regular,tr("Point your phone’s camera here"),864,232,22.4f,840,secondary);
            const Rect tile{864,256,403.2f,403.2f};
            list.rounded_rect(tile,19.2f,v.qr?fg:fg.with_alpha(.08f));
            if(v.qr){
                // Four light modules on every side. Use contiguous, integer
                // boundaries so rescaling can't leave seams between runs.
                const int span=v.qr->size+8;
                auto edge=[span](int n){return std::round((n+4)*403.f/span);};
                for(auto run:v.qr->runs){
                    const float x=edge(run.x),y=edge(run.y);
                    list.rounded_rect({tile.x+x,tile.y+y,edge(run.x+run.length)-x,edge(run.y+1)-y},0,bg);
                }
            }else if(expired){
                list.arc(tile.cx(),tile.cy()-16,15,2,0,6.28318f,secondary);
                list.line(tile.cx(),tile.cy()-26,tile.cx(),tile.cy()-16,2,secondary);
                list.line(tile.cx(),tile.cy()-16,tile.cx()+8,tile.cy()-11,2,secondary);
                label(f.semibold,tr("Run out"),tile.cx(),489,20.8f,370,secondary,Align::center);
            }
        }
    }
    auto button=[&](float x,float width,bool focus,const std::string& text,bool refresh){
        Rect r{x,failed?467.f:601.6f,width,54.4f};
        const auto color=focus?bg:fg;
        list.bordered_rect(r,10,focus?fg:fg.with_alpha(.09f),1.6f,fg.with_alpha(.08f));
        if(refresh){
            list.arc(x+39,r.y+27,8,1.9f,0,5.5f,color);
            list.line(x+45,r.y+21,x+45,r.y+16,1.9f,color);
            list.line(x+45,r.y+21,x+40,r.y+21,1.9f,color);
        }
        label(f.semibold,text,r.cx()+(refresh?13:0),r.y+35,20.8f,width-(refresh?67:32),color,Align::center);
    };
    button(81.6f,233.6f,v.newCode,failed?tr("Try again"):tr("Get a new code"),true);
    if(failed)button(344,310,v.address,tr("Add a server by address"),false);
    button(failed?682.f:344.f,268.8f,!v.newCode && !v.address,tr("Other ways to connect"),false);
}

// The Jellyfin code and approval belong to the provider. The console
// displays the current code while the existing poll request is pending.
static void pleazyngQuickConnect(DrawList& list,const ui::Fonts& f,const plztv::LinkView& v){
    const auto bg=Color::rgb(plztv::canvas),fg=Color::rgb(plztv::platinum);
    const auto muted=Color::rgb(plztv::textSecondary);
    auto text=[&](const std::string& s,float x,float y,float size,float width,bool bold=false){
        const auto& font=bold?f.semibold:f.regular;
        ui::text(list,font,fit(font,s,size,width),x,y,size,bold?fg:muted,Align::left,-size*.02f);
    };
    list.rounded_rect({0,0,1920,1080},0,bg);
    text("Pleazyng",129,72,25.6f,550,true);
    ui::text(list,f.semibold,v.clock,1843,66,20.8f,fg,Align::right);
    text(ui::pleazyngLocalizedText("Connect Jellyfin or Emby"),76.8f,174,41.6f,1670,true);
    auto host=v.server.empty()?v.service:v.server+" · "+v.service;
    text(host,108.8f,217,20.8f,1640);
    list.bordered_rect({77,206,14,14},2,fg.with_alpha(0),1.6f,muted);
    text(ui::pleazyngLocalizedText("On a device where you’re already signed in, open"),76.8f,273,22.4f,1690);
    text(ui::pleazyngLocalizedText("Settings › Quick Connect"),76.8f,321,41.6f,1680,true);
    text(ui::pleazyngLocalizedText("and enter this code"),76.8f,372,22.4f,1680);
    const float scale=ui::pleazyngTextScale();
    int count=std::clamp(v.code.empty()?6:int(v.code.size()),1,12);
    for(int i=0;i<count;++i){
        Rect r{76.8f+108.8f*i,393.6f,96,128};
        list.bordered_rect(r,19.2f,bg,1.6f,fg.with_alpha(.16f));
        if(!v.code.empty())ui::text(list,f.semibold,v.code.substr(i,1),r.cx(),486,80.f/scale,fg,Align::center);
    }
    list.arc(89.6f,563.2f,11,2,0,4.8f,muted);
    auto status=v.notice.empty() || v.notice=="Waiting for approval"?
        std::string(ui::pleazyngLocalizedText(v.code.empty()?"Getting a code…":"Waiting for you to approve this TV.")):v.notice;
    text(status,115,571,22.4f,1640);
    auto button=[&](float x,float w,const char* label,bool on){
        Rect box{x,611.2f,w,54.4f};
        list.bordered_rect(box,10,on?fg:fg.with_alpha(.09f),1.6f,fg.with_alpha(.08f));
        auto value=std::string(ui::pleazyngLocalizedText(label));
        float size=std::min(20.8f,20.8f*(w-32)/std::max(1.f,f.semibold.measure(value,20.8f)));
        ui::text(list,f.semibold,fit(f.semibold,value,size,w-24),box.cx(),646.4f,size,on?bg:fg,Align::center);
    };
    if(v.password)button(81.6f,318.4f,"Use a password instead",!v.newCode);
    button(v.password?420.8f:81.6f,208.f,"Get a new code",v.newCode || !v.password);
}

static void pleazyngPlexServers(DrawList& list,const ui::Fonts& f,const plztv::LinkView& v,
                               float now,bool still){
    const auto bg=Color::rgb(plztv::canvas),fg=Color::rgb(plztv::platinum);
    const auto muted=Color::rgb(plztv::textSecondary);
    auto tr=[](const char* s){return std::string(ui::pleazyngLocalizedText(s));};
    auto text=[&](const ui::FontRef& font,const std::string& s,float x,float y,float size,float width,Color color){
        ui::text(list,font,fit(font,s,size,width),x,y,size,color);
    };
    list.rounded_rect({0,0,1920,1080},0,bg);
    text(f.semibold,"Pleazyng",129,72,25.6f,600,fg);
    if(!v.clock.empty())ui::text(list,f.semibold,v.clock,1843,68,20.8f,fg,Align::right);
    text(f.semibold,tr(v.finding?"Sign in to Plex":"Choose a server"),76.8f,174,41.6f,1610,fg);
    if(v.finding){
        list.line(79,232,86,239,2,fg);list.line(86,239,100,222,2,fg);
        text(f.semibold,tr("Signed in to Plex"),113,240,22.4f,1100,fg);
        list.circle(111,330,32,fg.with_alpha(.16f));list.circle(111,330,28,bg);
        list.arc(111,330,30,4,still?0:now*4,1.9f,fg);
        text(f.semibold,tr("Finding your servers"),164,320,28.8f,1350,fg);
        text(f.regular,tr("Looking for available Plex Media Servers."),164,361,22.4f,1470,muted);
        for(int i=0;i<3;i++)list.rounded_rect({76.8f,417.6f+94.4f*i,832,83.2f},14,fg.with_alpha(.095f));
        list.rounded_rect({81.6f,718.4f,122,57.6f},10,fg);
        text(f.semibold,tr("Cancel"),104,756,20.8f,95,bg);
        return;
    }
    text(f.regular,tr(v.notice.c_str()),76.8f,215,22.4f,1690,muted);
    const int count=int(v.servers.size());
    const int first=std::clamp(v.selected-4,0,std::max(0,count-9));
    float y=257.6f;
    for(int i=first;i<std::min(first+9,count);++i){
        const auto& r=v.servers[i];
        bool on=v.selected==i;
        Color color=on?bg:fg;
        if(r.action && i>0 && !v.servers[i-1].action){
            y+=22;
            list.rounded_rect({76.8f,y,832,1.6f},0,fg.with_alpha(.14f));y+=14;
        }
        Rect box{76.8f,y,832,r.action?56.f:70.4f};
        if(on)list.rounded_rect(box,11,fg);
        float cy=box.cy();
        if(r.action){
            list.line(99,cy,117,cy,1.8f,color);list.line(108,cy-9,108,cy+9,1.8f,color);
            text(f.semibold,r.title,138,cy+8,22.4f,695,color);
        }else{
            for(int n:{-1,1})list.bordered_rect({98,cy+n*6-4.4f,21,8.8f},2,bg.with_alpha(0),1.6f,color);
            text(f.semibold,r.title,138,cy-3,22.4f,695,color);
            text(f.regular,r.detail,138,cy+21,19.2f,695,on?bg:muted);
            if(on){
                list.rounded_rect({953.6f,257.6f,505.6f,147.2f},18,fg.with_alpha(.075f));
                text(f.semibold,r.title,984,318,28.8f,440,fg);
                text(f.regular,r.detail,984,364,20.8f,440,muted);
            }
        }
        list.line(875,cy-6,881,cy,1.7f,color);list.line(881,cy,875,cy+6,1.7f,color);
        y+=box.h+6.4f;
    }
}
