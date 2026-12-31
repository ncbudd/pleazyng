// SPDX-License-Identifier: GPL-3.0-or-later
// The TV welcome list and its non-interactive instructions share one focus.
// Coordinates follow ng_welcome.dart and ng_glyph_data.dart.
static void plzWelcomeIcon(DrawList& list,const std::string& kind,float cx,float cy,Color color){
    auto line=[&](float x,float y,float a,float b){list.line(cx+x,cy+y,cx+a,cy+b,1.9f,color);};
    auto box=[&](float x,float y,float w,float h,float radius=2.f){
        list.bordered_rect({cx+x,cy+y,w,h},radius,color.with_alpha(0),1.8f,color);
    };
    if(kind=="plex"){
        box(-9,-8,18,16);line(-4,-7,-4,7);line(4,-7,4,7);
        for(int y:{-3,3}){line(-9,y,-4,y);line(4,y,9,y);}
    }else if(kind=="address"){
        line(-3,3,3,-3);
        list.arc(cx-3,cy+3,4,2,.78f,3.14f,color);list.arc(cx+3,cy-3,4,2,3.92f,3.14f,color);
        line(-6,1,-4,-1);line(6,-1,4,1);line(-1,6,1,4);line(1,-6,-1,-4);
    }else if(kind=="server"){
        for(int y:{-5,5}){box(-9,y-3.5f,18,7);list.circle(cx-4,cy+y,1,color);}
    }else if(kind=="files"){
        box(-9,-4,18,12);line(-9,-3,-9,-7);line(-9,-7,-3,-7);line(-3,-7,0,-4);
    }else if(kind=="music"){
        line(-3,5,-3,-6);line(-3,-6,7,-8);line(7,-8,7,3);
        box(-9,2,6,6,3);box(1,0,6,6,3);
    }else if(kind=="radio"){
        box(-9,-4,18,12);line(-6,-4,4,-9);box(-7,-1,6,6,3);line(2,0,6,0);line(2,4,6,4);
    }else if(kind=="live"){
        list.circle(cx,cy,2,color);
        for(int r:{7,11})for(float a:{-.78f,2.36f})list.arc(cx,cy,r,1.8f,a,1.56f,color);
    }else if(kind=="game"){
        box(-10,-6,20,13,5);line(-6,0,-2,0);line(-4,-2,-4,2);
        list.circle(cx+3,cy-1,1,color);list.circle(cx+6,cy+1,1,color);
    }else if(kind=="privacy"){
        line(-7,-6,0,-9);line(0,-9,7,-6);line(-7,-6,-7,1);line(7,-6,7,1);
        list.arc(cx,cy+1,8,1.8f,0,3.14f,color);
    }else if(kind=="skip"){
        line(-7,0,7,0);line(1,-6,7,0);line(7,0,1,6);
    }else{line(-7,0,7,0);line(0,-7,0,7);}
}

static void pleazyngWelcome(DrawList& list,const ui::Fonts& f,const plztv::Panel& v,bool strong){
    const auto fg=Color::rgb(plztv::platinum),bg=Color::rgb(plztv::canvas);
    const auto subtle=Color::rgb(plztv::textSecondary),quiet=Color::rgb(plztv::textTertiary);
    list.rounded_rect({0,0,1920,1080},0,bg);
    auto label=[&](const ui::FontRef& font,const std::string& text,float x,float y,float size,float width,Color color){
        float actual=std::min(size,std::max(16.f/ui::pleazyngTextScale(),size*width/std::max(1.f,font.measure(text,size))));
        ui::text(list,font,font.fit(text,actual,width),x,y,actual,color);
    };
    ui::text(list,f.semibold,"Pleazyng",172.8f,165,73.6f/ui::pleazyngTextScale(),fg);
    if(!v.clock.empty())ui::text(list,f.semibold,v.clock,1843,66,20.8f,fg,Align::right);
    label(f.regular,v.hint,76.8f,229,24.4f,1690,subtle);
    constexpr float top=297.6f,height=728.f;
    float y=top;
    int count=0;
    for(const auto& item:v.rows){
        const bool two=!item.description.empty();
        const float pitch=two?76.8f:67.2f,cy=y+(pitch-6.4f)/2;
        if(y+pitch>top+height+.1f)break;
        const auto text=item.selected?bg:fg,muted=item.selected?Color::rgb(0x475569):quiet;
        if(item.selected){
            Rect rect{76.8f,y,729.6f,pitch-6.4f};
            list.rounded_rect(rect,9.6f,fg);
            if(strong)list.bordered_rect(rect.inset(-5),14,bg.with_alpha(0),3,fg);
        }
        plzWelcomeIcon(list,item.badge,108.8f,cy,item.selected?bg:quiet);
        label(f.semibold,item.title,137.6f,cy+(two?-5:7),19.2f,614,text);
        if(two)label(f.regular,item.description,137.6f,cy+21,19.2f,614,muted);
        if(!item.selected){
            list.line(774,cy-6,780,cy,1.8f,quiet);list.line(780,cy,774,cy+6,1.8f,quiet);
        }
        ++count;y+=pitch;
    }
    if(v.total>count){
        const float thumb=height*count/v.total;
        list.rounded_rect({820.8f,top+(height-thumb)*v.first/(v.total-count),4.8f,thumb},2.4f,quiet);
    }
    if(!v.steps.empty()){
        const float bottom=585.6f+(float(v.steps.size())-3)*54.4f;
        list.rounded_rect({870.4f,top,588.8f,bottom-top},22.4f,fg.with_alpha(.075f));
        label(f.semibold,v.heading,896,339,19.2f,540,quiet);
        float cy=386;
        int index=0;
        for(const auto& step:v.steps){
            label(f.semibold,std::to_string(++index),896,cy,22.4f,36,quiet);
            label(f.regular,step,937.6f,cy,22.4f,500,subtle);
            cy+=54.4f;
        }
        label(f.regular,ui::pleazyngLocalizedText("Pleazyng keeps your sign-in on this TV only."),896,bottom-29,19.2f,540,quiet);
    }
    float w=std::clamp(f.semibold.measure(v.query,19.2f)+70.f,196.f,590.f);
    const auto policy=v.policy?bg:fg;
    list.bordered_rect({1843-w,993.6f,w,44.8f},10,v.policy?fg:fg.with_alpha(.09f),1.6f,fg.with_alpha(.08f));
    plzWelcomeIcon(list,"privacy",1875-w,1016,policy);
    label(f.semibold,v.query,1899-w,1023,19.2f,w-68,policy);
}
