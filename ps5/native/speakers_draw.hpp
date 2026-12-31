// SPDX-License-Identifier: GPL-3.0-or-later
// NgSpeakersPanel and NgSheetFrame, 1200 logical units across the TV stage.
template<class View,class Style>
static void pleazyngSpeakers(DrawList& list,const ui::Fonts& fonts,const View& panel,const Style& a,bool overlay=false){
    const float t=panel.sheetProgress;
    const float width=plztv::speakerWidth;
    const float x=1920-width+.025f*width*(1-t);
    auto color=[t](unsigned rgb){return Color::rgb(rgb,t);};
    const auto white=color(plztv::sheetFocusFill),ink=color(0x07080b),dim=color(0xa7b0bf);
    list.rounded_rect({0,0,1920,1080},0,overlay?Color::rgb(plztv::sheetDim,plztv::sheetDimOpacity*t):Color::rgb(0x0a0a0a));
    list.shadow({x-19.2f,12.8f,width,1054.4f},16,83.2f,Color::rgb(0,.78f*t));
    list.rounded_rect({x,0,width+20,1080},16,color(0x0e1117));
    list.rounded_rect({x,12,1.6f,1056},0,color(0x24272c));
    list.rounded_rect({x,112,width,1.6f},0,color(0x202328));
    auto text=[&](const ui::FontRef& font,const std::string& value,float dx,float y,float size,float width,Color c){
        ui::text(list,font,fit(font,value,size,width),x+dx,y,size,c,Align::left,-size*.02f);
    };
    text(fonts.display,panel.title,35.2f,65.6f,28,width-70.4f,white);
    text(fonts.regular,panel.hint,35.2f,97.6f,16.96f,width-70.4f,dim);
    float top=128;
    for(auto& row:panel.rows){
        bool detail=!row.description.empty();
        float height=a.textSize?93.f:detail?70.4f:60.8f;
        Rect r{x+plztv::sheetInset,top,width-2*plztv::sheetInset,height};
        auto fg=row.selected?ink:white,secondary=row.selected?color(0x4b5563):dim;
        if(row.selected){
            list.rounded_rect(r,plztv::sheetRowRadius,white);
            if(a.strongFocus)list.bordered_rect(r.inset(-4),14,ink.with_alpha(0),3,white);
        }
        float mid=r.cy();
        bool chosen=row.badge=="tv-current" || row.badge=="speaker-current";
        float available=r.w-(chosen?143.2f:85.2f);
        text(fonts.semibold,row.title,83.2f,mid+(detail?-5:7.5f),20.f,available,fg);
        if(detail)text(fonts.regular,row.description,83.2f,mid+(a.textSize?26:20.8f),19.2f,available,secondary);
        float cx=x+54.4f;
        auto icon=row.selected?ink:dim;
        auto line=[&](float l,float y,float e,float d){list.line(cx+l,mid+y,cx+e,mid+d,1.9f,icon);};
        if(row.badge=="tv" || row.badge=="tv-current"){
            list.bordered_rect({cx-9,mid-7,18,12},1.8f,ink.with_alpha(0),1.9f,icon);
            line(-4,8,4,8);
        }else if(row.badge=="advanced"){
            list.circle(cx,mid,4.8f,icon);list.circle(cx,mid,2.8f,row.selected?white:color(0x0e1117));
            for(int i=0;i<8;i++){
                float u=std::cos(i*.78539816f),v=std::sin(i*.78539816f);
                line(u*7,v*7,u*10,v*10);
            }
        }else if(row.badge=="cast"){
            line(-8,-3,-8,-8);line(-8,-8,9,-8);line(9,-8,9,7);line(9,7,1,7);
            list.circle(cx-8,mid+7,1.6f,icon);
            for(float radius:{4.f,7.f})for(int i=0;i<6;i++){
                float k=.2617994f;
                line(-8+radius*std::sin(i*k),7-radius*std::cos(i*k),
                     -8+radius*std::sin((i+1)*k),7-radius*std::cos((i+1)*k));
            }
        }else{
            line(-7,-2,-7,2);line(-7,-2,-4,-2);line(-7,2,-4,2);
            line(-4,-2,0,-6);line(-4,2,0,6);line(0,-6,0,6);
            line(3,-3,5,0);line(5,0,3,3);
        }
        if(chosen){
            list.circle(x+width-56,mid,14.4f,fg);
            list.circle(x+width-56,mid,11.7f,row.selected?white:color(0x0e1117));
            list.circle(x+width-56,mid,6.4f,fg);
        }
        top+=height+plztv::sheetRowGap;
    }
    if(panel.total>int(panel.rows.size())){
        float step=912.f/panel.total;
        list.rounded_rect({x+width-12,128+step*panel.first,4,step*panel.rows.size()},2,dim);
    }
}
