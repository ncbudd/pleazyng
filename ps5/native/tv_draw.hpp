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
    float pitch=railRowHeight+12.f;
    for(int i=0;i<n;i++){
        bool focused=open && i==current,active=i==selected;
        float cy=i<n-2?167.f+pitch*i:1080-76.f-pitch*(n-1-i);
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
    list.glow({830,100,670,height-205},110,265,glow.with_alpha(.22f));
    if(!tex || aw<=0 || ah<=0){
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
