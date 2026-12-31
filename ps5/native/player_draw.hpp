// SPDX-License-Identifier: GPL-3.0-or-later
// Called last in OsdScreen::draw. The same TV canvas and focus ring as the Hub.
static void plz_player_draw(DrawList& list,const Context& ctx){
    const auto& tools=plztv::playbackTools;
    if(!tools.opened)return;
    const auto& f=ctx.fonts;
    const Color fg=Color::rgb(plztv::platinum),quiet=Color::rgb(plztv::textBody);
    const Rect panel{1152,96,672,888};
    list.rounded_rect(panel,plztv::panelRadius,Color::rgb(plztv::canvas).with_alpha(.97f));
    list.bordered_rect(panel,plztv::panelRadius,kClear,1.5f,fg.with_alpha(plztv::glassBorder));
    ui::text(list,f.semibold,"Playback tools",panel.x+40,170,38,fg);
    for(int i=0;i<plztv::PlaybackTools::Count;++i){
        bool focus=i==tools.selection;
        Rect row{panel.x+32,206.f+70*i,panel.w-64,62};
        if(focus)list.bordered_rect(row,plztv::rowRadius,fg.with_alpha(.13f),plztv::focusRingWidth,fg.with_alpha(plztv::focusRingAlpha));
        ui::text(list,f.semibold,tools.label(i),row.x+20,row.y+40,26,focus?fg:quiet);
        ui::text(list,f.regular,tools.value[i],row.x+row.w-20,row.y+40,24,focus?fg:quiet,Align::right);
    }
    const auto note=tools.hint.empty()?"Left / Right to adjust     Cross to apply":tools.hint;
    ui::text(list,f.regular,fit(f.regular,note,22,panel.w-80),panel.x+40,890,22,fg);
    ui::text(list,f.regular,"Square to reset     Circle to close",panel.x+40,938,22,quiet);
}
