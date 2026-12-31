// SPDX-License-Identifier: GPL-3.0-or-later
// Page state from test/ng/s3/onb_goldens_test.dart. No reference pixels
// are passed to the renderer. QR data comes from the test's authUrl.
template<class Image>
static void onboardingFrame(const std::string& name,hui::gfx::DrawList& list,
                            const hui::ui::Fonts& fonts,Image image){
    using namespace hui::gfx;
    const int number=std::stoi(name.substr(4,2));
    if(number>=10){
        plztv::Panel v;
        auto& p=v.picker;
        const char* names[]={"Alex","Sam","Kids","Guest","Jordan","Taylor","Casey","Riley","Morgan",
                             "Robin","Jamie","Avery","Quinn","Drew","Parker","Rowan","Skyler","Devon"};
        for(int i=0;i<18;i++){
            const char* description=!i?"Admin":(i==2 || i==7 || i==12)?"Kids profile":"";
            p.tiles.push_back({names[i],description,plztv::profileColors[i%8],i==1 || i==4 || i==6 || i==9 || i==13});
        }
        p.tiles.push_back({"Add profile","",0,false,true});
        v.title="Who’s watching?";v.clock=number==10?"8:40 PM":"8:30 PM";
        p.selected=number==10?8:1;
        if(number==10)v.heading="18 profiles on Tower";
        else{
            p.pad=true;p.wrong=number==12;p.dots=p.wrong?0:2;p.key=p.wrong?0:6;
            v.query="Enter PIN · Sam";
        }
        overlay::pleazyngPicker(list,fonts,v,{});
        return;
    }
    auto logo=image("../icons/icon_pleazyng_compact.png");
    if(number==1){
        plztv::Panel v;
        v.setup=true;v.total=12;v.clock="8:30 PM";
        v.hint="Your movies, shows and music on the big screen. Connect a library to begin.";
        v.query="Privacy policy";v.heading="With Plex, what happens next";
        v.steps={"Sign in with a code or your phone","Pick the server to watch from","Choose a library"};
        v.rows={{"Plex","Sign in with a code or your phone’s camera","plex",true},
                {"Plex server by address","For a server you reach without a Plex account","address"},
                {"Connect to Jellyfin","Server address, then your name and password","server"},
                {"Connect to Emby","Server address, then your name and password","server"},
                {"Files on this TV or your network","Folders, USB drives and shared folders","files"},
                {"Music","","music"},{"Podcasts","","radio"},{"Live TV","","live"},{"Games","","game"},
                {"Private connections","","private"},{"Other services","Streaming, live TV, books and remote libraries","other"},
                {"Continue without a server","You can add a connection later in Settings","skip"}};
        overlay::pleazyngWelcome(list,fonts,v,false);
        list.image(logo,{76.8f,100.8f,73.6f,73.6f},kFullUv,Color::rgb(0xffffff));
        return;
    }
    plztv::LinkView v;
    v.clock="8:31 PM";
    if(number==5 || number==6){
        v.clock="8:33 PM";
        v.selecting=true;v.finding=number==5;
        v.notice="You can add or switch servers later in Settings.";
        v.servers={{"Tower","Yours · On this network"},{"Cabin","Shared by Sam · Away from home"},
                   {"Garage NAS","Yours · Last seen 3 days ago"},
                   {"Add a server by address","",true},{"Sign in with a different account","",true}};
        overlay::pleazyngPlexServers(list,fonts,v,0,true);
    }else if(number==8){
        v.clock="8:37 PM";v.code="482913";v.service="Jellyfin 10.10";v.server="tower.local:8096";
        v.quick=v.password=true;
        overlay::pleazyngQuickConnect(list,fonts,v);
    }else{
        v.plex=true;
        if(number==2){
            v.seconds=872;v.code="K7QM";
            uint8_t work[qrcodegen_BUFFER_LEN_FOR_VERSION(10)],bits[sizeof work];
            assert(qrcodegen_encodeText("https://plex.tv/link/?pin=K7QM",work,bits,qrcodegen_Ecc_LOW,
                qrcodegen_VERSION_MIN,10,qrcodegen_Mask_AUTO,false));
            auto qr=std::make_shared<plztv::LinkView::Qr>();
            qr->size=qrcodegen_getSize(bits);
            for(int y=0;y<qr->size;y++)for(int x=0;x<qr->size;){
                if(!qrcodegen_getModule(bits,x,y)){++x;continue;}
                int first=x;
                while(x<qr->size && qrcodegen_getModule(bits,x,y))++x;
                qr->runs.push_back({first,y,x-first});
            }
            v.qr=qr;
        }else if(number==3){
            v.clock="8:46 PM";v.mode=plztv::LinkView::Mode::Expired;v.newCode=true;
        }else{
            assert(number==4);v.mode=plztv::LinkView::Mode::Failed;v.newCode=true;
            v.notice="Cannot connect to plex.tv. Check network access.";v.seconds=8;
        }
        overlay::pleazyngPlexLink(list,fonts,v,0,true);
    }
    list.image(logo,{76.8f,43.2f,36.8f,36.8f},kFullUv,Color::rgb(0xffffff));
}
