// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside evo::kit. Coordinates follow the 24-unit glyphs from
// lib/ng/tv/kit/ng_glyph_data.dart, scaled to NgRow's 16 logical pixels.
static void plz_tool_icon(DrawList& list,int item,float cx,float cy,Color color){
    using T=plztv::PlaybackTools;
    constexpr float u=25.6f/24.f,weight=1.8f*u;
    auto x=[=](float p){return cx+(p-12)*u;};
    auto y=[=](float p){return cy+(p-12)*u;};
    auto line=[&](float a,float b,float c,float d){list.line(x(a),y(b),x(c),y(d),weight,color);};
    // SVG circular arcs expressed as start, end, radius and sweep flags.
    auto arc=[&](float a,float b,float c,float d,float r,bool large,bool clockwise){
        float dx=(a-c)*.5f,dy=(b-d)*.5f,q=dx*dx+dy*dy;
        float k=std::sqrt(std::max(0.f,(r*r-q)/q))*(large==clockwise?-1.f:1.f);
        float ox=(a+c)*.5f+k*dy,oy=(b+d)*.5f-k*dx;
        float start=std::atan2(b-oy,a-ox),end=std::atan2(d-oy,c-ox);
        if(!clockwise)std::swap(start,end);
        if(end<start)end+=6.2831853f;
        list.arc(x(ox),y(oy),r*u+weight*.5f,weight,start,end-start,color);
    };
    switch(item){
        case T::Speed:arc(5,17,19,17,8,true,true);line(12,13,15.5f,9);break;
        case T::Sleep:arc(19,13.5f,10.5f,5,7.5f,false,true);arc(10.5f,5,19,13.5f,7.5f,true,false);break;
        case T::AutoNext:{
            const float tri[]={x(6),y(6),x(14),cy,x(6),y(18)};
            list.polygon(tri,3,color);line(17,6,17,18);break;
        }
        case T::Scene:
            for(int i=-2;i<=2;++i){
                float h=i==0?9.f:std::abs(i)==1?5.5f:3.f;
                line(12+4*i,12-h,12+4*i,12+h);
            }
            break;
        case T::LyricPanel:
            line(4,5,20,5);line(4,10,13,10);line(4,15,10,15);
            list.circle(x(15),y(17),3.2f*u,color);line(18,17,18,9);line(18,9,21,10);break;
        case T::Zoom:
            line(4.5f,9.5f,4.5f,4.5f);line(4.5f,4.5f,9.5f,4.5f);
            line(19.5f,14.5f,19.5f,19.5f);line(19.5f,19.5f,14.5f,19.5f);
            line(4.5f,4.5f,10.5f,10.5f);line(19.5f,19.5f,13.5f,13.5f);break;
        case T::Subtitle:
            list.ring(cx,cy,8*u+weight*.5f,weight,color);line(12,7.5f,12,12);line(12,12,15,14);break;
        case T::Sound:
            line(5,10,5,14);line(5,14,8,14);line(8,14,12,17.5f);line(12,17.5f,12,6.5f);
            line(12,6.5f,8,10);line(8,10,5,10);
            arc(15.5f,9,15.5f,15,4,false,true);arc(18,6.5f,18,17.5f,7.5f,false,true);break;
        case T::Advanced:for(int i:{6,12,18})list.circle(x(i),cy,1.3f*u,color);break;
    }
}

static void plz_player_draw(DrawList& list,const Context& ctx){
    using namespace plztv;
    using T=PlaybackTools;
    const auto& tools=playbackTools;
    if(!tools.opened)return;
    const auto& f=ctx.fonts;
    const Color fg=Color::rgb(platinum),quiet=Color::rgb(textTertiary),bg=Color::rgb(playerSurface);
    const Color ink=Color::rgb(canvas),body=Color::rgb(textBody),secondary=Color::rgb(textSecondary);
    const bool large=ui::pleazyngTextScale()>1;
    const Rect panel{1920-playerSheetWidth+48*(1-tools.reveal),0,playerSheetWidth,1080};
    list.push_opacity(tools.reveal);
    list.rounded_rect({0,0,1920,1080},0,Color::rgb(sheetDim).with_alpha(sheetDimOpacity));
    list.rounded_rect({panel.x,0,panel.w+16,panel.h},16,bg);
    list.rounded_rect({panel.x,16,1.6f,panel.h-32},0,fg.with_alpha(glassBorder));
    const float left=panel.x+35.2f;
    const bool picking=tools.choice>=0,advanced=tools.selection>T::Advanced;
    const bool top=!picking && !advanced,dialogue=picking && (tools.selection==T::Subtitle || tools.selection==T::Review);
    const char* heading=picking && tools.selection==T::Review && tools.review.sending?"Attach subtitles":picking?tools.label(tools.selection):advanced?"Advanced":"More";
    ui::text(list,f.semibold,fit(f.semibold,ui::pleazyngLocalizedText(heading),28,panel.w-72),left,65,28,fg);
    if(top)ui::text(list,f.regular,fit(f.regular,tools.title,17,panel.w-70.4f),left,large?108.f:98.f,17,quiet);
    const float header=top?(large?136.f:121.6f):92.8f;
    list.rounded_rect({panel.x,header-9.6f,panel.w,1.6f},0,fg.with_alpha(.07f));
    float y=header+6.4f;
    auto window=tools.window(large);
    if(window.total>window.end-window.start){
        float unit=810.f/window.total;
        list.rounded_rect({1904.f+48*(1-tools.reveal),y+window.start*unit,4,unit*(window.end-window.start)},
                          2,fg.with_alpha(.36f));
    }
    for(int j=window.start;j<window.end;++j){
        int i=window.rows[j];
        if((top && (!j || i==T::Zoom || i==T::Advanced)) || (advanced && i==T::Save)){
            if(j!=window.start)y+=19.2f;
            const char* group=!j?"Playback":i==T::Zoom?"Picture and sync":
                              i==T::Save?"Bookmarks and repeat":"Advanced";
            ui::text(list,f.semibold,ui::pleazyngLocalizedText(group),panel.x+41.6f,y+16,15.52f,quiet);
            y+=large?36.f:30.4f;
        }
        const bool focus=i==(picking?tools.choice:tools.selection),chosen=picking && i==tools.chosen;
        const bool toggle=top && i==T::AutoNext,more=top && i==T::Advanced;
        const Rect row{panel.x+22.4f,y,panel.w-44.8f,more?(large?80.f:70.4f):(large?57.6f:51.2f)};
        if(focus || chosen)list.rounded_rect(row,rowRadius,focus?fg:fg.with_alpha(.06f));
        const float cy=row.cy(),right=row.x+row.w-19.2f;
        float x=row.x+19.2f;
        auto color=focus?ink:quiet;
        if(top){
            plz_tool_icon(list,i,x+12.8f,cy,color);x+=41.6f;
            if(toggle){
                bool on=tools.value[i]=="On";
                Color track=on?(focus?ink:fg):focus?ink.with_alpha(.25f):fg.with_alpha(.2f);
                list.rounded_rect({right-60.8f,cy-17.6f,60.8f,35.2f},17.6f,track);
                list.circle(right-(on?17.6f:43.2f),cy,12.8f,on?(focus?fg:ink):(focus?ink:secondary));
            }else{
                list.line(right-14,cy-6,right-8,cy,1.9f,color);
                list.line(right-8,cy,right-14,cy+6,1.9f,color);
            }
        }
        const float edge=right-(toggle?64.f:top?32.f:0.f);
        const std::string value=picking || toggle?"":i==T::Subtitle || i==T::Sound?
            tools.value[i]:ui::pleazyngLocalizedText(tools.value[i].c_str());
        const float amount=value.empty()?0.f:std::min(180.f,f.regular.measure(value,19.2f)+2);
        const auto& font=focus || chosen || more?f.semibold:f.regular;
        auto label=picking?tools.choices[i]:more?std::string("All player options"):std::string(tools.label(i));
        ui::text(list,font,fit(font,ui::pleazyngLocalizedText(label.c_str()),20,edge-x-amount-(chosen?30:16)),x,cy+(more?(large?-4.f:-2.f):7.f),20,focus?ink:chosen || more?fg:body);
        if(more)ui::text(list,f.regular,fit(f.regular,"Seek, aspect ratio, audio, bookmarks and repeat",16,edge-x),
                         x,cy+(large?24.f:21.f),16,focus?ink:quiet);
        if(chosen){
            list.line(right-20,cy,right-13,cy+7,2.4f,color);
            list.line(right-13,cy+7,right,cy-7,2.4f,color);
        }
        if(!value.empty())ui::text(list,f.regular,fit(f.regular,value,19.2f,amount),edge,cy+7,19.2f,focus?ink:secondary,Align::right);
        y+=row.h+3.2f;
    }
    if(dialogue){
        int lines=std::clamp(int((946-y-40)/(30*ui::pleazyngTextScale()))+1,1,6);
        // Font::wrap breaks only at spaces. A single URL or a line in a
        // script without spaces can be wider than the entire drawer.
        auto words=f.regular.wrap(tools.preview,22,panel.w-72);
        float baseline=y+40;
        for(size_t i=0;i<words.size() && lines>0;++i){
            std::string_view text(words[i]);
            while(!text.empty() && lines>0){
                size_t cut=text.size();
                if(f.regular.measure(text,22)>panel.w-72){
                    cut=0;
                    while(cut<text.size()){
                        size_t next=cut+1;
                        while(next<text.size() && (text[next]&0xc0)==0x80)++next;
                        if(cut && f.regular.measure(text.substr(0,next),22)>panel.w-72)break;
                        cut=next;
                    }
                }
                std::string row(text.substr(0,cut));text.remove_prefix(cut);
                if(--lines==0 && (!text.empty() || i+1<words.size()))row+="…";
                ui::text(list,f.regular,f.regular.fit(row,22,panel.w-72),left,baseline,22,fg);
                baseline+=30*ui::pleazyngTextScale();
            }
        }
    }
    if(!tools.hint.empty() || !top){
        auto note=tools.hint.empty()?(dialogue?"Left / Right for lines     Cross to apply":
                         "Left / Right to adjust     Cross to apply"):tools.hint;
        if(picking && tools.selection==T::Review && tools.hint.empty()){
            if(tools.review.sending)note="Cross to select     Circle to return";
            else if(tools.choice==SubtitleReview::Start || tools.choice==SubtitleReview::End)note="Left / Right to adjust by 0.1 s";
            else if(tools.choice==SubtitleReview::Version)note="Left / Right to choose a version";
            else if(tools.choice!=SubtitleReview::Line)note="Cross to apply";
        }
        if(picking && tools.selection==T::Parametric && tools.hint.empty())note=tools.param.help(tools.choice);
        ui::text(list,f.regular,fit(f.regular,ui::pleazyngLocalizedText(note.c_str()),19,panel.w-72),left,984,19,fg);
    }
    if(!top){
        const char* help=picking && tools.selection==T::Review?"Circle to return":"Square to reset     Circle to return";
        ui::text(list,f.regular,fit(f.regular,ui::pleazyngLocalizedText(help),19,panel.w-72),left,1022,19,quiet);
    }
    list.pop_opacity();
}

#include "music_draw.hpp"
