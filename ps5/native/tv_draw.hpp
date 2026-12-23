// SPDX-License-Identifier: GPL-3.0-or-later
// Included in evo::kit, where DrawList, fit(), and the artwork cache live.
extern "C" int pleazyng_drawer(int*,int*,const char**,const char**);
extern "C" bool pleazyng_list_active();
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

static void pleazyngRail(DrawList &list,const Context &ctx){
    using namespace plztv;
    const char *entries[16],*icons[16];
    int current=0,selected=0;
    int n=pleazyng_drawer(&current,&selected,entries,icons);
    if(!n)return;
    bool open=current>=0;
    static float last=0,phase=0;
    float dt=std::clamp(ctx.time-last,0.f,.1f);last=ctx.time;
    phase=std::clamp(phase+(open?dt:-dt)/railToggle,0.f,1.f);
    float t=1-std::pow(1-phase,3.f);
    const float x=railSheetLeft*t,y=railSheetInset*t;
    const float w=railRestWidth+(railOpenWidth-railRestWidth)*t;
    const float radius=t*railSheetRadius;
    const auto& fonts=ctx.fonts;
    const auto light=Color::rgb(platinum);
    const auto ink=Color::rgb(canvas);
    if(t>0)list.rounded_rect({0,0,1920,1080},0,Color::rgb(0x050608,.58f*t));
    const Rect sheet{x,y,w,1080-2*y};
    list.gradient_rect_h(sheet,radius,ink.with_alpha(.90f+.06f*t),ink.with_alpha(.48f+.46f*t));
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

static void pleazyngBackdrop(DrawList &list,const Context &ctx,uint32_t tex,int aw,int ah,Color glow){
    const auto bg=Color::rgb(plztv::canvas);
    list.rounded_rect({0,0,1920,1080},0,bg);
    const float height=plztv::heroArtHeight+108;
    if(!tex || aw<=0 || ah<=0){
        list.glow({830,100,670,height-205},110,265,glow.with_alpha(.22f));
        if(auto logo=ctx.textures.icon("../icons/icon_logo.png"))
            list.image(logo,{1320,105,288,288},::hui::gfx::kFullUv,kWhite);
        return;
    }
    // Preserve the aspect ratio. Posters use a contained portrait crop.
    float width=aw<ah?height*aw/ah:std::min(1560.f,height*float(aw)/ah);
    const Rect box{(aw<ah?1680.f:1920.f)-width,0,width,height};
    float uvw=std::min(1.f,width*ah/(height*aw));
    list.image(tex,box,{(1-uvw)*.5f,0,uvw,1},kWhite);
    list.gradient_rect_h({box.x,0,box.w*.75f,height},0,bg,bg.with_alpha(0));
    list.gradient_rect({0,height*.51f,1920,height*.49f},0,bg.with_alpha(0),bg);
    list.gradient_rect({0,0,1920,138},0,bg.with_alpha(.55f),bg.with_alpha(0));
}

extern "C" const plztv::Details *pleazyng_details();
static bool pleazyngTitle(DrawList &list,const Context &ctx){
    auto d=pleazyng_details();
    if(!d || d->actions.empty())return false;
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    const Color accent=Color::rgb(d->accent);
    const float x=plztv::contentLeft;
    auto tex=d->pixels.empty()?0:ctx.textures.pixels(d->pixels.data(),d->width,d->height,
        reinterpret_cast<std::uint64_t>(d->pixels.data()));
    pleazyngBackdrop(list,ctx,tex,d->width,d->height,accent);
    list.gradient_rect_h({0,0,1350,795},0,p.bg_top.with_alpha(.8f),p.bg_top.with_alpha(0));
    list.rounded_rect({x,141,44,5},2.5f,accent);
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

extern "C" const plztv::Gallery *pleazyng_gallery();
static bool pleazyngGallery(DrawList &list,const Context &ctx){
    using namespace plztv;
    auto g=pleazyng_gallery();
    if(!g || g->cards.empty() || g->focus<g->first || g->focus>=g->first+int(g->cards.size()))return false;
    const auto &f=ctx.fonts;
    const auto &p=ctx.palette;
    const auto &choice=*g->cards[g->focus-g->first];
    const Color accent=Color::rgb(choice.accent);
    constexpr float right=1920-contentRightInset;
    constexpr float width=(right-contentLeft-cardGap*(Gallery::columns-1))/Gallery::columns;
    constexpr float height=314;
    list.rounded_rect({0,0,1920,1080},0,p.bg_top);
    list.glow({1020,-380,700,435},168,400,accent.with_alpha(.23f));
    ui::text(list,f.display,fit(f.display,g->title,49,1270),contentLeft-2,97,49,kWhite);
    ui::text(list,f.semibold,std::to_string(g->focus+1)+" / "+std::to_string(g->total),
             right,95,24,p.text_muted,Align::right);
    std::string caption=choice.title;
    if(!choice.subtitle.empty())caption+="     "+choice.subtitle;
    if(!choice.provider.empty())caption+="     "+choice.provider;
    ui::text(list,f.regular,fit(f.regular,caption,23,right-contentLeft),contentLeft,144,23,p.text_muted);
    for(int i=0;i<int(g->cards.size());i++){
        const auto &card=*g->cards[i];
        bool focused=g->first+i==g->focus;
        float x=contentLeft+(width+cardGap)*(i%Gallery::columns);
        float y=181.f+398.f*(i/Gallery::columns);
        Rect r{x,y,width,height};
        if(focused){
            r=r.inset(-.5f*width*(focusScale-1.f));
            list.glow(r,landscapeRadius,20,accent.with_alpha(.33f));
        }
        auto tex=card.pixels.empty()?0:ctx.textures.pixels(card.pixels.data(),card.width,card.height,
            reinterpret_cast<std::uint64_t>(card.pixels.data()));
        if(tex){
            draw_art_fit(list,tex,card.width,card.height,r,landscapeRadius,
                         kWhite.with_alpha(focused?1.f:restBrightness),p.surface_sel,p.surface);
        }else{
            list.gradient_rect(r,landscapeRadius,kWhite.with_alpha(.12f),kWhite.with_alpha(.055f));
            if(auto icon=ctx.textures.icon("../icons/icon_list_video.png"))
                list.image(icon,{r.cx()-25,r.cy()-57,50,50},::hui::gfx::kFullUv,p.text_muted);
            ui::text(list,f.semibold,fit(f.semibold,card.provider,21,width-22),r.cx(),r.cy()+40,
                     21,p.text_muted,Align::center);
        }
        if(card.favorite || card.watched){
            const char *flag=card.watched?(card.favorite?"Watched   +":"Watched"):"Favorite";
            float w=f.semibold.font->measure(flag,18)+26;
            list.rounded_rect({r.x+10,r.y+10,w,36},18,Color::rgb(canvas,.86f));
            ui::text(list,f.semibold,flag,r.x+23,r.y+34,18,kWhite);
        }
        if(card.progress>0){
            list.rounded_rect({r.x+9,r.y+r.h-17,r.w-18,8},4,Color::rgb(canvas,.75f));
            list.rounded_rect({r.x+9,r.y+r.h-17,std::max(8.f,(r.w-18)*card.progress),8},4,kWhite);
        }
        if(focused)list.bordered_rect(r.inset(-1.6f*focusRingGap),landscapeRadius+2,
                       kWhite.with_alpha(0),1.6f*focusRingWidth,kWhite.with_alpha(focusRingAlpha));
        ui::text(list,f.semibold,fit(f.semibold,card.title,22,width),x,y+354,22,focused?kWhite:p.text_muted);
    }
    const char *help="Cross   Open        Triangle   List view        L1 / R1   Page        Square   Menu        Circle   Back";
    ui::text(list,f.regular,help,contentLeft,1010,21,p.text_faint);
    if(g->hint.find("unavailable")!=std::string::npos)
        ui::text(list,f.semibold,fit(f.semibold,g->hint,20,660),right,1010,20,p.text_muted,Align::right);
    pleazyngRail(list,ctx);
    return true;
}
