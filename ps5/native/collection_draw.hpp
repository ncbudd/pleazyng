// SPDX-License-Identifier: GPL-3.0-or-later
// The left column keeps collection actions available while the tracks scroll.
static void pleazyngCollection(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,
                               const plztv::Appearance& a,uint32_t cover,uint32_t background,uint32_t speaker){
    const auto white=Color::rgb(plztv::platinum),ink=Color::rgb(plztv::canvas);
    const auto muted=Color::rgb(plztv::textBody),secondary=Color::rgb(plztv::textSecondary);
    auto label=[&](const std::string& value,float x,float y,float size,float width,Color color,
                   bool bold=true,Align align=Align::left){
        const auto& face=bold?f.semibold:f.regular;
        ui::text(list,face,fit(face,value,size,width),x,y,size,color,align,-size*.02f);
    };
    auto tile=[&](Rect r,bool selected){
        list.rounded_rect(r,9.6f,selected?white:white.with_alpha(.087f));
        if(selected && a.strongFocus)
            list.bordered_rect(r.inset(-4),13.6f,ink.with_alpha(0),4,Color::rgb(plztv::neutralAccent));
    };
    list.rounded_rect({0,0,1920,1080},0,ink);
    if(background && !a.solid)list.image(background,{0,0,1920,1080},::hui::gfx::kFullUv,Color::rgb(0xffffff));
    constexpr float x=76.8f,right=1843.2f;
    const float factor=a.textScale(),gutter=16,controlHeight=a.textSize?68:54.4f;
    const float step=controlHeight+12.8f;
    // Long playlists can expose additional provider actions. Keep the
    // focused action on screen at the user's preferred text scale.
    int selected=0;
    for(size_t i=0;i<v.actions.size();++i)if(v.actions[i].selected)selected=int(i);
    const int count=(a.textSize?6:8)*(v.actionGrid?2:1);
    int start=std::clamp(selected-count/2,0,std::max(0,int(v.actions.size())-count));
    float edge=a.textSize?254.f:320.f;
    Rect art{x,x,edge,edge};
    auto image=v.albumArt.front();
    if(cover && image && image->width>0 && image->height>0){
        float u=std::min(1.f,float(image->height)/image->width),t=std::min(1.f,float(image->width)/image->height);
        list.image(cover,art,{(1-u)*.5f,(1-t)*.5f,u,t},Color::rgb(0xffffff),22.4f);
    }else{
        list.gradient_rect(art,22.4f,white.with_alpha(.12f),white.with_alpha(.035f));
        if(speaker)list.image(speaker,{art.cx()-45,art.cy()-45,90,90},::hui::gfx::kFullUv,muted);
    }
    label(v.clock,right,66,20.8f,250,white,true,Align::right);
    const float top=art.y+edge+gutter;
    label(v.title,x,top+44,41.6f,405,white);
    auto countText=std::to_string(v.total)+" "+ui::pleazyngLocalizedText(v.total==1?"track":"tracks");
    if(!v.duration.empty())countText+="  ·  "+v.duration;
    label(v.subtitle.empty()?countText:v.subtitle,x,top+86,22.4f,405,secondary,false);
    if(!v.subtitle.empty())label(countText,x,top+116,20,405,muted,false);
    float first=top+(v.actionGrid?172.f:150.f);
    for(int i=start;i<std::min(start+count,int(v.actions.size()));i++){
        const auto& r=v.actions[i];
        int columns=v.actionGrid?2:1;
        float width=v.actionGrid?188.f:388.f;
        Rect button{x+((i-start)%columns)*(width+12),first+((i-start)/columns)*step,width,controlHeight};
        tile(button,r.selected);
        float badge=r.badge.empty()?0:std::min(100.f,f.regular.measure(r.badge,19.2f)+14);
        if(v.actionGrid && !badge)
            label(r.title,button.cx(),button.cy()+7*factor,20,width-20,r.selected?ink:white,true,Align::center);
        else{
            label(r.title,button.x+19,button.cy()+7*factor,20,width-38-badge,r.selected?ink:white);
            label(r.badge,button.x+width-19,button.cy()+7*factor,19.2f,badge,r.selected?ink:muted,false,Align::right);
        }
    }
    const float left=505.6f,pitch=a.textSize?116:67.2f;
    if(!v.total)label(v.hint,left+24,148,23,1240,muted,false);
    for(size_t i=0;i<v.rows.size();++i){
        const auto& r=v.rows[i];
        Rect box{left,107.2f+i*pitch,right-left,pitch-4.8f};
        if(r.selected)tile(box,true);
        auto text=r.selected?ink:white,sub=r.selected?ink:muted;
        auto cy=box.cy();
        label(std::to_string(v.first+int(i)+1),left+41,cy+8*factor,22.4f,69,sub,false,Align::center);
        label(r.title,left+68,cy+(r.description.empty()?7:-5)*factor,20,box.w-315,text);
        label(r.description,left+68,cy+18*factor,18.4f,box.w-315,sub,false);
        label(r.badge,right-19,cy+7*factor,20,205,text,true,Align::right);
    }
    if(v.total>int(v.rows.size()))label(std::to_string(v.first+1)+" – "+std::to_string(v.first+int(v.rows.size()))+
        " / "+std::to_string(v.total),right,1019,20,410,muted,false,Align::right);
}
