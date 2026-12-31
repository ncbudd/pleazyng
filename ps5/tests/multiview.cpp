// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/multiview.hpp"
#include <cassert>
// A temporarily full upload ring still visits the pane. Keep the pending
// picture until a surface retires, then catch up on the original clock.
static void recoverUploads(const char* clip){
    using namespace std::chrono;
    plz::Mosaic movie;
    assert(movie.open({clip},{},false,{},true));
    auto start=steady_clock::now(),release=start;
    bool stalled=false,ended=false;
    unsigned previous=0;
    while(!ended){
        assert(steady_clock::now()-start<seconds(8));
        movie.visitChecked([&](int,const uint32_t* p,int,int,int,int,int,int,bool,bool,unsigned version,bool done){
            if(!p)return false;
            if(!stalled && version>=5){
                stalled=true;release=steady_clock::now()+milliseconds(1020);
            }
            if(steady_clock::now()<release)return false;
            assert(!previous || version==previous || version==previous+1);
            previous=version;ended=done;
            return true;
        });
        std::this_thread::sleep_for(milliseconds(3));
    }
    auto s=movie.stats(0);
    assert(stalled && s.decoded==48 && s.submitted==s.decoded && s.longestGap>=980);
    assert(!s.uhdSubmitted && !s.sourceBreaks && !plz::Mosaic::overlap(movie.gridStats()));
    movie.close();
}
// One blocked pane must not stop the other three clocks or consume
// their pending pictures. All four decoders use independently reordered input.
static void recoverGrid(const char* clip,unsigned frames=48){
    using namespace std::chrono;
    plz::Mosaic grid;
    assert(grid.open({clip,clip,clip,clip}));
    auto start=steady_clock::now(),release=start;
    std::array<unsigned,4> last{};
    bool stalled=false,independent=false;
    unsigned finished=0;
    while(finished!=15){
        assert(steady_clock::now()-start<seconds(15));
        grid.visitChecked([&](int i,const uint32_t* p,int,int,int,int,int,int,bool,bool,unsigned version,bool done){
            if(!p)return false;
            if(i==0 && !stalled && version>=5){
                stalled=true;release=steady_clock::now()+milliseconds(450);
            }
            if(steady_clock::now()<release){
                if(i==0)return false;
                if(version>last[0]+3)independent=true;
            }
            assert(!last[i] || version==last[i] || version==last[i]+1);
            last[i]=version;
            if(done)finished|=1u<<i;
            return true;
        });
        std::this_thread::sleep_for(milliseconds(3));
    }
    assert(stalled && independent);
    // All four decoders ended on the same picture. A fullscreen redraw
    // must not leak into cached tiles, even with odd display dimensions.
    for(auto size:{std::pair{640,360},std::pair{641,361}}){
        const auto [w,h]=size;
        auto pixels=grid.compose(w,h);
        assert(pixels);
        std::vector<uint32_t> original(pixels,pixels+w*h);
        grid.fullscreen=true;
        assert(grid.compose(w,h));
        grid.fullscreen=false;
        pixels=grid.compose(w,h);
        assert(pixels && std::equal(original.begin(),original.end(),pixels));
        assert(std::equal(original.begin(),original.end(),grid.compose(w,h)));
    }
    for(auto& pane:grid.gridStats()){
        assert(pane.decoded==frames && pane.submitted==frames && !pane.sourceBreaks);
        if(frames==144)assert(pane.uhdSubmitted==frames && pane.cadence.windows && pane.cadence.min_milli_fps);
    }
    grid.close();
}
int main(int argc, char** argv){
    if(argc==2){recoverGrid(argv[1],144);return 0;}
    assert(argc==5);
    std::array<plz::Mosaic::Stats,4> panes{};
    for(int i=0;i<4;i++){
        panes[i].submitted=44640;panes[i].firstUpload=10000+i*1000;panes[i].span=1859917;
    }
    assert(plz::Mosaic::overlap(panes)==1856917);
    panes[3].firstUpload=2000000;
    assert(!plz::Mosaic::overlap(panes));
    panes[3].firstUpload=10000;panes[3].submitted=2;
    assert(!plz::Mosaic::overlap(panes));
    recoverUploads(argv[4]);
    recoverGrid(argv[4]);
    {
        plz::PreviewAudio audio;
        const int16_t left[]={30000,-30000,1000,-1000},right[]={24000,-24000,-1000,1000};
        int16_t output[4]{};
        audio.select(0,2,50,25);
        auto a=audio.token(0),b=audio.token(2);
        assert(a && b && a!=b && !audio.token(1) && !audio.token(-1));
        audio.put(a,left,4);audio.put(b,right,4);
        assert(audio.take(output,4) && output[0]==21000 && output[1]==-21000 && output[2]==250 && output[3]==-250);
        audio.put(a,left,4);audio.put(b,right,4);audio.gains(100,100);
        assert(audio.take(output,4) && output[0]==32767 && output[1]==-32768 && output[2]==0);
        audio.select(2,0);audio.put(a,left,4);audio.put(b,right,4);
        assert(!audio.take(output,4));
        audio.put(audio.token(0),left,4);
        assert(audio.take(output,4) && output[0]==left[0]);
        audio.select(-1);assert(!audio.token(0) && !audio.token(2));
    }
    plz::Mosaic grid;
    assert(!grid.open({argv[1]}));
    assert(grid.open({argv[1],argv[2]}));
    assert(!grid.open({argv[1],argv[2]}));
    for(int i=0;i<200 && (!grid.ready(0)||!grid.ready(1));i++)
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(grid.ready(0) && grid.ready(1));
    // 4,800 frames at 48 kHz span 100 ms. Count positive crossings
    // to distinguish the two inputs after stereo conversion and switching.
    auto tone=[](int expected){
        int16_t samples[9600]{};
        bool received=false;
        for(int i=0;i<200 && !received;++i){
            received=plz::previewAudio.take(samples,9600);
            if(!received)std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        assert(received);
        int crossings=0;
        for(int i=2;i<9600;i+=2)if(samples[i-2]<=0 && samples[i]>0)++crossings;
        assert(std::abs(crossings-expected)<6);
    };
    tone(44);
    auto old=plz::previewAudio.token(0);
    grid.move(-1);
    assert(old && !plz::previewAudio.token(0));
    int16_t stale[512]{};
    plz::previewAudio.put(old,stale,512);
    tone(88);
    assert(grid.focus==1);
    auto sample=[](plz::Mosaic& panes,int x,int y){
        uint32_t result=0;
        assert(panes.visit([&](int,const uint32_t* data,int w,int h,int l,int t,int fw,int fh,auto...){
            if(data && x>=l && y>=t && x<l+fw && y<t+fh)result=data[w*(h/2)+w/2];
        }));
        return result;
    };
    auto red=sample(grid,480,540),blue=sample(grid,1440,540);
    assert((red&255)>220 && ((red>>16)&255)<32);
    assert((blue&255)<32 && ((blue>>16)&255)>220);
    auto checkGrid=[&](int w,int h){
        auto image=grid.compose(w,h);
        assert(image && (image[w*(h/2)+w/4]&255)>220 && ((image[w*(h/2)+3*w/4]>>16)&255)>220);
        assert(image[w*(h/4)]==(grid.focus==0?0xfffaf7f5u:0xff262321u));
        assert(image[w*(h/4)+w/2]==(grid.focus==1?0xfffaf7f5u:0xff262321u));
    };
    checkGrid(640,360);checkGrid(640,360);
    // Fullscreen can cover both cached tiles. Switching the owner and
    // returning to the grid must restore both pictures and the backdrop.
    grid.fullscreen=true;
    for(int i:{1,0,1}){
        grid.focus=i;
        auto image=grid.compose(640,360);
        assert(image && ((image[180*640+320]>>(i*16))&255)>220);
    }
    grid.fullscreen=false;
    checkGrid(640,360);
    assert(grid.compose(640,360)[20*640+320]==0xff0b0807u);
    grid.lockAudio();grid.move(1);
    checkGrid(640,360);checkGrid(1280,720);
    assert(grid.focus==0 && grid.audible==1 && plz::previewAudio.token(1));
    tone(88);
    grid.cycle();assert(grid.floating);
    assert((sample(grid,720,540)&255)>220 && ((sample(grid,1600,840)>>16)&255)>220);
    grid.shift();assert(((sample(grid,270,840)>>16)&255)>220);
    grid.mute();assert(!plz::previewAudio.token(1));
    grid.mute();grid.lockAudio();assert(plz::previewAudio.token(0));
    grid.restore(1,0,true,false,1,{90,60,100,100},{1,0,2,3});
    assert(grid.mixed==1 && grid.audible==0 && grid.gain[1]==60 && grid.order[0]==1);
    assert(plz::previewAudio.token(0) && plz::previewAudio.token(1));
    grid.restore(1,0,true,false,3,{120,-70,0,0},{-1,5,2,3});
    assert(grid.mixed==-1 && grid.gain[0]==100 && !grid.gain[1] && grid.order[0]==1);
    grid.close();
    assert(!grid.active && !grid.visit([](auto...){}));
    assert(!plz::previewAudio.take(stale,512));
    plz::Mosaic hybrid;
    assert(hybrid.open({argv[1]}, {}, true));
    std::vector<uint32_t> tile(3840*2160);
    for(size_t i=0;i<tile.size();++i)tile[i]=0xff000000u|i;
    hybrid.gameFrame(tile.data(),3840,2160);
    assert(hybrid.focus==1 && hybrid.ready(1));
    for(int layout=0;layout<2;layout++){
        assert(hybrid.visit([&](int i,const uint32_t* px,int w,int h,int,int,int width,int height,auto...){
            if(i!=1)return;
            assert(px && w==3840 && h==2160 && width==(layout?1920:960) && height==(layout?1080:540));
            assert(std::equal(tile.begin(),tile.end(),px));
        }));
        if(layout){
            auto output=hybrid.compose(3840,2160);
            assert(output && output[1080*3840+1920]==tile[1080*3840+1920]);
            assert(output[1080*3840+1921]==tile[1080*3840+1921]);
        }
        hybrid.cycle();
    }
    // Repeated visits to a static fullscreen frame must not acknowledge
    // more uploads. An aspect change needs fresh black bars on both axes.
    hybrid.fullscreen=true;
    auto full=hybrid.compose(3840,2160);
    assert(full && full[3840*540+960]==tile[3840*540+960]);
    auto submitted=hybrid.stats(1).submitted;
    assert(hybrid.compose(3840,2160)==full && hybrid.stats(1).submitted==submitted);
    std::vector<uint32_t> patch(320*180,0xffbc5621u);
    hybrid.gameFrame(patch.data(),160,180);
    auto narrow=hybrid.compose(321,180);
    for(int column:{3,79,240,317})assert(narrow[90*321+column]==0xff000000u);
    assert(narrow[90*321+80]==patch[0] && narrow[90*321+239]==patch[0]);
    hybrid.gameFrame(patch.data(),320,90);
    auto wide=hybrid.compose(320,181);
    for(int row:{3,44,135,177})assert(wide[row*320+160]==0xff000000u);
    assert(wide[45*320+160]==patch[0] && wide[134*320+160]==patch[0]);
    hybrid.fullscreen=false;
    hybrid.move(-1);assert(hybrid.focus==0);tone(44);
    hybrid.close();
    plz::Mosaic audio;
    assert(audio.open({argv[3],argv[2]}));
    tone(66);assert(audio.ready(0));
    audio.move(1);tone(88);audio.close();
    plz::Mosaic reader;
    assert(reader.open({argv[4]}, {}, false, {}, true));
    for(int i=0;i<200 && !reader.ready(0);i++)
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(reader.ready(0));
    unsigned changes=0,last=0;
    const auto start=std::chrono::steady_clock::now();
    while(std::chrono::steady_clock::now()-start<std::chrono::milliseconds(1100)){
        auto pixel=sample(reader,960,540);
        if(last!=pixel){++changes;last=pixel;}
        std::this_thread::sleep_for(std::chrono::milliseconds(4));
    }
    assert(changes>=18); // a 24 Hz picture should advance faster than the old 12 Hz cap
    // The final, red picture is reordered by the decoder. It must arrive
    // before the feed signals EOF, even without a following packet.
    bool ended=false;
    for(int i=0;i<300 && !ended;i++){
        reader.visit([&](int,const uint32_t *data,int w,int h,int,int,int,int,bool,bool,unsigned,bool done){
            if(!done)return;
            assert(data && w==160 && h==90);
            auto pixel=data[w*(h/2)+w/2];
            assert((pixel&255)>220 && ((pixel>>16)&255)<32);
            ended=true;
        });
        if(!ended)std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    assert(ended && reader.position(0)>1.9 && reader.position(0)<2);
    auto measured=reader.stats(0);
    assert(measured.width==160 && measured.height==90 && measured.decoded==48);
    assert(measured.submitted>=18 && measured.submitted<=measured.decoded);
    reader.close();
    assert(reader.stats(0).submitted==measured.submitted && !reader.stats(1).decoded);
    assert(reader.position(0)<0);
    plz::Mosaic resumed;
    assert(!resumed.open({argv[4]}, {}, false, {}, true,{.9,1}));
    assert(resumed.open({argv[4],argv[3],argv[1],argv[2]}, {}, false, {}, false,{.9,1.25,-1,9999}));
    for(int i=0;i<200 && (!resumed.ready(0) || !resumed.ready(1) || !resumed.ready(2) || !resumed.ready(3));i++)
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(resumed.position(0)>=.85 && resumed.position(0)<1.75);
    assert(resumed.position(1)>=1.24 && resumed.position(1)<2.1);
    assert(resumed.ready(2) && resumed.position(2)<0);
    assert(resumed.position(3)>=0 && resumed.position(3)<.9);
    resumed.close();
}
