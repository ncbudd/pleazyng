// SPDX-License-Identifier: GPL-3.0-or-later
static void pleazyngHistory(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,
                            const plztv::Appearance& a,uint32_t trash,uint32_t icon){
    const float x=plztv::contentLeft;
    const auto ink=Color::rgb(plztv::canvas),accent=Color::rgb(plztv::neutralAccent);
    const auto muted=Color::rgb(plztv::textTertiary),tertiary=Color::rgb(0x87909F);
    auto tile=[&](Rect r,bool focus,float radius){
        list.rounded_rect(r,radius,focus?Color::rgb(plztv::platinum):Color::rgb(0xffffff).with_alpha(.084f));
        if(focus && a.strongFocus)list.bordered_rect(r.inset(-5),radius+4,ink.with_alpha(0),4,accent);
    };
    auto label=[&](const std::string& value,float px,float py,float size,float width,Color color){
        ui::text(list,f.semibold,fit(f.semibold,value,size,width),px,py,size,color);
    };
    // ng_history_page.dart at 1.6 native units per TV logical pixel.
    const float right=1920-plztv::contentRightInset;
    const auto white=Color::rgb(plztv::platinum);
    float titleWidth=std::min(820.f,f.display.measure(v.title,41.6f)+4);
    ui::text(list,f.display,fit(f.display,v.title,41.6f,titleWidth),x+(a.textSize?2.f:0.f),72,41.6f,white);
    label(v.historyCount,x+titleWidth+16,73,20.8f,510,muted);
    ui::text(list,f.semibold,v.clock,right,66,20.8f,white,Align::right);
    float end=right;
    for(int i=int(v.actions.size())-1;i>=v.historyTabs;--i){
        const auto& b=v.actions[i];
        int index=i-v.historyTabs;
        float width=std::clamp(f.semibold.measure(b.title,20)+77.f,130.f,240.f);
        float leftEdge=end-width;
        Rect button{leftEdge,112,width,54.4f};
        tile(button,b.selected,9.6f);
        auto fg=b.selected?ink:b.badge=="off"?tertiary:white;
        if(index==0)list.triangle({leftEdge+29,132,12,14},fg,0,1.570796f);
        else if(index==1){
            if(trash)
                list.image(trash,{leftEdge+25,129,20,20},::hui::gfx::kFullUv,fg);
        }else for(int j=0;j<3;++j)list.circle(leftEdge+26+j*7,139,2.1f,fg);
        label(b.title,leftEdge+49,146.5f,20,width-62,fg);
        end=leftEdge-16;
    }
    float leftEdge=x;
    for(int i=0;i<v.historyTabs;++i){
        const auto& b=v.actions[i];
        auto font=i==v.historyTab?f.semibold:f.regular;
        float limit=(end-leftEdge)/(v.historyTabs-i)-48;
        float width=std::clamp(font.measure(b.title,20.8f)+2,40.f,std::max(40.f,limit));
        if(b.selected)tile({leftEdge,112,width+24,54.4f},true,8);
        auto fg=b.selected?ink:i==v.historyTab?white:tertiary;
        ui::text(list,font,fit(font,b.title,20.8f,width),leftEdge+12,147,20.8f,fg);
        if(i==v.historyTab)list.rounded_rect({leftEdge+12,162,width,2.4f},1.2f,fg);
        leftEdge+=width+52.8f;
    }
    if(!v.total)ui::text(list,f.regular,fit(f.regular,v.hint,25,1320),(x+right)/2,548,25,muted,Align::center);
    float pitch=a.textSize?128.f:89.6f;
    float scale=a.textScale();
    for(size_t i=0;i<v.rows.size();++i){
        const auto& row=v.rows[i];
        float y=195.2f+pitch*i,mid=y+(pitch-6.4f)*.5f;
        if(row.selected){
            Rect rect{x,y,right-x,pitch-6.4f};
            list.rounded_rect(rect,9.6f,white);
            if(a.strongFocus)list.bordered_rect(rect.inset(-5),13,ink.with_alpha(0),4,accent);
        }
        auto fg=row.selected?ink:white,secondary=row.selected?Color::rgb(0x4b5563):muted;
        list.rounded_rect({x+19.2f,mid-32,64,64},0,Color::rgb(0x101115));
        if(i<v.albumTexture.size() && v.albumTexture[i] && v.albumArt[i]){
            const auto& image=*v.albumArt[i];
            float u=std::min(1.f,float(image.height)/image.width),h=std::min(1.f,float(image.width)/image.height);
            list.image(v.albumTexture[i],{x+19.2f,mid-32,64,64},{(1-u)*.5f,(1-h)*.5f,u,h},white,6.4f);
        }else if(icon)
            list.image(icon,{x+41,mid-10,20,20},::hui::gfx::kFullUv,muted);
        label(row.title,x+99,mid+(row.description.empty()?7:-6)*scale,20,right-x-360,fg);
        ui::text(list,f.regular,fit(f.regular,row.description,19.2f,right-x-360),
                 x+99,mid+20*scale,19.2f,secondary);
        ui::text(list,f.semibold,fit(f.semibold,row.badge,19.2f,235),
                 right-19,mid+6*scale,19.2f,secondary,Align::right);
    }
    if(v.total && !v.hint.empty())label(v.hint,x,1045,18,right-x,muted);
}
