// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside evo::kit. Use the Flutter More sheet width and video scrim.
static void plz_player_draw(DrawList& list,const Context& ctx){
    using namespace plztv;
    const auto& tools=playbackTools;
    if(!tools.opened)return;
    const auto& f=ctx.fonts;
    const Color fg=Color::rgb(platinum),quiet=Color::rgb(textBody),bg=Color::rgb(playerSurface);
    const Rect panel{1920-playerSheetWidth,0,playerSheetWidth,1080};
    list.rounded_rect({0,0,1920,1080},0,Color::rgb(sheetDim).with_alpha(sheetDimOpacity));
    list.rounded_rect(panel,0,bg);
    list.rounded_rect({panel.x,0,1.6f,panel.h},0,fg.with_alpha(glassBorder));
    const float left=panel.x+36,right=panel.x+panel.w-36;
    ui::text(list,f.semibold,"More",left,65,30,fg);
    ui::text(list,f.regular,fit(f.regular,tools.title,19,panel.w-72),left,98,19,quiet);
    list.rounded_rect({panel.x,115,panel.w,1.6f},0,fg.with_alpha(glassBorder));
    float y=119;
    for(int i=0;i<PlaybackTools::Count;++i){
        if(i==PlaybackTools::Jump || i==PlaybackTools::Aspect || i==PlaybackTools::Save){
            const char* group=i==PlaybackTools::Jump?"Playback":i==PlaybackTools::Aspect?"Picture and sync":"Advanced";
            ui::text(list,f.semibold,group,left,y+33,17,quiet);
            y+=49;
        }
        const bool focus=i==tools.selection;
        const Rect row{panel.x+22,y,panel.w-44,51.2f};
        if(focus)list.rounded_rect(row,rowRadius,fg);
        const float amount=std::min(183.f,f.regular.font->measure(tools.value[i],20)+2);
        ui::text(list,f.semibold,fit(f.semibold,std::string(tools.label(i)),20,right-left-amount-24),
                 left,row.y+33,20,focus?bg:fg);
        ui::text(list,f.regular,fit(f.regular,tools.value[i],20,amount),right,row.y+33,20,focus?bg:quiet,Align::right);
        y+=54.4f;
    }
    const auto note=tools.hint.empty()?"Left / Right to adjust     Cross to apply":tools.hint;
    ui::text(list,f.regular,fit(f.regular,note,19,panel.w-72),left,984,19,fg);
    ui::text(list,f.regular,"Square to reset     Circle to close",left,1022,19,quiet);
}
