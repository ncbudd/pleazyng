// SPDX-License-Identifier: GPL-3.0-or-later
// Geometry from lib/ng/tv/music/ng_player_page.dart, on the 1920 canvas.
#include "visualizer_draw.hpp"
static void plz_music_draw(DrawList& list,const Context& ctx,uint32_t cover,int width,int height,
                           const std::string& fallback,uint32_t backdrop=0){
    using namespace plztv;
    using M=MusicPanel;
    const auto& f=ctx.fonts;
    const auto& m=musicPanel;
    if(m.visualizer.visible){
        plz_visualizer_draw(list,ctx,m,cover,m.title.empty()?fallback:m.title);
        return;
    }
    const auto& lyrics=playbackTools.lyrics;
    const auto fg=Color::rgb(platinum),bg=Color::rgb(canvas),body=Color::rgb(textBody);
    const auto secondary=Color::rgb(textSecondary),muted=Color::rgb(textTertiary);
    const bool large=ui::pleazyngTextScale()>1;
    auto label=[&](const std::string& s,float x,float y,float size,float max,Color c,bool bold=true,Align align=Align::left){
        auto& face=bold?f.semibold:f.regular;
        ui::text(list,face,fit(face,s,size,max),x,y,size,c,align);
    };
    auto text=[](const char* key){return ui::pleazyngLocalizedText(key);};
    auto duration=[](double seconds){
        if(!(seconds>=0 && seconds<=31536000))return std::string("--:--");
        auto time=PlaybackTools::stamp(seconds);
        return seconds>=3600?time:time.substr(seconds>=600?2:3);
    };
    list.rounded_rect({0,0,1920,1080},0,bg);
    if(!lyrics && backdrop){
        list.image(backdrop,{0,0,1920,1080},::hui::gfx::kFullUv,Color::rgb(0xffffff,.35f));
        list.gradient_rect({0,0,1920,1080},0,bg.with_alpha(.08f),bg.with_alpha(.48f));
    }
    label(m.clock,1843,66,21,173,fg,true,Align::right);
    if(!lyrics){
        std::string heading=text("Now Playing");
        label(heading,112,59,18,570,secondary,false);
        if(!m.signal.empty()){
            float start=112+std::min(570.f,f.regular.measure(heading,18))+16;
            float width=std::min(660.f,f.semibold.measure(m.signal,14)+22);
            list.bordered_rect({start,38,width,30},5,fg.with_alpha(.02f),1.5f,fg.with_alpha(.14f));
            label(m.signal,start+11,59,14,width-20,secondary);
        }
    }
    const Rect art=lyrics?Rect{76.8f,112,416,416}:Rect{112,276.8f,560,560};
    if(!lyrics)list.shadow({art.x,art.y+22,art.w,art.h},13,64,Color::rgb(0,.4f));
    if(cover && width>0 && height>0){
        const float u=std::min(1.f,float(height)/width),v=std::min(1.f,float(width)/height);
        list.image(cover,art,{(1-u)*.5f,(1-v)*.5f,u,v},Color::rgb(0xffffff),lyrics?22.4f:12.8f);
    }else{
        list.gradient_rect(art,13,fg.with_alpha(.12f),fg.with_alpha(.035f));
        for(int i=-2;i<=2;i++){
            float h=art.w*(i==0?.23f:std::abs(i)==1?.14f:.08f);
            list.rounded_rect({art.cx()+i*art.w*.044f-5,art.cy()-h*.5f,10,h},5,muted);
        }
    }
    const auto& title=m.title.empty()?fallback:m.title;
    if(lyrics){
        label(title,76.8f,589,large?28:35.2f,480,fg);
        auto detail=m.artist+(m.artist.empty() || m.album.empty()?"":"  ·  ")+m.album;
        label(detail.empty()?m.metadata:detail,76.8f,627,20.8f,485,body,false);
    }else{
        label(title,760,321,large?42:51.2f,1056,fg);
        label(m.artist.empty() && m.album.empty()?m.metadata:m.artist,760,360,25.6f,1056,secondary);
        label(m.album,760,390,20,1056,muted,false);
    }
    float x=lyrics?76.8f:760,y=lyrics?665:434,w=lyrics?416:1056;
    float fraction=m.duration>0 && std::isfinite(m.seconds)?float(std::clamp(m.seconds/m.duration,0.,1.)):0;
    list.rounded_rect({x,y,w,5},2.5f,fg.with_alpha(.18f));
    if(fraction>0)list.rounded_rect({x,y,w*fraction,5},2.5f,fg);
    if(!lyrics)list.circle(x+w*fraction,y+2.5f,m.focus==M::Bar?11.f:7.f,fg);
    label(duration(m.seconds),x,y+40,19,w*.45f,fg);
    label("-"+duration(m.duration-m.seconds),x+w,y+40,19,w*.45f,fg,true,Align::right);
    auto button=[&](Rect r,int kind,bool focused,bool enabled,bool on,const char* name=nullptr){
        auto c=focused?bg:enabled?fg:muted.with_alpha(.45f);
        auto fill=focused?fg:fg.with_alpha(on?.24f:.08f);
        list.bordered_rect(r,10,fill,1.5f,fg.with_alpha(focused?1:.1f));
        const float cx=r.cx(),cy=r.cy();
        if(name){
            if(kind==M::More){
                for(int i=0;i<3;i++)list.circle(r.x+32+i*7,cy,2.1f,c);
            }else if(kind==M::Queue || kind==M::Words){
                for(int i=0;i<4;++i){
                    float y=cy-6+4*i;
                    list.line(r.x+28,y,r.x+28+(i==3?9:i==1?12:16),y,2,c);
                }
                if(kind==M::Queue){
                    float a=r.x+40;
                    float points[]={a,cy+1,a+6,cy+5,a,cy+9};list.polygon(points,3,c);
                }
            }
            if(kind<0)label(text(name),cx,cy+7,18,r.w-18,c,true,Align::center);
            else label(text(name),r.x+59,cy+7,19,r.w-66,c);
            return;
        }
        auto line=[&](float a,float b,float d,float e){list.line(cx+a,cy+b,cx+d,cy+e,2.6f,c);};
        if(kind==M::Play && !m.paused){
            for(int i:{-1,1})list.rounded_rect({cx+i*5.6f-2,cy-11,4,22},2,c);
        }else if(kind==M::Shuffle){
            line(-10,-6,-6,-6);line(-6,-6,6,6);line(6,6,11,6);
            line(-10,6,-6,6);line(-6,6,6,-6);line(6,-6,11,-6);
            for(int i:{-6,6}){line(8,i-3,11,i);line(8,i+3,11,i);}
        }else if(kind==M::Repeat){
            if(m.repeat==1)label("1",cx,cy+6,16,r.w-8,c,true,Align::center);
            for(int i:{1,-1}){
                line(-10*i,-2*i,-10*i,-8*i);line(-10*i,-8*i,9*i,-8*i);
                line(5*i,-12*i,9*i,-8*i);line(5*i,-4*i,9*i,-8*i);
            }
        }else{
            float d=kind==M::Previous?-1:1;
            float points[]={cx-7*d,cy-9,cx+6*d,cy,cx-7*d,cy+9};
            list.polygon(points,3,c);
            if(kind!=M::Play)line(8*d,-9,8*d,9);
        }
    };
    if(lyrics){
        for(int i=M::Previous;i<=M::Next;++i){
            Rect r=i==M::Play?Rect{159,729,92,92}:Rect{i==M::Previous?76.8f:269.f,743,64,64};
            button(r,i,m.focus==M::Transport && m.button==i,true,false);
        }
        const auto& s=*lyrics;
        const bool timed=!s.timeline.empty();
        if(timed)button({1496,38,235,55},-1,m.focus==M::Follow,true,s.follow,
                         s.follow?"✓  Follow the song":"Follow the song");
        int count=int(s.lines.size()),radius=large?2:3;
        int first=std::max(0,s.focus-radius),last=std::min(count,s.focus+radius+1);
        float step=large?92.f:67.2f;
        for(int i=first;i<last;++i){
            auto& row=s.lines[i];
            bool active=i==s.active,focus=m.focus==M::Lines && i==s.focus;
            float baseline=506+(i-s.focus)*step+(i>s.focus?6:0);
            float size=active?44.8f:35.2f;
            auto c=active || focus?fg:fg.with_alpha(timed?.45f:.8f);
            auto words=fit(f.semibold,row.text,size,1170);
            ui::text(list,f.semibold,words,627,baseline,size,c);
            if(active && !row.words.empty() && words==row.text){
                size_t end=0;
                for(auto span:row.words)if(span.start<=s.position)end=span.end;
                if(end)list.rounded_rect({627,baseline+13,f.semibold.measure(row.text.substr(0,end),size),3},1.5f,fg);
            }
        }
        if(!s.status.empty())label(s.status,627,count?918:506,26,1120,secondary);
        if(!playbackTools.hint.empty())label(playbackTools.hint,627,968,22,1100,secondary);
        if(timed && m.focus!=M::Lines)
            label("L1 / R1   Timing       Square   Reset       Triangle   Follow",627,1012,20,1160,secondary,false);
    }else{
        x=760;
        for(int i=0;i<M::Count;++i){
            float bw=i==M::Words?152.f:i==M::Queue?148.f:i==M::More?132.f:
                     i==M::Play?86.4f:i==M::Next || i==M::Previous?65.6f:54.4f;
            if(i==M::Words){
                list.rounded_rect({x+9,513,1.6f,35},0,fg.with_alpha(.12f));x+=30;
            }
            button({x,502.4f,bw,54.4f},i,m.focus==M::Controls && m.button==i,m.ready(i),
                   i==M::Shuffle?m.shuffled:i==M::Repeat && m.repeat,
                   i==M::Words?"Lyrics":i==M::Queue?"Queue":i==M::More?"More":nullptr);
            x+=bw+9.6f;
        }
        bool expanded=m.focus==M::List;
        label(text(expanded?"Play queue":"Up next"),760,613,18,1010,muted);
        if(m.first>=m.total)label(text("End of queue"),760,674,21,1010,secondary,false);
        for(int i=m.first;i<std::min(m.total,m.first+4);i++){
            float top=627.2f+(i-m.first)*72;
            bool focus=(expanded || m.focus==M::Upcoming) && m.selected==i;
            list.bordered_rect({760,top,1056,64},10,focus?fg:fg.with_alpha(.035f),1.5f,fg.with_alpha(.08f));
            label(std::to_string(i+1),774,top+40,18,60,focus?bg:muted);
            int row=i-m.first;
            bool detail=!large && !m.details[row].empty();
            label(m.rows[row],843,top+(detail?27:40),20,810,focus?bg:i==m.index?fg:body);
            if(detail)label(m.details[row],843,top+53,18,810,focus?bg:muted,false);
            if(m.lengths[row])label(duration(m.lengths[row]),1800,top+40,20,124,focus?bg:secondary,true,Align::right);
        }
        if(expanded)label("L1 / R1   Move       Square   Remove       Cross   Play       Circle   Back",760,959,19,1060,secondary,false);
    }
    if(!m.notice.empty())label(m.notice,112,1010,20,490,secondary);
    else if(!m.group.empty() && m.focus==M::Controls)label(m.group,112,1010,20,600,secondary);
}
