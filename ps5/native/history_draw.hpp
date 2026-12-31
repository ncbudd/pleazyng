// SPDX-License-Identifier: GPL-3.0-or-later
static void pleazyngHistory(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,
                            const plztv::Appearance& a){
    const float x=plztv::contentLeft;
    const auto ink=Color::rgb(plztv::canvas),accent=Color::rgb(plztv::neutralAccent);
    const auto muted=Color::rgb(plztv::textTertiary),tertiary=Color::rgb(0x87909F);
    auto tile=[&](Rect r,bool focus,float radius){
        list.rounded_rect(r,radius,focus?Color::rgb(plztv::platinum):Color::rgb(0xffffff).with_alpha(.085f));
        if(focus && a.strongFocus)list.bordered_rect(r.inset(-5),radius+4,ink.with_alpha(0),4,accent);
    };
    auto label=[&](const std::string& value,float px,float py,float size,float width,Color color){
        ui::text(list,f.semibold,fit(f.semibold,value,size,width),px,py,size,color,Align::left,-size*.02f);
    };
    // ng_history_page.dart at 1.6 native units per TV logical pixel.
    const float right=1920-plztv::contentRightInset;
    const auto white=Color::rgb(plztv::platinum);
    float titleWidth=std::min(820.f,f.display.measure(v.title,41.6f,-.832f)+4);
    ui::text(list,f.display,fit(f.display,v.title,41.6f,820.f),x+(a.textSize?2.f:0.f),72,41.6f,white,Align::left,-.832f);
    label(v.historyCount,x+titleWidth+16,73,20.8f,510,muted);
    ui::text(list,f.semibold,v.clock,right,66,20.8f,white,Align::right,-.416f);
    float end=right;
    for(int i=int(v.actions.size())-1;i>=v.historyTabs;--i){
        const auto& b=v.actions[i];
        int index=i-v.historyTabs;
        // NgPill uses 16 logical pixels of padding, a 15px glyph and a 7px gap.
        constexpr float inset=25.6f,glyph=24.f,gap=11.2f;
        float width=std::clamp(f.semibold.measure(b.title,20,-.4f)+3.2f+2*inset+glyph+gap,130.f,240.f);
        float leftEdge=end-width;
        Rect button{leftEdge,112,width,54.4f};
        tile(button,b.selected,9.6f);
        auto fg=b.selected?ink:b.badge=="off"?tertiary:white;
        float x0=leftEdge+inset,y0=button.cy()-glyph/2;
        auto line=[&](float u,float v,float r,float s){list.line(x0+u,y0+v,x0+r,y0+s,1.8f,fg);};
        if(index==0){
            float play[]={x0+8,y0+5.5f,x0+18.5f,y0+12,x0+8,y0+18.5f};
            list.polygon(play,3,fg);
        }else if(index==1){
            line(5,7,19,7);line(9,7,9,5);line(9,5,15,5);line(15,5,15,7);
            line(7,7,8,20);line(8,20,16,20);line(16,20,17,7);
        }else for(int j=1;j<=3;++j)list.circle(x0+j*6,button.cy(),2.1f,fg);
        label(b.title,x0+glyph+gap,146.5f,20,width-inset-glyph-gap-14,fg);
        end=leftEdge-16;
    }
    float leftEdge=x;
    for(int i=0;i<v.historyTabs;++i){
        const auto& b=v.actions[i];
        auto font=i==v.historyTab?f.semibold:f.regular;
        float limit=(end-leftEdge)/(v.historyTabs-i)-48;
        float width=std::clamp(font.measure(b.title,20.f,-.4f),40.f,std::max(40.f,limit));
        if(b.selected)tile({leftEdge,112,width+24,54.4f},true,8);
        auto fg=b.selected?ink:i==v.historyTab?white:tertiary;
        ui::text(list,font,fit(font,b.title,20,width+12),leftEdge+12,146.4f,20,fg,Align::left,-.4f);
        if(i==v.historyTab)list.rounded_rect({leftEdge+12,162.4f,width,2.4f},1.2f,fg);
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
        }else{
            // Music glyph from ng_glyph_data.dart on the same 24-unit grid.
            float u=x+39.2f,v=mid-12;
            list.line(u+9,v+17,u+9,v+6,1.8f,muted);
            list.line(u+9,v+6,u+19,v+4,1.8f,muted);
            list.line(u+19,v+4,u+19,v+15,1.8f,muted);
            for(int j=0;j<2;j++){
                list.circle(u+6.5f+10*j,v+17-2*j,3.4f,muted);
                list.circle(u+6.5f+10*j,v+17-2*j,1.6f,Color::rgb(0x101115));
            }
        }
        label(row.title,x+99,mid+(row.description.empty()?7:-4.6f)*scale,20,right-x-360,fg);
        ui::text(list,f.regular,fit(f.regular,row.description,19.2f,right-x-360),
                 x+99,mid+21*scale,19.2f,secondary,Align::left,-.384f);
        ui::text(list,f.regular,fit(f.regular,row.badge,18.4f,235),
                 right-19,mid+6.5f*scale,18.4f,secondary,Align::right,-.368f);
    }
    if(v.total && !v.hint.empty())label(v.hint,x,1045,18,right-x,muted);
}
