// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the native renderer and the Mesa frame comparison.
static void drawGuide(DrawList& list,const ui::Fonts& f,const plztv::Guide& guide,
                      const plztv::Appearance& appearance,int64_t now){
    using namespace plztv;
    if(size_t(guide.row)>=guide.stations.size())return;
    const auto& ch=guide.stations[guide.row];
    const auto* v=size_t(guide.col)<ch.shows.size()?&ch.shows[guide.col]:nullptr;
    const auto bg=Color::rgb(canvas),fg=Color::rgb(platinum),muted=Color::rgb(textSecondary);
    const auto tile=Color::rgb(0x1b1c20);
    const auto red=Color::rgb(0xff453a);
    const float x=contentLeft,right=1920.f-contentRightInset;
    const float grid=x+guideChannelWidth+guideRowGap+4.8f,top=448;
    const float scale=appearance.textScale(),height=guideRowHeight*scale,pitch=height+guideRowGap;
    const int count=std::max(1,int((1040-top)/pitch));
    int first=std::clamp(guide.row-count/2,0,std::max(0,int(guide.stations.size())-count));
    auto px=[&](int64_t when){return grid+float(when-guide.from)*(right-grid-guideRowGap)/Guide::span;};
    auto label=[&](const std::string& s,float left,float y,float size,float width,Color color,bool bold=false){
        if(width<=18 || s.empty())return;
        auto& font=bold?f.semibold:f.regular;
        ui::text(list,font,fit(font,s,size,width),left,y,size,color);
    };
    auto time=[&](int64_t t){
        auto text=Guide::label(t,guide.clock);
        return !text.empty() && text[0]=='0' && (text.find(" AM")!=std::string::npos ||
            text.find(" PM")!=std::string::npos)?text.substr(1):text;
    };
    auto button=[&](int n,float left,float y,float width,const std::string& title,bool enabled=true){
        bool active=guide.control==n;
        Rect box{left,y,width,54};
        list.rounded_rect(box,9,active?fg:tile);
        list.bordered_rect(box,9,bg.with_alpha(0),active && appearance.strongFocus?4:1,fg.with_alpha(active?1.f:.11f));
        float inset=18;
        if(n==8){
            auto color=active?bg:fg;
            list.arc(left+38,y+25,6,2,0,6.283185f,color);
            list.line(left+42,y+29,left+47,y+34,2,color);inset=57;
        }else if(n==1 && enabled){
            list.arc(left+39,y+27,9,2,0,6.283185f,red);
            list.rounded_rect({left+34,y+22,10,10},5,red);inset=59;
        }else if(n==0 && v && v->start<=now && v->end>now){
            for(int j=0;j<10;j++)list.rounded_rect({left+35+j,y+20+j*.7f,1.1f,14-j*1.4f},0,active?bg:fg);
            inset=61;
        }else if(n==2){
            for(int j=0;j<3;j++)list.rounded_rect({left+29+j*7.f,y+25,4,4},2,active?bg:fg);
            inset=57;
        }
        label(title,left+inset+(inset==18?9:0),y+34,20,width-inset-10,
              active?bg:enabled?fg:muted,true);
    };
    list.rounded_rect({0,0,1920,1080},0,bg);
    ui::text(list,f.display,"Live TV",x,72,42,fg);
    std::string summary=guide.total>0?std::to_string(guide.total)+" channels":guide.name;
    if(guide.favorites)summary+="   ·   Favorites";
    label(summary,x+165,73,20.8f,right-x-174,muted);
    constexpr const char* tabs[]={"Guide","On now","Recordings","Movies and shows","Sports"};
    float tx=x+12;
    for(int i=0;i<5;++i){
        bool on=guide.control==3+i;
        auto width=f.semibold.font->measure(tabs[i],20.8f);
        if(on)list.rounded_rect({tx-14,114,width+28,54},10,fg);
        label(tabs[i],tx,147,20.8f,width+10,on?bg:i==0?fg:muted,i==0 || on);
        if(!i)list.rounded_rect({tx,162,width,3},1.5f,fg);
        tx+=width+44;
    }
    button(8,right-348,113,228,"Search Live TV");
    button(9,right-102,113,102,"More");
    label(v?v->title:ch.name,x,217,31.2f,right-x,fg,true);
    auto sub=ch.name;
    if(!ch.number.empty())sub+=" · Channel "+ch.number;
    if(v)sub+=" · "+time(v->start)+" to "+time(v->end)+(v->rating.empty()?"":" · "+v->rating);
    label(sub,x,256,20,right-x,fg,true);
    label(!guide.notice.empty()?guide.notice:v?v->info:"Cross   Channel options",x,294,20,right-x,muted);
    button(0,x,344,149,v && v->start>now?"Details":"Watch");
    button(1,x+162,344,155,v && !v->timer.empty()?"Cancel":"Record",v && !v->id.empty());
    button(2,x+330,344,138,"More");
    std::string day=Guide::label(guide.from,guide.clock,true);
    if(day==Guide::label(now,guide.clock,true)){
        std::time_t at=std::time_t(guide.from);std::tm local{};
        if(localtime_r(&at,&local))day=local.tm_hour>=18?"TONIGHT":"TODAY";
    }
    label(day,x+8,top-14,16,guideChannelWidth,muted,true);
    for(auto when=((guide.from+1799)/1800)*1800;when<guide.from+Guide::span;when+=1800){
        float tick=px(when);
        label(time(when),tick+8,top-14,19,right-tick-10,fg,true);
    }
    for(int i=first;i<std::min(int(guide.stations.size()),first+count);++i){
        const auto& station=guide.stations[i];
        float y=top+(i-first)*pitch,baseline=y+height*.62f;
        bool channel=guide.control<0 && i==guide.row && guide.col<0;
        if(channel)list.rounded_rect({x,y,guideChannelWidth,height},9,fg);
        label(station.number,x+16,baseline,20,51,channel?bg:muted);
        label(station.name,x+70,baseline-1,21.6f,guideChannelWidth-76,channel?bg:muted,true);
        if(station.shows.empty())label("No listings",grid+16,baseline,22,530,muted);
        for(int j=0;j<int(station.shows.size());++j){
            const auto& cell=station.shows[j];
            float start=std::max(grid,px(cell.start)+guideRowGap*.5f);
            float end=std::min(right,px(cell.end)-guideRowGap*.5f);
            if(end-start<3)continue;
            bool focus=guide.control<0 && i==guide.row && j==guide.col;
            bool scheduled=!cell.timer.empty() || !cell.series.empty();
            float width=end-start;
            Rect box{start,y,width,height};
            auto color=focus?fg:tile;
            float radius=std::min(9.f,width*.25f);
            list.rounded_rect(box,radius,color);
            // Only the ends inside the window are rounded. A flat edge
            // means this program continues beyond the visible time range.
            if(cell.start<guide.from)list.rounded_rect({start,y,radius,height},0,color);
            if(cell.end>guide.from+Guide::span)list.rounded_rect({end-radius,y,radius,height},0,color);
            if(focus && appearance.strongFocus)list.bordered_rect(box.inset(-3),11,bg.with_alpha(0),3,fg);
            float inset=19;
            if(scheduled && width>48){
                list.rounded_rect({start+18,y+height*.5f-6,12,12},6,red);
                inset+=22;
            }
            const bool badge=cell.premiere && width>180;
            label(cell.title,start+inset,baseline,22*scale,width-inset-14-(badge?64:0),focus?bg:muted,true);
            if(badge)label("New",end-56,baseline-2,16,52,focus?bg:fg,true);
        }
    }
    if(now>=guide.from && now<guide.from+Guide::span)
        list.rounded_rect({px(now),top,2.4f,1000-top},1.2f,fg.with_alpha(.91f));
}
