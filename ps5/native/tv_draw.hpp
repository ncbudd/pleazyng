// SPDX-License-Identifier: GPL-3.0-or-later
// Included in evo::kit, where DrawList, fit(), and the artwork cache live.
extern "C" int pleazyng_drawer(int*,int*,const char**,const char**);
extern "C" bool pleazyng_list_active();
extern "C" const plztv::Appearance *pleazyng_appearance();
static Palette pleazyngPalette(const Palette& base){
    Palette p=base;
    p.bg_top=p.bg_bottom=Color::rgb(plztv::canvas);
    p.accent=p.text=Color::rgb(plztv::platinum);
    p.accent_soft=p.accent_alt=Color::rgb(plztv::neutralAccent);
    p.text_muted=Color::rgb(plztv::textSecondary);
    p.text_faint=Color::rgb(plztv::textTertiary);
    p.surface=kWhite.with_alpha(.075f);p.surface_sel=kWhite.with_alpha(.13f);
    return p;
}

#include "plex_link_draw.hpp"
extern "C" bool pleazyng_link_view(plztv::LinkView*);
static bool pleazyngLink(DrawList &list,const Context &ctx){
    plztv::LinkView v;
    if(!pleazyng_link_view(&v))return false;
    if(v.plex){
        pleazyngPlexLink(list,ctx.fonts,v,ctx.time,pleazyng_appearance()->still);
        if(auto logo=ctx.textures.icon("../icons/icon_logo.png"))
            list.image(logo,{76.8f,43.2f,36.8f,36.8f},::hui::gfx::kFullUv,kWhite);
        return true;
    }
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    const auto accent=Color::rgb(plztv::neutralAccent);
    list.rounded_rect({0,0,1920,1080},0,p.bg_top);
    list.glow({540,-275,840,320},155,500,accent.with_alpha(.18f));
    ui::text(list,f.semibold,"PLEAZYNG",960,123,24,p.text_muted,Align::center);
    ui::text(list,f.display,"Connect "+v.service,960,248,68,kWhite,Align::center);
    ui::text(list,f.regular,fit(f.regular,v.instructions,31,1580),960,327,31,p.text_muted,Align::center);
    if(v.companion){
        for(int line=0;line<2;++line){
            std::string text;
            for(int group=0;group<4;++group){
                if(group)text+="   ";
                text+=v.code.substr(line*16+group*4,4);
            }
            ui::text(list,f.semibold,text,960,507+line*128,83,kWhite,Align::center);
        }
        ui::text(list,f.regular,v.notice,960,782,28,p.text_muted,Align::center);
        return true;
    }
    if(v.code.empty()){
        ui::text(list,f.semibold,v.notice.empty()?"Contacting "+v.service+"…":v.notice,
                 960,574,36,kWhite,Align::center);
    }else{
        int n=int(v.code.size());
        if(n<=8){
            const float width=n>6?148.f:174.f,step=width+18;
            for(int i=0;i<n;i++){
                float x=960-(n*step-18)/2+i*step;
                Rect box{x,405,width,206};
                list.gradient_rect(box,24,kWhite.with_alpha(.14f),kWhite.with_alpha(.06f));
                list.bordered_rect(box,24,kWhite.with_alpha(0),1.5f,kWhite.with_alpha(.22f));
                ui::text(list,f.display,v.code.substr(i,1),box.cx(),551,115,kWhite,Align::center);
            }
        }else{
            float size=100;
            while(size>32 && f.semibold.font->measure(v.code,size)>1580)size-=2;
            ui::text(list,f.semibold,v.code,960,548,size,kWhite,Align::center);
        }
        std::string time=std::to_string(v.seconds/60)+":"+(v.seconds%60<10?"0":"")+std::to_string(v.seconds%60);
        ui::text(list,f.semibold,"Time remaining   "+time,960,697,26,kWhite,Align::center);
        auto status=v.notice.empty()?std::string("Waiting for approval"):v.notice;
        ui::text(list,f.regular,fit(f.regular,status,24,1500),960,762,24,p.text_muted,Align::center);
    }
    std::string controls="Triangle   New code";
    if(v.password)controls+="         Square   Use password";
    controls+="         Circle   Cancel";
    ui::text(list,f.semibold,controls,960,972,24,p.text_muted,Align::center);
    return true;
}

static void pleazyngRail(DrawList &list,const Context &ctx){
    using namespace plztv;
    const char *entries[16],*icons[16];
    int current=0,selected=0;
    int n=pleazyng_drawer(&current,&selected,entries,icons);
    if(!n)return;
    bool open=current>=0;
    static float last=0,phase=0;
    float dt=std::clamp(ctx.time-last,0.f,.1f);last=ctx.time;
    phase=pleazyng_appearance()->still?(open?1.f:0.f):std::clamp(phase+(open?dt:-dt)/railToggle,0.f,1.f);
    float t=1-std::pow(1-phase,3.f);
    const float x=railSheetLeft*t,y=railSheetInset*t;
    const float w=railRestWidth+(railOpenWidth-railRestWidth)*t;
    const float radius=t*railSheetRadius;
    const auto& fonts=ctx.fonts;
    const auto light=Color::rgb(platinum);
    const auto ink=Color::rgb(canvas);
    if(t>0)list.rounded_rect({0,0,1920,1080},0,Color::rgb(0x050608,.58f*t));
    const Rect sheet{x,y,w,1080-2*y};
    if(pleazyng_appearance()->solid)list.rounded_rect(sheet,radius,ink);
    else list.gradient_rect_h(sheet,radius,ink.with_alpha(.90f+.06f*t),ink.with_alpha(.48f+.46f*t));
    list.bordered_rect(sheet,radius,ink.with_alpha(0),1.5f,light.with_alpha(glassBorder*t));
    const float cx=102.f;
    if(auto logo=ctx.textures.icon("../icons/icon_logo.png"))
        list.image(logo,{cx-railMarkSize/2,43,railMarkSize,railMarkSize},::hui::gfx::kFullUv,kWhite);
    if(t>.5f)ui::text(list,fonts.semibold,"Pleazyng",136,71,26,light.with_alpha(t*2-1));
    float pitch=std::min(railRowHeight+12.f,800.f/std::max(1,n-2));
    for(int i=0;i<n;i++){
        bool focused=open && i==current,active=i==selected;
        float cy=i<n-1?145.f+pitch*i:1004.f;
        if(focused||active){
            const float left=cx-railRowHeight*.5f;
            const float width=railRowHeight+(w+x-left-17.f-railRowHeight)*t;
            list.rounded_rect({left,cy-railRowHeight*.5f,width,railRowHeight},12,
                          focused?light:light.with_alpha(.14f));
        }
        Color tint=focused?ink:active?light:Color::rgb(textSecondary);
        if(auto icon=ctx.textures.icon(std::string("../icons/")+icons[i]+".png"))
            list.image(icon,{cx-railIconSize/2,cy-railIconSize/2,railIconSize,railIconSize},
                       ::hui::gfx::kFullUv,tint);
        if(t>.5f)ui::text(list,fonts.semibold,fit(fonts.semibold,entries[i],23,railOpenWidth-105),
                            137,cy+8,23,tint.with_alpha(t*2-1));
    }
}

static void pleazyngBackdrop(DrawList &list,const Context &ctx,uint32_t tex,int aw,int ah,Color glow,float opacity=1){
    const auto bg=Color::rgb(plztv::canvas,opacity);
    list.rounded_rect({0,0,1920,1080},0,bg);
    const float height=plztv::heroArtHeight+108;
    if(!tex || aw<=0 || ah<=0){
        list.glow({830,100,670,height-205},110,265,glow.with_alpha(.22f*opacity));
        if(auto logo=ctx.textures.icon("../icons/icon_logo.png"))
            list.image(logo,{1320,105,288,288},::hui::gfx::kFullUv,kWhite.with_alpha(opacity));
        return;
    }
    // Preserve the aspect ratio. Posters use a contained portrait crop.
    float width=aw<ah?height*aw/ah:std::min(1560.f,height*float(aw)/ah);
    const Rect box{(aw<ah?1680.f:1920.f)-width,0,width,height};
    float uvw=std::min(1.f,width*ah/(height*aw));
    list.image(tex,box,{(1-uvw)*.5f,0,uvw,1},kWhite.with_alpha(opacity));
    list.gradient_rect_h({box.x,0,box.w*.75f,height},0,bg,bg.with_alpha(0));
    list.gradient_rect({0,height*.51f,1920,height*.49f},0,bg.with_alpha(0),bg);
    list.gradient_rect({0,0,1920,138},0,bg.with_alpha(.55f*opacity),bg.with_alpha(0));
}

static void pleazyngWatchedCheck(DrawList &list,float x,float y,float opacity=1){
    // Draw with UI primitives so all font packs have the same check.
    const Color ink=Color::rgb(plztv::canvas);
    list.circle(x,y,18,ink.with_alpha(.58f*opacity));
    list.circle(x,y,16,kWhite.with_alpha(opacity));
    list.line(x-8,y,x-2,y+6,4,ink.with_alpha(opacity));
    list.line(x-2,y+6,x+9,y-6,4,ink.with_alpha(opacity));
}

// Use the TV app's half-height 2:3 poster and four primary actions.
// Horizontal navigation turns the deck. Vertical navigation changes action.
static void pleazyngDeck(DrawList &list,const Context &ctx,const plztv::Details &d){
    using namespace plztv;
    const auto &p=ctx.palette;
    const auto &f=ctx.fonts;
    constexpr float x=contentLeft,right=1920-contentRightInset;
    Color accent=Color::rgb(d.accent);
    auto tex=d.pixels.empty()?0:ctx.textures.pixels(d.pixels.data(),d.width,d.height,
        reinterpret_cast<std::uint64_t>(d.pixels.data()));
    pleazyngBackdrop(list,ctx,tex,d.width,d.height,accent);
    list.gradient_rect_h({0,0,1530,765},0,p.bg_top.with_alpha(.94f),p.bg_top.with_alpha(0));
    std::string label="Find your next";
    if(d.total)label+="    ·    "+std::to_string(d.index+1)+" of "+std::to_string(d.total);
    const bool checked=showWatchedCheck(pleazyng_appearance()->badges,d.watched,d.progress);
    if(checked)pleazyngWatchedCheck(list,x+18,78);
    ui::text(list,f.semibold,label,x+(checked?46:0),87,25,p.text_muted);
    auto poster=d.poster;
    if(poster && !poster->pixels.empty()){
        auto image=ctx.textures.pixels(poster->pixels.data(),poster->width,poster->height,
                                      reinterpret_cast<std::uint64_t>(poster->pixels.data()));
        if(image){
            Rect box{right-390,236,360,540};
            list.glow(box,20,60,Color::rgb(canvas,.7f));
            draw_art_fit(list,image,poster->width,poster->height,box,20,kWhite,p.surface_sel,p.surface);
        }
    }
    float size=heroTitleSize;
    while(size>44 && f.display.font->measure(d.title,size)>1090)size-=3;
    ui::text(list,f.display,fit(f.display,d.title,size,1090),x-3,277,size,kWhite);
    ui::text(list,f.semibold,fit(f.semibold,d.facts,24,1110),x,337,24,p.text_muted);
    for(int i=0;i<std::min(2,int(d.summary.size()));i++)
        ui::text(list,f.regular,fit(f.regular,d.summary[i],24,1020),x,402.f+34*i,24,kWhite);
    list.rounded_rect({x,488,5,32},2,accent);
    ui::text(list,f.semibold,fit(f.semibold,d.reason,23,1020),x+24,513,23,p.text_muted);
    if(d.progress>0){
        list.rounded_rect({x,556,468,6},3,kWhite.with_alpha(.16f));
        list.rounded_rect({x,556,std::max(6.f,468*d.progress),6},3,kWhite);
    }
    for(int i=0;i<int(d.actions.size());i++){
        bool focused=i==d.focus;
        Rect box{x+(i%4)*300,618.f+(i/4)*94,282,67};
        if(focused)list.glow(box,34,28,accent.with_alpha(.36f));
        list.rounded_rect(box,34,focused?kWhite:kWhite.with_alpha(i>=4?.075f:.12f));
        ui::text(list,f.semibold,fit(f.semibold,d.actions[i],23,258),box.cx(),box.cy()+8,
                 23,focused?p.bg_top:kWhite,Align::center);
    }
    ui::text(list,f.regular,fit(f.regular,d.status,23,1120),x,856,23,p.text_muted);
    std::string hint="Left / Right   Turn deck       Up / Down   Action       Cross   Select       Triangle   History       Circle   ";
    ui::text(list,f.regular,hint+(d.undo?"Undo skip":"Back"),x,1007,21,p.text_faint);
    pleazyngRail(list,ctx);
}

extern "C" const plztv::Details *pleazyng_details();
static bool pleazyngTitle(DrawList &list,const Context &ctx){
    auto d=pleazyng_details();
    if(!d || d->actions.empty())return false;
    if(d->discovery){pleazyngDeck(list,ctx,*d);return true;}
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    const Color accent=Color::rgb(d->accent);
    const float x=plztv::contentLeft;
    auto tex=d->pixels.empty()?0:ctx.textures.pixels(d->pixels.data(),d->width,d->height,
        reinterpret_cast<std::uint64_t>(d->pixels.data()));
    pleazyngBackdrop(list,ctx,tex,d->width,d->height,accent);
    list.gradient_rect_h({0,0,1350,795},0,p.bg_top.with_alpha(.8f),p.bg_top.with_alpha(0));
    if(plztv::showWatchedCheck(pleazyng_appearance()->badges,d->watched,d->progress))
        pleazyngWatchedCheck(list,x+20,143);
    else list.rounded_rect({x,141,44,5},2.5f,accent);
    ui::text(list,f.semibold,fit(f.semibold,d->status,24,900),x+62,152,24,p.text_muted);
    float size=plztv::heroTitleSize;
    while(size>42 && f.display.font->measure(d->title,size)>1010)size-=3;
    ui::text(list,f.display,fit(f.display,d->title,size,1010),x-3,274,size,kWhite);
    ui::text(list,f.semibold,fit(f.semibold,d->facts,25,1000),x,333,25,p.text_muted);
    for(int i=0;i<std::min(5,int(d->summary.size()));++i)
        ui::text(list,f.regular,fit(f.regular,d->summary[i],25,1010),x,406.f+38*i,25,kWhite.with_alpha(.9f));
    if(d->progress>0){
        list.rounded_rect({x,627,504,7},3.5f,kWhite.with_alpha(.17f));
        list.rounded_rect({x,627,std::max(7.f,504*d->progress),7},3.5f,accent);
        ui::text(list,f.semibold,std::to_string(int(d->progress*100))+"% watched",x+531,639,22,p.text_muted);
    }
    // Keep the selected action and its neighbours visible at both ends.
    int start=std::clamp(d->focus-2,0,std::max(0,int(d->actions.size())-5));
    for(int i=start;i<std::min(start+5,int(d->actions.size()));++i){
        bool focused=i==d->focus;
        Rect button{x+(i-start)*330,728,310,78};
        if(focused)list.glow(button,39,28,accent.with_alpha(.4f));
        list.rounded_rect(button,39,focused?kWhite:kWhite.with_alpha(.10f));
        ui::text(list,f.semibold,fit(f.semibold,d->actions[i],24,280),button.cx(),button.cy()+9,24,
                 focused?p.bg_top:kWhite,Align::center);
    }
    ui::text(list,f.regular,fit(f.regular,d->caption,23,1100),x,872,23,p.text_muted);
    ui::text(list,f.semibold,std::to_string(d->focus+1)+" / "+std::to_string(d->actions.size()),
             x+1540,872,22,p.text_faint);
    ui::text(list,f.regular,"Left / Right   Actions          Cross   Select          Circle   Back",
             x,997,21,p.text_faint);
    pleazyngRail(list,ctx);
    return true;
}

static void pleazyngCard(DrawList &list,const Context &ctx,const plztv::Poster &card,
                         float x,float y,float width,float height,bool focused,Color accent,
                         const plztv::GridLayout *grid=nullptr){
    using namespace plztv;
    const auto &p=ctx.palette;
    const auto &f=ctx.fonts;
    const float lift=card.focus.sample(focused,pleazyng_appearance()->still,CardFocus::Clock::now());
    const float dx=lift*focusGrowth(width),dy=lift*focusGrowth(height);
    Rect r{x-.5f*dx,y-.5f*dy,width+dx,height+dy};
    const float radius=width>height?landscapeRadius:posterRadius;
    if(lift>0)list.glow(r,radius,20,accent.with_alpha(.33f*lift));
    auto tex=card.pixels.empty()?0:ctx.textures.pixels(card.pixels.data(),card.width,card.height,
        reinterpret_cast<std::uint64_t>(card.pixels.data()));
    if(tex){
        draw_art_fit(list,tex,card.width,card.height,r,radius,
                     kWhite.with_alpha(restBrightness+lift*(1.f-restBrightness)),p.surface_sel,p.surface);
    }else{
        list.gradient_rect(r,radius,kWhite.with_alpha(.12f),kWhite.with_alpha(.055f));
        if(auto icon=ctx.textures.icon(std::string("../icons/")+(card.icon.empty()?"icon_list_video":card.icon)+".png"))
            list.image(icon,{r.cx()-25,r.cy()-57,50,50},::hui::gfx::kFullUv,p.text_muted);
        ui::text(list,f.semibold,fit(f.semibold,card.provider,21,width-22),r.cx(),r.cy()+40,
                 21,p.text_muted,Align::center);
    }
    const bool badges=pleazyng_appearance()->badges;
    const bool checked=showWatchedCheck(badges,card.watched,card.progress);
    if(checked)pleazyngWatchedCheck(list,r.x+28,r.y+28);
    if(badges && card.favorite){
        const char *flag=checked?"+":"Favorite";
        float w=f.semibold.font->measure(flag,18)+26;
        float left=r.x+(checked?52:10);
        list.rounded_rect({left,r.y+10,w,36},18,Color::rgb(canvas,.86f));
        ui::text(list,f.semibold,flag,left+13,r.y+34,18,kWhite);
    }
    if(card.progress>0){
        const float thickness=(4.f+lift)*1.6f;
        Rect bar{r.x,r.y+r.h-thickness,r.w,thickness};
        list.rounded_rect(bar,0,kWhite.with_alpha(.2f));
        bar.w*=std::min(1.f,card.progress);
        if(lift>0)list.glow(bar,0,12.8f,accent.with_alpha(.7f*lift));
        list.rounded_rect(bar,0,accent);
        if(lift<1)list.rounded_rect(bar,0,Color::rgb(platinum,.25f*(1.f-lift)));
    }
    if(focused){
        list.bordered_rect(r.inset(-1.6f*focusRingGap),radius+2,
                           kWhite.with_alpha(0),focusOutlineWidthPixels(pleazyng_appearance()->strongFocus),
                           kWhite.with_alpha(focusRingAlpha));
    }
    if(grid){
        const float baseline=grid->captionBaseline(y+height,lift);
        ui::text(list,f.semibold,fit(f.semibold,card.title,grid->titleSize,width),x,baseline,
                 grid->titleSize,focused?kWhite:Color::rgb(textBody));
        if(card.year)
            ui::text(list,f.regular,std::to_string(card.year),x,baseline+grid->titleLine,
                     grid->yearSize,Color::rgb(textQuiet));
    }else{
        ui::text(list,f.semibold,fit(f.semibold,card.title,22,width),x,y+height+36,22,focused?kWhite:p.text_muted);
    }
}

extern "C" const plztv::Guide *pleazyng_guide();
static bool pleazyngGuide(DrawList& list,const Context& ctx){
    using namespace plztv;
    auto g=pleazyng_guide();
    if(!g || size_t(g->row)>=g->stations.size())return false;
    const auto& f=ctx.fonts;
    const auto& p=ctx.palette;
    const auto ink=Color::rgb(canvas),accent=Color::rgb(neutralAccent);
    const float x=contentLeft,right=1920.f-contentRightInset;
    float grid=x+guideChannelWidth+guideRowGap,top=guideStripHeight+104;
    const float scale=pleazyng_appearance()->textScale();
    const float height=guideRowHeight*scale,pitch=height+guideRowGap;
    const int count=std::max(1,int((992-top)/pitch));
    int first=std::clamp(g->row-count/2,0,std::max(0,int(g->stations.size())-count));
    const int64_t now=std::time(nullptr);
    auto px=[&](int64_t when){return grid+float(when-g->from)*(right-grid)/Guide::span;};
    auto label=[&](const std::string& s,float xx,float y,float size,float w,Color color){
        if(w>24)ui::text(list,f.semibold,fit(f.semibold,s,size,w),xx,y,size,color);
    };
    list.rounded_rect({0,0,1920,1080},0,ink);
    if(!pleazyng_appearance()->solid)list.glow({x,-250,600,415},180,600,accent.with_alpha(.14f));
    const auto& ch=g->stations[g->row];
    const auto* v=size_t(g->col)<ch.shows.size()?&ch.shows[g->col]:nullptr;
    label(g->name+"   /   "+(g->favorites?"Favorites":"Program guide")+"   ·   "+Guide::label(g->from,g->clock,true),x,64,24,right-x,p.text_muted);
    label(v?v->title:ch.name,x,127,45,right-x,kWhite);
    std::string sub=ch.number+"  "+ch.name;
    if(v)sub+="     "+Guide::label(v->start,g->clock)+" – "+Guide::label(v->end,g->clock)+"     "+v->episode+"   "+v->rating;
    label(sub,x,174,25,right-x,kWhite);
    label(!g->notice.empty()?g->notice:v?v->info:"Cross   Channel options",x,218,23,right-x,p.text_muted);
    label("Channels",x,top-guideRulerHeight*.54f,22,guideChannelWidth,p.text_muted);
    for(int n=0;n<Guide::span;n+=1800){
        float tick=px(g->from+n);
        label(Guide::label(g->from+n,g->clock),tick+8,top-guideRulerHeight*.54f,22,320,p.text_muted);
        list.rounded_rect({tick,top,1,pitch*count},0,kWhite.with_alpha(.11f));
    }
    auto tile=[&](float start,float y,float w,std::string title,bool active,bool current,bool scheduled){
        if(w<3)return;
        const Rect box{start,y,w,height};
        list.rounded_rect(box,std::min(12.f,w*.25f),active?kWhite:current?accent.with_alpha(.23f):p.surface);
        if(active && pleazyng_appearance()->strongFocus)list.bordered_rect(box.inset(-4),14,ink.with_alpha(0),3,accent);
        if(scheduled && w>24)list.rounded_rect({start+10,y+9,10,10},5,Color::rgb(0xf05262));
        label(title,start+14,y+height*.62f,22*scale,w-26,active?ink:kWhite);
    };
    for(int i=first;i<std::min(int(g->stations.size()),first+count);++i){
        const auto& station=g->stations[i];
        float y=top+(i-first)*pitch;
        tile(x,y,guideChannelWidth,station.number+"  "+station.name,i==g->row && g->col<0,false,false);
        if(station.shows.empty())label("No listings",grid+16,y+height*.61f,22,530,p.text_muted);
        for(int j=0;j<int(station.shows.size());++j){
            auto& cell=station.shows[j];
            float start=std::max(grid,px(cell.start)),end=std::min(right,px(cell.end));
            bool selected=i==g->row && j==g->col;
            tile(start,y,std::max(selected?3.f:0.f,end-start-guideRowGap),cell.title,selected,
                cell.start<=now && cell.end>now,!cell.timer.empty() || !cell.series.empty());
        }
    }
    if(now>=g->from && now<g->from+Guide::span)
        list.rounded_rect({px(now),top-9,3,count*pitch+9},1.5f,Color::rgb(0xf05262));
    label("Cross   Details       Triangle   Now       L1 / R1   Time       L2 / R2   Day       Options   Search and channels       Circle   Back",
        x,1042,22,right-x,p.text_muted);
    return true;
}
extern "C" const plztv::Gallery *pleazyng_gallery();
static bool pleazyngGallery(DrawList &list,const Context &ctx){
    using namespace plztv;
    auto g=pleazyng_gallery();
    if(!g || g->cards.empty() || g->slot<0 || g->slot>=int(g->cards.size()))return false;
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    const auto &choice=*g->cards[g->slot];
    const Color accent=Color::rgb(choice.accent);
    constexpr float right=1920-contentRightInset;
    const auto& grid=g->grid;
    const int columns=grid.columns;
    const float width=grid.width,height=grid.height;
    list.rounded_rect({0,0,1920,1080},0,p.bg_top);
    list.glow({1020,-380,700,435},168,400,accent.with_alpha(.23f));
    const bool compactTabs=!g->tabs.empty() && grid.top<166;
    if(!compactTabs)ui::text(list,f.display,fit(f.display,g->title,49,1270),contentLeft-2,
                            g->tabs.empty()?grid.headerBaseline():66,49,kWhite);
    ui::text(list,f.semibold,std::to_string(g->focus+1)+" / "+std::to_string(g->total),
             right,grid.headerBaseline()-2,24,p.text_muted,Align::right);
    std::string caption=choice.title;
    if(!choice.subtitle.empty())caption+="     "+choice.subtitle;
    if(!choice.provider.empty())caption+="     "+choice.provider;
    if(!g->tabs.empty()){
        const float y=compactTabs?grid.headerBaseline()-36:89;
        float x=contentLeft;
        const float room=right-x-(compactTabs?170:0);
        float used=0;
        constexpr float gap=12.8f;
        for(const auto& name:g->tabs)used+=f.semibold.font->measure(name,tabLabelSize)+2*tabPadding+gap;
        const float scale=std::min(1.f,room/used);
        for(int i=0;i<int(g->tabs.size());++i){
            const auto& name=g->tabs[i];
            const bool focus=i==g->control,active=i==g->tab;
            const float width=(f.semibold.font->measure(name,tabLabelSize)+2*tabPadding)*scale;
            if(focus){
                Rect r{x,y,width,tabHeight};
                list.bordered_rect(r,tabFocusRadius,kWhite,focusOutlineWidthPixels(pleazyng_appearance()->strongFocus),
                                   kWhite.with_alpha(focusRingAlpha));
            }else if(active){
                list.rounded_rect({x+tabPadding*scale,y+tabHeight+tabLineGap,tabLineWidth,tabLineHeight},
                                  tabLineHeight/2,Color::rgb(platinum));
            }
            ui::text(list,f.semibold,name,x+.5f*width,y+tabHeight*.5f+tabLabelSize*.34f,tabLabelSize*scale,
                     focus?p.bg_top:active?kWhite:Color::rgb(textTertiary),Align::center);
            x+=width+gap*scale;
        }
        if(g->second>=0){
            if(g->second)ui::text(list,f.semibold,g->recentTitle,contentLeft,grid.top-24,25,kWhite);
            if(g->second<int(g->cards.size()))ui::text(list,f.semibold,g->ratedTitle,contentLeft,
                grid.top+(g->second?grid.pitch:0)-24,25,kWhite);
        }
    }else if(grid.top>=174)
        ui::text(list,f.regular,fit(f.regular,caption,23,right-contentLeft),contentLeft,144,23,p.text_muted);
    if(!g->letters.empty()){
        float y=177;
        for(int i=0;i<int(g->letters.size());i++,y+=26){
            bool focus=g->letter==i;
            if(focus)list.rounded_rect({1840,y-20,38,26},13,kWhite);
            ui::text(list,f.semibold,g->letters.substr(i,1),1859,y,18,focus?p.bg_top:p.text_muted,Align::center);
        }
    }
    for(int i=0;i<int(g->cards.size());i++){
        const auto &card=*g->cards[i];
        bool focused=g->letter<0 && g->control<0 && i==g->slot;
        const bool lower=g->second>0 && i>=g->second;
        float x=grid.x+(width+grid.gap)*(g->second<0?i%columns:lower?i-g->second:i);
        float y=grid.top+grid.pitch*(g->second<0?i/columns:lower?1:0);
        pleazyngCard(list,ctx,card,x,y,width,height,focused,accent,g->album?nullptr:&grid);
    }
    float left=contentLeft;
    if(!g->tabs.empty())
        ui::text(list,f.regular,fit(f.regular,(compactTabs?g->title+"   ·   ":"")+caption,22,right-left),left,951,22,p.text_muted);
    else if(g->kinds.size()>2)for(const auto &kind:g->kinds){
        std::string label=kind.empty()?"All types":kind;
        if(auto n=g->typeTotals.find(kind);n!=g->typeTotals.end())label+="  "+std::to_string(n->second);
        float w=f.semibold.font->measure(label,20)+32;
        if(left+w>right)break;
        bool selected=g->currentKind==kind;
        list.rounded_rect({left,904, w,44},22,selected?kWhite:p.surface_sel);
        ui::text(list,f.semibold,label,left+16,933,20,selected?p.bg_top:p.text_muted);
        left+=w+12;
    }
    const char *help="Cross  Open     Options  Filter & sort     L2 / R2  Type     L1 / R1  Page     Triangle  List     Touchpad  Search     Square  Menu";
    if(!g->letters.empty())help="Cross  Open     R3  A–Z     Options  Filter & sort     L2 / R2  Type     L1 / R1  Page     Triangle  List     Touchpad  Search     Square  Menu";
    if(!g->tabs.empty())help=g->control>=0?
        "Left / Right  Choose tab     Cross  Select     Down  Titles     Touchpad  Search this library     Circle  Sidebar":
        "Cross  Open     Up / Circle  Tabs     Options  Filter & sort     Triangle  List     Touchpad  Search this library";
    if(!g->help.empty())help=g->help.c_str();
    if(g->letter>=0)help="Up / Down   Choose letter          Cross   Jump to title          Circle   Cancel";
    if(g->album)help="Cross  Open     Options  Slideshow     L1 / R1  Page     Triangle  List     Circle  Back";
    ui::text(list,f.regular,fit(f.regular,help,21,right-contentLeft),contentLeft,1010,21,p.text_faint);
    if(g->hint.find("unavailable")!=std::string::npos)
        ui::text(list,f.semibold,fit(f.semibold,g->hint,20,660),right,976,20,p.text_muted,Align::right);
    pleazyngRail(list,ctx);
    return true;
}

extern "C" const plztv::HomeView *pleazyng_dashboard();
static bool pleazyngHome(DrawList &list,const Context &ctx){
    using namespace plztv;
    const auto* home=pleazyng_dashboard();
    if(!home || home->rows.empty())return false;
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    constexpr float x=contentLeft,right=1920-contentRightInset;
    auto spotlight=[&](const Spotlight &item,float opacity){
        if(opacity<=0)return;
        auto *art=item.art.get();
        auto texture=art && !art->pixels.empty()?ctx.textures.pixels(art->pixels.data(),
            art->width,art->height,reinterpret_cast<std::uint64_t>(art->pixels.data())):0;
        auto accent=Color::rgb(art?art->accent:neutralAccent);
        pleazyngBackdrop(list,ctx,texture,art?art->width:0,art?art->height:0,accent,opacity);
        if(pleazyng_appearance()->solid)list.rounded_rect({0,0,1190,heroHeight+25},0,p.bg_top.with_alpha(opacity));
        else list.gradient_rect_h({0,0,1280,heroHeight+25},0,p.bg_top.with_alpha(.64f*opacity),p.bg_top.with_alpha(0));
        if(item.watched && pleazyng_appearance()->badges)pleazyngWatchedCheck(list,x+20,74,opacity);
        else list.rounded_rect({x,72,40,5},2.5f,accent.with_alpha(opacity));
        ui::text(list,f.semibold,fit(f.semibold,item.source,23,860),x+58,82,23,p.text_muted.with_alpha(opacity));
        float size=heroTitleSize;
        while(size>42 && f.display.font->measure(item.title,size)>982)size-=3;
        ui::text(list,f.display,fit(f.display,item.title,size,982),x-3,173,size,kWhite.with_alpha(opacity));
        ui::text(list,f.semibold,fit(f.semibold,item.subtitle,23,970),x,222,23,p.text_muted.with_alpha(opacity));
        for(int i=0;i<std::min(2,int(item.summary.size()));i++)
            ui::text(list,f.regular,fit(f.regular,item.summary[i],24,930),x,270.f+34*i,24,kWhite.with_alpha(.92f*opacity));
    };
    const bool changing=home->fade<1 && !home->previous.title.empty();
    if(changing)spotlight(home->previous,1);
    spotlight(home->hero,changing?home->fade:1);
    bool open=home->onHero && !home->hiddenFocus;
    Rect btn{x,heroHeight-buttonHeight-8,156,buttonHeight};
    list.rounded_rect(btn,buttonHeight/2,open?kWhite:kWhite.with_alpha(.13f));
    ui::text(list,f.semibold,"Open",btn.cx(),btn.cy()+8,23,open?p.bg_top:kWhite,Align::center);
    ui::text(list,f.regular,fit(f.regular,home->shortcuts,21,990),x+188,btn.cy()+8,21,p.text_muted);
    if(!home->clock.empty()){
        list.rounded_rect({right-112,42,112,54},27,Color::rgb(canvas,.68f));
        ui::text(list,f.semibold,home->clock,right-56,78,25,kWhite,Align::center);
    }
    if(!home->notice.empty())ui::text(list,f.semibold,fit(f.semibold,home->notice,21,640),
                                      right-135,77,21,kWhite,Align::right);
    float y=heroHeight+79;
    for(const auto &row:home->rows){
        if(row.posters.empty())continue;
        float width=row.landscape?landscapeSizeWidth:posterSizeWidth;
        float height=row.landscape?landscapeSizeHeight:posterSizeHeight;
        ui::text(list,f.semibold,row.name,x,y-26,30,kWhite);
        ui::text(list,f.semibold,std::to_string(row.cursor+1)+" / "+std::to_string(row.count),
                 right,y-26,21,p.text_faint,Align::right);
        for(int i=0;i<int(row.posters.size());i++){
            const auto &c=*row.posters[i];
            bool focus=&row==&home->rows.front() && i+row.first==row.cursor && !home->onHero && !home->hiddenFocus;
            pleazyngCard(list,ctx,c,x+i*(width+cardGap),y,width,height,focus,Color::rgb(c.accent));
        }
        y+=height+114;
    }
    list.gradient_rect({0,1034,1920,46},0,p.bg_top.with_alpha(0),p.bg_top.with_alpha(.9f));
    pleazyngRail(list,ctx);
    return true;
}


// Draw native navigation inside the same stage as Home, gallery and details.
// Page owns the rows. Only the visible window is copied across the UI boundary.
#include "history_draw.hpp"
#include "speakers_draw.hpp"
extern "C" bool pleazyng_panel_view(plztv::Panel*);
#include "welcome_draw.hpp"
static bool pleazyngPanel(DrawList &list,const Context &ctx){
    plztv::Panel v;
    if(!pleazyng_panel_view(&v))return false;
    if(v.outputSheet){pleazyngSpeakers(list,ctx.fonts,v,*pleazyng_appearance());return true;}
    if(v.setup){
        pleazyngWelcome(list,ctx.fonts,v,pleazyng_appearance()->strongFocus);
        if(auto logo=ctx.textures.icon("../icons/icon_logo.png"))
            list.image(logo,{76.8f,100.8f,73.6f,73.6f},::hui::gfx::kFullUv,kWhite);
        return true;
    }
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    const auto &a=*pleazyng_appearance();
    const float x=plztv::contentLeft;
    const float left=670,split=x+left+56;
    const Color ink=Color::rgb(plztv::canvas),accent=Color::rgb(plztv::neutralAccent);
    list.rounded_rect({0,0,1920,1080},0,ink);
    if(!a.solid && v.historyTab<0)list.glow({x,-320,left,480},160,580,accent.with_alpha(.14f));
    auto tile=[&](Rect r,bool focus,bool selected=false,float radius=plztv::rowRadius){
        const auto fill=focus?kWhite:(selected?accent.with_alpha(.22f):p.surface);
        list.rounded_rect(r,radius,fill);
        if(focus && a.strongFocus)list.bordered_rect(r.inset(-5),radius+4,ink.with_alpha(0),4,accent);
    };
    auto label=[&](const std::string& value,float px,float py,float size,float width,Color color){
        ui::text(list,f.semibold,fit(f.semibold,value,size,width),px,py,size,color);
    };
    if(v.historyTab>=0){
        for(size_t i=0;i<v.albumArt.size();++i){
            auto& image=v.albumArt[i];
            if(image && !image->pixels.empty())
                v.albumTexture[i]=ctx.textures.pixels(image->pixels.data(),image->width,image->height);
        }
        pleazyngHistory(list,f,v,a,ctx.textures.icon("../icons/icon_trash.png"),
                        ctx.textures.icon("../icons/icon_speaker.png"));
        pleazyngRail(list,ctx);return true;
    }
    if(!v.actions.empty()){
        const float right=1920-plztv::contentRightInset;
        bool big=a.textSize!=0;
        float first=v.downloads?196:68,px=v.downloads?x:480;
        float pitch=big?125:v.downloads?99:76;
        if(v.downloads){
            label(v.queue?"Downloads":v.title,x,74,40,820,kWhite);
            label(v.hint,x+825,70,20,right-x-825,p.text_muted);
            float width=(right-x+12)/v.actions.size()-12;
            for(size_t i=0;i<v.actions.size();i++){
                auto& r=v.actions[i];float left=x+(width+12)*i;
                tile({left,109,width,plztv::buttonHeight},r.selected,false,plztv::tabFocusRadius);
                label(r.title,left+17,144,20,width-34,r.selected?ink:kWhite);
            }
            if(v.queue)label("Queue",x,185,17,220,p.text_muted);
        }else{
            // Files without server artwork get the bundled music icon.
            Rect art{x,68,278,278};
            list.rounded_rect(art,plztv::posterRadius,p.surface_sel);
            if(auto icon=ctx.textures.icon("../icons/icon_speaker.png"))
                list.image(icon,{art.cx()-54,art.cy()-54,108,108},::hui::gfx::kFullUv,p.text_muted);
            label(v.title,x,406,36,300,kWhite);
            label(std::to_string(v.total)+" tracks",x,445,22,290,p.text_muted);
            for(size_t i=0;i<v.actions.size();i++){
                const auto& r=v.actions[i];float top=490+73*i;
                tile({x,top,286,plztv::buttonHeight},r.selected);
                label(r.title,x+15,top+35,20,256,r.selected?ink:kWhite);
            }
        }
        if(!v.total)label(v.queue?"No transfers in the queue":"No items",px,first+50,26,1024,p.text_muted);
        for(size_t i=0;i<v.rows.size();i++){
            const auto& r=v.rows[i];
            float top=first+i*pitch;
            Rect rect{px,top,right-px,pitch-10};
            if(r.selected)tile(rect,true);
            const Color text=r.selected?ink:kWhite,muted=r.selected?ink:p.text_muted;
            float ty=top+rect.h*.5f;
            std::string number=std::to_string(v.first+int(i)+1);
            label(number,px+16,ty+7,19,66,muted);
            float maxWidth=right-px-(v.downloads?670:345);
            label(r.title,px+92,ty+(v.downloads?-3:8),23,maxWidth,text);
            if(v.downloads)label(r.description,px+92,ty+23,19,maxWidth,muted);
            if(v.queue && v.first+int(i)==0 && v.percent>=0){
                Rect progress{right-470,ty-3,254,6};
                list.rounded_rect(progress,3,muted.with_alpha(.28f));
                progress.w*=std::clamp(v.percent,0,100)/100.f;
                if(progress.w>0)list.rounded_rect(progress,3,text);
            }
            ui::text(list,f.semibold,fit(f.semibold,r.badge,20,180),right-17,ty+7,20,muted,Align::right);
        }
        const auto& foot=v.heading.empty()?v.hint:v.heading;
        label(foot,x,1020,20,1350,p.text_muted);
        if(v.total>int(v.rows.size()))
            ui::text(list,f.semibold,std::to_string(v.first+1)+" – "+std::to_string(v.first+v.rows.size())+
                     " / "+std::to_string(v.total),right,1020,20,p.text_muted,Align::right);
        pleazyngRail(list,ctx);return true;
    }
    label(v.title,x,106,50,1700,kWhite);
    label(v.hint,x,164,23,1690,p.text_muted);
    if(v.search){
        tile({x,221,left,86},false,true);
        auto q=v.query;
        if(q.size()>36){
            size_t begin=q.size()-36;
            while(begin<q.size() && (static_cast<unsigned char>(q[begin])&0xc0)==0x80)++begin;
            q="…"+q.substr(begin);
        }
        label(q+"|",x+20,274,30,left-40,kWhite);
        const std::string tail[]={"Space","Del","Clear","IME","List","Go"};
        for(int k=0;k<42;++k){
            float px=x+(left+10)/6*(k%6),py=337+82*(k/6);
            bool on=v.keyboard && v.key==k;
            Rect box{px,py,(left+10)/6-10,70};
            tile(box,on,false,plztv::keyRadius);
            const auto key=k<36?std::string(1,plztv::keyboardKeys[k]):tail[k-36];
            ui::text(list,f.semibold,key,box.cx(),py+44,k<36?26:18,on?ink:kWhite,Align::center);
        }
        label(v.keyboard?"Triangle   System keyboard     Options   Search":v.heading,x,974,20,left,p.text_muted);
    }else if(!v.sections.empty()){
        int selected=0;
        for(size_t i=0;i<v.sections.size();i++)if(v.sections[i].selected)selected=int(i);
        const int count=a.textSize?10:12;
        const int first=std::clamp(selected-count/2,0,std::max(0,int(v.sections.size())-count));
        const float pitch=a.textSize?76:64;
        for(int i=first;i<std::min(int(v.sections.size()),first+count);++i){
            const auto& row=v.sections[i];
            const float py=215+(i-first)*pitch;
            const bool on=v.settings && row.selected;
            tile({x,py,left,pitch-6},on,row.selected);
            label(row.title,x+22,py+pitch*.6f,23,row.badge.empty()?left-44:left-230,on?ink:kWhite);
            label(row.badge,x+left-189,py+pitch*.6f,19,168,on?ink:p.text_muted);
        }
        label(std::to_string(selected+1)+" / "+std::to_string(v.sections.size()),x,1026,20,left,p.text_muted);
    }else{
        label(v.heading,x,320,38,left,kWhite);
        if(!v.rows.empty())for(const auto& row:v.rows)if(row.selected){
            label(row.badge,x,383,23,left,accent);
            std::string rest=row.description;
            if(rest.size()>1024){
                size_t end=1024;
                while(end && (static_cast<unsigned char>(rest[end])&0xc0)==0x80)--end;
                rest.resize(end);
            }
            for(int n=0;n<8 && !rest.empty();++n){
                auto end=std::min<size_t>(rest.size(),180);
                while(end<rest.size() && end && (static_cast<unsigned char>(rest[end])&0xc0)==0x80)--end;
                while(end>0 && f.regular.font->measure(rest.substr(0,end),24)>left){
                    --end;
                    while(end && (static_cast<unsigned char>(rest[end])&0xc0)==0x80)--end;
                }
                if(!end)break;
                if(end<rest.size()){
                    auto space=rest.rfind(' ',end);
                    if(space!=std::string::npos && space>end/2)end=space;
                }
                ui::text(list,f.regular,rest.substr(0,end),x,452+45*n,24,p.text_muted);
                rest.erase(0,end);if(!rest.empty() && rest[0]==' ')rest.erase(0,1);
            }
        }
    }
    const float width=1842-split;
    if(v.settings){
        label(v.heading,split,324,39,width,kWhite);
        for(const auto& row:v.sections)if(row.selected)label(row.badge,split,406,29,width,accent);
    }else{
        const float pitch=a.textSize?124:96;
        for(size_t i=0;i<v.rows.size();i++){
            const auto& r=v.rows[i];
            const float py=215+i*pitch;
            tile({split,py,width,pitch-9},r.selected,false,plztv::tallRowRadius);
            label(r.title,split+23,py+pitch*.39f,25,r.badge.empty()?width-46:width-269,r.selected?ink:kWhite);
            label(r.badge,split+width-223,py+pitch*.39f,18,197,r.selected?ink:accent);
            label(r.description,split+23,py+pitch*.74f,19,width-46,r.selected?ink:p.text_muted);
        }
        if(v.total)label(std::to_string(v.first+1)+"–"+std::to_string(v.first+v.rows.size())+" / "+std::to_string(v.total),
                          split,1026,20,290,p.text_muted);
        else label(v.hint,split,330,25,width,p.text_muted);
    }
    label("Cross   Select      Circle   Back      Square   Menu",split+308,1026,19,width-308,p.text_muted);
    pleazyngRail(list,ctx);
    return true;
}
