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
        label(f.semibold,tr("Could not sign in"),76.8f,286,32,850,fg);
        label(f.regular,v.notice,76.8f,352,22.4f,1470,secondary);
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
            }else if(expired)label(f.semibold,tr("Run out"),tile.cx(),468,25.6f,370,secondary,Align::center);
        }
    }
    auto button=[&](float x,float width,bool focus,const std::string& text,bool refresh){
        Rect r{x,failed?405.f:601.6f,width,54.4f};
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
