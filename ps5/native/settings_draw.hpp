// SPDX-License-Identifier: GPL-3.0-or-later
// ng_settings.dart uses one persistent category list for both focus owners.
template<class Icon>
static void pleazyngSettings(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,
                              const plztv::Appearance& a,Icon icon){
    const auto ink=Color::rgb(plztv::canvas),white=Color::rgb(plztv::platinum);
    const auto muted=Color::rgb(plztv::textBody),secondary=Color::rgb(plztv::textSecondary);
    const auto accent=Color::rgb(plztv::neutralAccent);
    const float factor=a.textScale(),x=plztv::settingsCategoryLeft,w=plztv::settingsCategoryWidth;
    const float pane=plztv::settingsPaneLeft,right=1920-plztv::settingsRightInset;
    auto text=[&](const ui::FontRef& font,const std::string& s,float left,float baseline,float size,float width,
                  Color color,Align align=Align::left){
        if(!s.empty() && width>0)ui::text(list,font,fit(font,s,size,width),left,baseline,size,color,align);
    };
    auto focus=[&](Rect r,float radius){
        list.rounded_rect(r,radius,white);
        if(a.strongFocus)list.bordered_rect(r.inset(-4),radius+4,ink.with_alpha(0),4,accent);
    };
    list.rounded_rect({0,0,1920,1080},0,ink);
    list.rounded_rect({plztv::settingsDivider,0,1.6f,1080},0,white.with_alpha(.07f));
    text(f.semibold,v.title,plztv::contentLeft,61,28,w-22,white);
    text(f.semibold,v.heading,pane,61,28,right-pane-(v.clock.empty()?0:220),white);
    text(f.semibold,v.clock,1920-plztv::contentRightInset,66,20.8f,205,white,Align::right);
    static constexpr const char* icons[]={
        "ng_search","ng_users","ng_server","ng_play","ng_sub","ng_grid","ng_pic","ng_remote",
        "ng_live","ng_download","ng_link","ng_lock","ng_globe","ng_bell","ng_wrench","ng_help","ng_info"
    };
    int current=0;
    for(size_t i=0;i<v.sections.size();i++)if(v.sections[i].selected)current=int(i);
    float pitch=(plztv::settingsCategoryHeight+3.2f)*factor;
    int count=int((1060-plztv::settingsCategoryTop)/pitch);
    // Search belongs to category navigation. Once the pane owns focus,
    // keep the category list aligned with the first TV settings row.
    int begin=v.settings || current==0?0:1;
    int first=std::clamp(current-count/2,begin,std::max(begin,int(v.sections.size())-count));
    for(int i=first;i<std::min(first+count,int(v.sections.size()));i++){
        const auto& r=v.sections[i];
        const bool on=r.selected && v.settings;
        const auto color=on?ink:r.selected?white:secondary;
        Rect box{x,plztv::settingsCategoryTop+(i-first)*pitch,w,pitch-3.2f};
        if(on)focus(box,plztv::tabFocusRadius);
        else if(r.selected){
            list.rounded_rect(box,plztv::tabFocusRadius,white.with_alpha(.085f));
            list.rounded_rect({x,box.y+8,4.8f,box.h-16},2.4f,white);
        }
        if(i<int(sizeof(icons)/sizeof(*icons))){
            auto id=icon(std::string("../icons/icon_")+icons[i]+".png");
            if(id)list.image(id,{x+20.8f,box.cy()-10.4f,20.8f,20.8f},::hui::gfx::kFullUv,color);
        }
        const float titleWidth=(r.selected?f.semibold:f.regular).measure(r.title,20.8f);
        // Give the label priority. In compact layouts hide the secondary
        // badge when it would clip a category name.
        const float room=w-86-std::min(titleWidth,w-86);
        float badge=r.badge.empty() || room<72?0:std::min(room,f.regular.measure(r.badge,19.2f)+15);
        float baseline=box.cy()+7.5f*factor;
        text(r.selected?f.semibold:f.regular,r.title,x+60.8f,baseline,20.8f,w-80-badge,color);
        text(f.regular,r.badge,x+w-19.2f,baseline,19.2f,badge-10,on?ink:secondary,Align::right);
    }
    if(v.rows.empty())text(f.regular,v.hint,pane,166,22.4f,right-pane,muted);
    const float rowPitch=a.textSize?109.f:v.settings || !v.version.empty()?72.f:76.8f;
    float y=plztv::settingsTop+(v.settings?12.8f:0.f);
    if(!v.version.empty()){
        auto logo=icon("../icons/icon_pleazyng_compact.png");
        if(logo)list.image(logo,{pane+16,y+4,70.4f,70.4f},::hui::gfx::kFullUv,Color::rgb(0xffffff));
        text(f.semibold,"Pleazyng",pane+108,y+36,28.8f,510,white);
        text(f.regular,v.version,pane+108,y+70,19.2f,800,secondary);
        y+=108.8f;
    }
    const int colors[]={0xffffff,0xffed56,0x5aebff,0x7afd78};
    for(size_t i=0;i<v.rows.size();i++){
        const auto& r=v.rows[i];
        const int index=v.first+int(i);
        if(v.example.size>=0 && i+1==v.rows.size()){
            const auto& s=v.example;
            const float h=a.textSize?188.f:240.f;
            text(f.semibold,ui::pleazyngLocalizedText("Preview"),pane+19.2f,y+26,17.6f,right-pane-38.4f,secondary);
            Rect preview{pane+19.2f,y+51.2f,right-pane-38.4f,h};
            // Match the three stops in SubtitleStylePreview. HUI gradients
            // run along a single axis. Clip the inner rounded ends at the join.
            const auto light=Color::rgb(0x8c93a0);
            float mid=preview.x+.55f*preview.w;
            list.push_clip({preview.x,preview.y,mid-preview.x,preview.h});
            list.gradient_rect_h({preview.x,preview.y,mid-preview.x+20,h},19.2f,Color::rgb(0x1b2430),light);
            list.pop_clip();
            list.push_clip({mid,preview.y,preview.x+preview.w-mid,preview.h});
            list.gradient_rect_h({mid-20,preview.y,preview.x+preview.w-mid+20,h},19.2f,light,Color::rgb(0x0b0d12));
            list.pop_clip();
            auto line=std::string(ui::pleazyngLocalizedText("The quick brown fox jumps over the lazy dog"));
            const auto& font=s.face==3?f.semibold:f.regular;
            // The player's caption_size values are in 1920-wide units.
            constexpr float sizes[]={40,50,60,72};
            const float size=sizes[std::clamp(s.size,0,3)]*preview.w/(1920.f*factor);
            float baseline=preview.y+h-22-std::clamp(s.lift,0,2)*h*.22f;
            float span=std::min(preview.w-32,font.measure(line,size)+24);
            if(s.background==0)
                list.rounded_rect({preview.cx()-span/2,baseline-size*factor,span,size*factor*1.4f},4,ink.with_alpha(.78f));
            if(s.background==1 || s.background==2){
                for(float offset:{-1.8f,1.8f}){
                    if(s.background==1 && offset<0)continue;
                    text(font,line,preview.cx()+offset,baseline+2,size,span-16,ink,Align::center);
                    if(s.background==2)text(font,line,preview.cx()+offset,baseline-2,size,span-16,ink,Align::center);
                }
            }
            text(font,line,preview.cx(),baseline,size,span-16,Color::rgb(colors[std::clamp(s.color,0,3)]),Align::center);
            y+=h+70.4f;
        }
        const bool caption=(current==4 && r.toggle>=0) || (current==12 && index==2) ||
            (current==1 && index==2);
        const float extra=caption && !a.textSize?11.2f:0;
        Rect box{pane,y,right-pane,(a.textSize?102.6f:68.8f)+extra};
        y+=rowPitch+extra;
        const auto color=r.selected?ink:white,sub=r.selected?ink:muted;
        if(r.selected)focus(box,10);
        else list.bordered_rect(box,10,Color::rgb(0x111215),1.6f,Color::rgb(0x222326));
        const float cy=box.cy(),end=right-19.2f;
        float padding=58;
        const bool segment=v.sections.size()>12 && v.sections[12].selected && (index==1 || index==5);
        if(segment){
            float at=end;
            for(int j=2;j>=0;j--){
                const char* key=index==1?plztv::textSizeName(j):plztv::clockFormatName(plztv::ClockFormat(j));
                auto label=std::string(ui::pleazyngLocalizedText(key));
                float width=std::clamp(f.semibold.measure(label,20.8f)+38.f,120.f,210.f);
                Rect option{at-width,cy-21.f*factor,width,42.f*factor};
                bool chosen=label==r.badge;
                if(index==5 && (label=="12-hour" || label=="24-hour"))label[2]=' ';
                if(chosen)list.rounded_rect(option,option.h/2, color.with_alpha(.14f));
                text(chosen?f.semibold:f.regular,label,option.cx(),cy+8*factor,20.8f,width-16,color,Align::center);
                at-=width+6;
            }
            padding=end-at+32;
        }else if(v.example.size>=0 && (index==0 || index==4)){
            bool scale=index==0;
            const float t=scale?std::clamp(v.example.size,0,3)/3.f:std::clamp(v.example.lift,0,2)/2.f;
            const float stop=end-std::clamp(f.regular.measure(r.badge,22.4f)+28,92.f,290.f);
            list.rounded_rect({stop-224,cy-3,224,6},3,color.with_alpha(.25f));
            if(t>0)list.rounded_rect({stop-224,cy-3,224*t,6},3,color);
            list.circle(stop-224+224*t,cy,9.6f,color);
            text(f.regular,r.badge,end,cy+8*factor,22.4f,end-stop-8,color,Align::right);
            padding=end-stop+264;
        }else if(v.example.size>=0 && index==1){
            list.bordered_rect({end-100,cy-17,64,34},8,Color::rgb(colors[std::clamp(v.example.color,0,3)]),
                               1.6f,color.with_alpha(.6f));
            list.line(end-10,cy-5,end-5,cy,1.8f,sub);
            list.line(end-5,cy,end-10,cy+5,1.8f,sub);
            text(f.regular,r.badge,end-118,cy+8*factor,22.4f,204,color,Align::right);
            padding=346;
        }else if(r.stepper){
            const float width=140*factor;
            Rect track{end-width,cy-21*factor,width,42*factor};
            list.rounded_rect(track,track.h/2,color.with_alpha(.08f));
            for(int dir:{-1,1}){
                const float tip=track.cx()+dir*(width*.5f-18.f);
                list.line(tip-dir*5,cy-5,tip,cy,1.8f,sub);
                list.line(tip-dir*5,cy+5,tip,cy,1.8f,sub);
            }
            text(f.semibold,r.badge,track.cx(),cy+8*factor,20.8f,width-50,color,Align::center);
            padding=width+32;
        }else if(r.toggle>=0){
            const auto track=r.toggle?color:color.with_alpha(.21f);
            list.rounded_rect({end-60.8f,cy-17.6f,60.8f,35.2f},17.6f,track);
            list.circle(end-(r.toggle?17.6f:43.2f),cy,12.8f,r.toggle?(r.selected?white:ink):color);
            padding=110;
        }else{
            const float bw=std::min(456.f,f.regular.measure(r.badge,22.4f)+4);
            text(f.regular,r.badge,end-31,cy+8*factor,22.4f,bw,r.selected?ink:secondary,Align::right);
            // The controller font atlas does not contain U+203A.
            list.line(end-10,cy-5,end-5,cy,1.8f,sub);
            list.line(end-5,cy,end-10,cy+5,1.8f,sub);
            padding+=bw;
        }
        // Keep descriptions for choices that need context. A switch's
        // value already has a visual representation on the right.
        bool detail=!segment && !r.description.empty() && (r.toggle<0 || caption) && r.description!=r.badge;
        text(f.semibold,r.title,pane+19.2f,cy+(detail?-4:8)*factor,22.4f,box.w-padding-27,color);
        if(detail)text(f.regular,r.description,pane+19.2f,cy+21*factor,20.8f,box.w-padding-27,sub);
    }
    if(v.total>int(v.rows.size())){
        const float track=v.rows.size()*rowPitch-6.4f;
        list.rounded_rect({right+13,plztv::settingsTop+track*v.first/v.total,4,track*v.rows.size()/v.total},2,muted);
    }
}
