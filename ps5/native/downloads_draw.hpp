// SPDX-License-Identifier: GPL-3.0-or-later
static void pleazyngDownloads(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,
                              const plztv::Appearance& a,uint32_t download,uint32_t folder){
    const auto ink=Color::rgb(plztv::canvas),white=Color::rgb(plztv::platinum);
    const auto muted=Color::rgb(plztv::textBody),quiet=Color::rgb(plztv::textQuiet);
    const float x=plztv::contentLeft,right=1920-plztv::contentRightInset,factor=a.textScale();
    auto label=[&](const std::string& s,float left,float y,float size,float max,Color fg,
                   bool bold=false,Align align=Align::left){
        auto& face=bold?f.semibold:f.regular;
        if(!s.empty() && max>0)ui::text(list,face,fit(face,s,size,max),left,y,size,fg,align,-size*.02f);
    };
    auto focus=[&](Rect r){
        list.rounded_rect(r,plztv::tabFocusRadius,white);
        if(a.strongFocus)list.bordered_rect(r.inset(-4),12,ink.with_alpha(0),4,Color::rgb(plztv::neutralAccent));
    };
    list.rounded_rect({0,0,1920,1080},0,ink);
    float width=std::min(684.f,f.semibold.measure(v.title,41.6f)+6);
    label(v.title,x,72,41.6f,width,white,true);
    label(v.hint,x+width+16,73,20.8f,right-x-width-20,muted);
    // Transfers and files have different commands. Keep every command in
    // controller order and reserve space for filter and status values.
    float edge=x;
    for(size_t i=0;i<v.actions.size();i++){
        const auto& r=v.actions[i];
        bool tool=i>=(v.queue?3u:2u);
        std::string title=r.title;
        if(!r.badge.empty())title+=(v.queue && !i?"  ":"  ·  ")+r.badge;
        if(i==(v.queue?3u:2u)){
            float tools=0;
            for(size_t j=i;j<v.actions.size();j++)
                tools+=std::min(370.f,f.semibold.measure(v.actions[j].title,20.8f)+45)+16;
            edge=std::max(edge,right-tools+16);
        }
        float available=(right-edge+16)/(v.actions.size()-i)-16;
        float w=std::min(available,f.semibold.measure(title,20.8f)+45);
        Rect button{edge,112,w,54.4f};
        if(r.selected)focus(button);
        else if(tool)list.rounded_rect(button,9.6f,white.with_alpha(.09f));
        label(title,edge+15,button.cy()+7*factor,20.8f,w-28,r.selected?ink:tool || !i?white:quiet,r.selected || tool || !i);
        if(!i && w>30)list.rounded_rect({edge+15,162,w-30,2.4f},1.2f,r.selected?ink:white);
        edge+=w+16;
    }
    if(v.rows.empty())label(v.queue?"No transfers in the queue":"No items",x,266,25,1380,muted);
    float pitch=a.textSize?126.f:v.queue?99.2f:67.2f;
    for(size_t i=0;i<v.rows.size();i++){
        const auto& r=v.rows[i];
        Rect box{x,188.8f+i*pitch,right-x,pitch-(v.queue?0.f:6.4f)};
        const float cy=box.cy();
        if(r.selected)focus(box);
        auto fg=r.selected?ink:white,sub=r.selected?ink:muted;
        float left=x+19.2f;
        bool progress=v.queue && v.first==0 && !i && v.percent>=0;
        if(v.queue){
            list.rounded_rect({left,cy-32,64,64},10,sub.with_alpha(.12f));
            if(i<v.albumTexture.size() && v.albumTexture[i] && v.albumArt[i] &&
               v.albumArt[i]->width>0 && v.albumArt[i]->height>0){
                const auto& art=*v.albumArt[i];
                float u=std::min(1.f,float(art.height)/art.width),t=std::min(1.f,float(art.width)/art.height);
                list.image(v.albumTexture[i],{left,cy-32,64,64},{(1-u)*.5f,(1-t)*.5f,u,t},Color::rgb(0xffffff),10);
            }else if(download)list.image(download,{left+16,cy-16,32,32},::hui::gfx::kFullUv,sub);
            left+=80;
        }else if(r.badge.empty()){
            if(folder)list.image(folder,{left,cy-10,20,20},::hui::gfx::kFullUv,sub);
            left+=40;
        }else left+=74;
        auto end=right-(progress || r.queued?540.f:325.f);
        label(r.title,left,cy+(v.queue?-3:7)*factor,20.8f,end-left,fg,true);
        if(v.queue)label(r.description,left,cy+21*factor,19.2f,end-left,sub);
        else label(r.description,right-305,cy+7*factor,19.2f,144,sub);
        if(progress || r.queued){
            Rect bar{right-477,cy-3.2f,224,6.4f};
            list.rounded_rect(bar,3.2f,sub.with_alpha(.29f));
            bar.w*=progress?std::clamp(v.percent,0,100)/100.f:0.f;
            if(bar.w>0)list.rounded_rect(bar,3.2f,fg);
        }
        if(r.failed && !r.selected)fg=Color::rgb(0xff8888);
        label(r.badge,right-19,cy+8*factor,20.8f,v.queue?218:134,fg,true,Align::right);
    }
    if(!v.queueNotice.empty()){
        float y=188.8f+std::max(1,int(v.rows.size()))*pitch+22.4f;
        if(y+70<995){
            Rect notice{x,y,std::min(right-x,1024.f*factor),70};
            list.bordered_rect(notice,22.4f,white.with_alpha(.055f),1.6f,white.with_alpha(.12f));
            label("!",x+32,notice.cy()+8*factor,24,20,Color::rgb(0xf7be62),true,Align::center);
            label(v.queueNotice,x+57.6f,notice.cy()+8*factor,20.8f,notice.w-82,muted);
        }else if(v.heading.empty())label(v.queueNotice,x,1020,20,1240,muted);
    }
    label(v.heading,x,1020,20,1240,muted);
    if(v.total>int(v.rows.size()))label(std::to_string(v.first+1)+" – "+std::to_string(v.first+int(v.rows.size()))+
        " / "+std::to_string(v.total),right,1020,20,410,muted,false,Align::right);
}
