// SPDX-License-Identifier: GPL-3.0-or-later
// Native primitives for the six built-in scenes in music_visualizer_painter.dart.
static void plz_visualizer_draw(DrawList& list,const Context& ctx,const plztv::MusicPanel& music,
                                uint32_t cover,const std::string& title){
    using V=plztv::Visualizer;
    const auto& s=music.visualizer;
    const auto& f=ctx.fonts;
    auto white=Color::rgb(plztv::platinum),black=Color::rgb(plztv::canvas);
    const float t=s.still?0:s.phase,energy=s.still?0:s.level,hit=s.still?0:s.transient;
    constexpr float tau=6.2831853f;
    constexpr unsigned palette[]={0x65e8ff,0xad96ff,0xff90cb,0x7cffce};
    auto tint=[&](int i,float alpha){return Color::rgb(palette[i%4],alpha);};
    list.gradient_rect({0,0,1920,1080},0,Color::rgb(0x06070d),Color::rgb(0x101325));
    list.glow({590,300,740,450},200,450,tint(s.scene,.08f+.08f*energy));
    auto path=[&](int samples,int index,auto point){
        auto last=point(0.f);
        for(int i=1;i<=samples;i++){
            auto p=point(float(i)/samples);
            if(std::abs(last.first-p.first)+std::abs(last.second-p.second)>.01f){
                list.line(last.first,last.second,p.first,p.second,6.f,tint(index,.085f));
                list.line(last.first,last.second,p.first,p.second,1.8f,tint(index,.8f));
            }
            last=p;
        }
    };
    switch(s.scene){
    case V::Aurora:
        for(int layer=0;layer<9;layer++){
            float r=layer/8.f,a=1080*(.045f+energy*.035f+hit*.045f);
            path(164,layer,[&](float u){
                float wave=std::sin(u*tau*(1+r)+t*.54f+layer*.62f);
                float detail=std::sin(u*17-t*.31f+layer*1.4f);
                return std::make_pair(u*1920,1080*(.19f+r*.62f)+wave*a*(.58f+r*.14f)+detail*1080*(.012f+.005f*energy));
            });
        }
        break;
    case V::Bloom:
        for(int layer=0;layer<5;layer++)path(224,layer,[&](float u){
            float a=tau*u,r=t*(.08f+layer*.014f)*(layer%2?-1:1);
            float petal=.57f+.34f*std::cos(14*a+r+layer*.43f)+.06f*std::sin(a*3-t*.23f+layer);
            float radius=1080*(.33f+energy*.035f+hit*.04f)*(.42f+layer*.125f)*petal;
            return std::make_pair(960+106*std::sin(t*.16f)+radius*std::cos(a),529+49*std::cos(t*.13f)+radius*std::sin(a));
        });
        break;
    case V::Orbitals:
        for(int i=0;i<7;i++){
            float a=t*(.11f+i*.017f)*(i%2?-1:1),c=std::cos(a),sn=std::sin(a);
            path(144,i,[&](float u){
                float angle=tau*u;
                float r=1080*(.2f+energy*.025f+hit*.03f)*(1+.035f*std::sin(angle*3+t*.33f+i*1.6f));
                float x=std::cos(angle)*r*(.55f+i*.22f),y=std::sin(angle)*r*(.34f+i*.13f);
                return std::make_pair(960+x*c-y*sn,540+y*c+x*sn);
            });
        }
        break;
    case V::Prism:
        for(int i=0;i<24;i++)for(int band=0;band<7;band++){
            float a=i*tau/24+t*.075f,b=a+tau/24;
            float mid=(a+b)/2+.065f*std::sin(t*.2f+i*.7f+band);
            float radius=1080*(.39f+(energy+hit)*.035f),r=radius*(.07f+band*.128f),outer=r+radius*.128f;
            float tri[]={960+r*std::cos(a),540+r*std::sin(a),960+outer*std::cos(mid),540+outer*std::sin(mid),
                         960+r*std::cos(b),540+r*std::sin(b)};
            list.polygon(tri,3,tint(i+band*2,.16f+.32f*energy+.1f*std::sin(t+i+band)));
            for(int j:{0,2})list.line(tri[j],tri[j+1],tri[j+2],tri[j+3],1.1f,tint(i+band*2,.78f));
        }
        break;
    case V::Tunnel:
        for(int i=0;i<22;i++){
            float z=std::fmod(i/22.f+t*.22f,1.f);
            float r=1080*(.58f+energy*.035f+hit*.055f)*(.03f+z*z);
            float x=960+134*std::sin(t*.12f),y=529+59*std::cos(t*.16f);
            list.ring(x,y,r,3+z*5,tint(i,.1f));
            list.ring(x,y,r,1+z*2,tint(i,.8f*std::sin(z*tau*.5f)));
        }
        break;
    case V::TrackMap:
        for(size_t i=0;i<s.history.size();i++){
            float x=4+12*float(i),h=2+350*(s.still?0:s.history[i]);
            list.rounded_rect({x,540-h,7,h*2},3,tint(int(i/40),.84f));
        }
        break;
    }
    auto label=[&](const std::string& words,float x,float y,float size,float width,Color color){
        ui::text(list,f.semibold,fit(f.semibold,words,size,width),x,y,size,color);
    };
    list.rounded_rect({77,922,758,94},12,black.with_alpha(.8f));
    if(cover)list.image(cover,{94,940,58,58},::hui::gfx::kFullUv,white,10);
    float x=cover?171:97;
    label(title,x,music.artist.empty()?978:963,21,809-x,white);
    label(music.artist,x,993,17,809-x,white.with_alpha(.74f));
    list.rounded_rect({1472,954,371,62},12,black.with_alpha(.8f));
    label(std::string(V::names[s.scene])+"   "+std::to_string(s.scene+1)+" / 6",1498,994,21,325,white);
    if(s.details || s.still){
        label(s.still?"Reduced motion":music.paused?"Paused":
            music.signal+"    Peak "+std::to_string(int(s.peak*100))+"%",77,78,20,1000,white);
    }
    if(s.menu){
        list.rounded_rect({1170,95,670,603},24,Color::rgb(plztv::playerSurface,.97f));
        label("Visualization options",1210,165,30,580,white);
        const std::string choices[]={V::names[s.scene],s.locked?"Lock preset    On":"Lock preset    Off",
            s.shuffle?"Shuffle presets    On":"Shuffle presets    Off",
            "Change every "+std::to_string(V::intervals[s.interval])+" seconds",
            s.details?"Playback details    On":"Playback details    Off","Return to Now Playing"};
        for(int i=0;i<V::Options;i++){
            float y=200+i*76.f;
            if(s.option==i)list.rounded_rect({1190,y,630,68},12,white);
            label(choices[i],1210,y+43,22,578,i==s.option?black:white);
        }
    }
    if(!music.notice.empty())label(music.notice,77,148,20,968,white);
}
