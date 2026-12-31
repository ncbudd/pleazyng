// SPDX-License-Identifier: GPL-3.0-or-later
// NgProfilePicker, NgAvatar and NgPinPanel share the same 1200 x 675 canvas.
static void pleazyngPicker(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,
                            const plztv::Appearance& a){
    const auto& p=v.picker;
    const auto ink=Color::rgb(plztv::canvas),fg=Color::rgb(plztv::platinum);
    const auto sub=Color::rgb(plztv::textSecondary),quiet=Color::rgb(plztv::textTertiary);
    const float scale=a.textScale();
    auto text=[&](const std::string& value,float x,float y,float size,float width,Color color,
                  Align align=Align::left,bool bold=true){
        const auto& font=bold?f.semibold:f.regular;
        float sz=std::min(size,std::max(16.f/scale,size*width/std::max(1.f,font.measure(value,size))));
        ui::text(list,font,fit(font,value,sz,width),x,y,sz,color,align,-.02f*sz);
    };
    auto avatar=[&](const plztv::Picker::Tile& tile,float x,float y,float r,bool ring){
        if(ring){
            list.circle(x,y,r+(a.strongFocus?13:9),fg);
            list.circle(x,y,r+4,ink);
        }
        list.circle(x,y,r,tile.add?Color::rgb(0x1a1b1e):Color::rgb(tile.tone));
        if(tile.add){
            for(int i=0;i<60;++i)list.arc(x,y,r,1.8f,i*.10472f,.058f,quiet);
            list.line(x-20,y,x+20,y,3,fg);list.line(x,y-20,x,y+20,3,fg);
        }else if(!tile.name.empty()){
            auto glyph=tile.name.substr(0,1);
            for(size_t i=1;i<tile.name.size() && (static_cast<unsigned char>(tile.name[i])&192)==128;++i)
                glyph+=tile.name[i];
            if(glyph[0]>='a' && glyph[0]<='z')glyph[0]=char(glyph[0]-'a'+'A');
            text(glyph,x,y+.29f*r,.8f*r/scale,1.6f*r,fg,Align::center);
        }
        if(tile.locked){
            float bx=x+r-17,by=y+r-17;
            list.circle(bx,by,23.2f,ink);list.circle(bx,by,20.8f,Color::rgb(0x28292c));
            list.bordered_rect({bx-8,by-2,16,12},3,ink.with_alpha(0),1.9f,fg);
            list.arc(bx,by-3,5.5f,2,3.14159f,3.14159f,fg);
        }
    };
    list.rounded_rect({0,0,1920,1080},0,ink);
    text(v.title,76.8f,82,41.6f,730,fg);
    if(!v.heading.empty())text(v.heading,90+std::min(730.f,f.semibold.measure(v.title,41.6f)),82,20.8f,470,quiet);
    text(v.clock,1843,66,20.8f,245,fg,Align::right);
    constexpr int cols=plztv::Picker::columns;
    const int rows=(int(p.tiles.size())+cols-1)/cols;
    const float height=(rows-1)*plztv::profile_pitchY+224.f+(v.actions.empty()?0:90.f);
    const float top=rows>=3 && !p.pad?plztv::profile_gridTop:std::max(plztv::profile_gridTop,121.6f+(868.8f-height)*.5f);
    for(int i=0;i<int(p.tiles.size());++i){
        const auto& tile=p.tiles[i];
        const float x=166.4f+i%cols*plztv::profile_pitchX,y=top+i/cols*plztv::profile_pitchY;
        bool on=!p.pad && p.selected==i;
        avatar(tile,x,y+76.8f,on?81.4f:76.8f,on);
        text(tile.name,x,y+(on?199:193),22.4f,179, on?fg:sub,Align::center);
        text(tile.caption,x,y+(on?226:220),19.2f,179,on?sub:quiet,Align::center,false);
    }
    if(!v.actions.empty()){
        float w=(1766.f+16)/v.actions.size()-16;
        for(size_t i=0;i<v.actions.size();++i){
            auto& action=v.actions[i];
            Rect box{76.8f+i*(w+16),top+(rows-1)*plztv::profile_pitchY+252,w,57.6f};
            list.rounded_rect(box,10,action.selected?fg:fg.with_alpha(.09f));
            auto label=action.title;
            if(!action.badge.empty())label+=" · "+action.badge;
            text(label,box.cx(),box.cy()+7*scale,20.8f,w-32,action.selected?ink:fg,Align::center);
        }
    }
    if(!v.hint.empty())text(v.hint,76.8f,1030,19.2f,1730,quiet,Align::left,false);
    if(!p.pad || p.selected<0 || p.selected>=int(p.tiles.size()))return;
    list.rounded_rect({0,0,1920,1080},0,Color::rgb(0x050608).with_alpha(158.f/255.f));
    const Rect panel{592,303.2f,736,473.6f};
    list.bordered_rect(panel,22.4f,Color::rgb(0x101115),1.6f,Color::rgb(0x27282c));
    const float x=panel.x+44.8f;
    avatar(p.tiles[p.selected],x+57.6f,panel.y+105.6f,57.6f,false);
    text(v.query,x,panel.y+220,32,336,fg);
    auto error=Color::rgb(0xff786e);
    for(int i=0;i<4;i++){
        float cx=x+11.2f+i*44.8f,cy=panel.y+267.2f;
        list.circle(cx,cy,11.2f,p.wrong?error:fg);
        if(i>=p.dots)list.circle(cx,cy,8.6f,Color::rgb(0x101115));
    }
    text(ui::pleazyngLocalizedText(p.wrong?"That PIN isn’t right":"Opens after the fourth digit."),
         x,panel.y+328,20,336,p.wrong?error:sub,Align::left,p.wrong);
    if(p.wrong)text(ui::pleazyngLocalizedText("Try again."),x,panel.y+363,19.2f,336,quiet,Align::left,false);
    for(int i=0;i<12;++i){
        if(i==9)continue;
        bool on=i==p.key;
        Rect key{panel.x+398.4f+i%3*99.2f,panel.y+94.4f+i/3*75.2f,89.6f,64};
        if(on)list.bordered_rect(key.inset(-4),14,ink.with_alpha(0),a.strongFocus?5:3,fg);
        list.rounded_rect(key,10,fg.with_alpha(on?.24f:.09f));
        if(i==11){
            float cx=key.cx(),cy=key.cy();
            list.bordered_rect({cx-10,cy-8,22,16},4,ink.with_alpha(0),2,fg);
            list.line(cx-4,cy-4,cx+5,cy+4,2,fg);list.line(cx-4,cy+4,cx+5,cy-4,2,fg);
        }else text(i==10?"0":std::to_string(i+1),key.cx(),key.cy()+9.6f*scale,25.6f,72,fg,Align::center);
    }
}
