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
    const bool picking=tools.choice>=0,advanced=tools.selection>PlaybackTools::Advanced;
    const bool dialogue=picking && tools.selection==PlaybackTools::Subtitle;
    const char* heading=picking?tools.label(tools.selection):advanced?"Advanced":"More";
    ui::text(list,f.semibold,heading,left,65,30,fg);
    ui::text(list,f.regular,fit(f.regular,tools.title,19,panel.w-72),left,98,19,quiet);
    list.rounded_rect({panel.x,115,panel.w,1.6f},0,fg.with_alpha(glassBorder));
    float y=119;
    int start=picking?0:advanced?PlaybackTools::Jump:PlaybackTools::Speed;
    int end=picking?tools.items:advanced?PlaybackTools::Count:PlaybackTools::Advanced+1;
    for(int i=start;i<end;++i){
        if(!picking && (i==PlaybackTools::Speed || i==PlaybackTools::Zoom || i==PlaybackTools::Save)){
            const char* group=i==PlaybackTools::Speed?"Playback":i==PlaybackTools::Zoom?"Picture and sync":"Bookmarks and repeat";
            ui::text(list,f.semibold,group,left,y+33,17,quiet);
            y+=49;
        }
        const bool focus=i==(picking?tools.choice:tools.selection);
        const std::string value=picking?(i==tools.chosen?"Selected":""):tools.value[i];
        const Rect row{panel.x+22,y,panel.w-44,51.2f};
        if(focus)list.rounded_rect(row,rowRadius,fg);
        const float amount=std::min(183.f,f.regular.font->measure(value,20)+2);
        ui::text(list,f.semibold,fit(f.semibold,picking?tools.choices[i]:std::string(tools.label(i)),20,right-left-amount-24),
                 left,row.y+33,20,focus?bg:fg);
        ui::text(list,f.regular,fit(f.regular,value,20,amount),right,row.y+33,20,focus?bg:quiet,Align::right);
        y+=54.4f;
    }
    if(dialogue)ui::text(list,f.regular,fit(f.regular,tools.preview,22,panel.w-72),left,y+60,22,fg);
    const auto note=tools.hint.empty()?(dialogue?"Left / Right for lines     Cross to apply":
                     "Left / Right to adjust     Cross to apply"):tools.hint;
    ui::text(list,f.regular,fit(f.regular,note,19,panel.w-72),left,984,19,fg);
    ui::text(list,f.regular,picking || advanced?"Square to reset     Circle to return":"Square to reset     Circle to close",left,1022,19,quiet);
}
