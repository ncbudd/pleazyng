// SPDX-License-Identifier: GPL-3.0-or-later
// Fixed test source independent of movie playback. External mode only
// supplies RGB, rehearsal never replaces visible pixels, and onboard mode
// requires the same exclusive controller lease as the player.
#pragma once
namespace plzdv {
struct BarSource {
    Buffer first{nullptr,std::free},steady{nullptr,std::free};
    std::optional<FlavaRehearsal> model;
    std::optional<RehearsalController> simulator;
    std::optional<icc::Hardware> hardware;
    // Destroy output before either controller, including on allocation failure.
    std::optional<OnboardOutput> output;
    Sink sink;
    plz_output_sample mode{};
    uint64_t pending=0,last=0;
    WireClock::time_point deadline;
};
static BarReport barResult;
static std::unique_ptr<BarSource> bars;

// Match the neutral test used by the Linux player's HDMI diagnostic. Prepare
// both surfaces privately. Only a retired first flip can select the steady one.
static bool buildBars(BarSource& test,const plz_tile_row *map,BarReport& result){
    constexpr int w=3840,h=2160;
    constexpr size_t pixels=size_t(w)*h;
    const size_t words=plz_tiled_words(w,h);
    std::vector<uint16_t> yuv(pixels*3/2,2048);
    for(int x=0;x<w;x++)yuv[x]=256+(256*(x/(w/8))*3504+2047)/4095;
    for(int y=1;y<h;y++)std::copy_n(yuv.data(),w,yuv.data()+y*w);
    StandardDvMetadata m{};
    m.opponent_to_rgb_q13={9574,0,13802,9574,-1540,-5348,9574,17610,0};
    m.rgb_to_lms_q14={7222,8771,390,2654,12430,1300,0,422,15962};
    m.source_max_pq=3079;m.source_diagonal=42;
    m.level1={0,1792,896};
    Transport tx;
    for(int index=0;index<2;index++){
        if(tx.prepare(m,yuv.data(),yuv.size(),w,h,index)!=PLZ_DV_PACKED || !verify(tx))return false;
        auto frame=tx.scanout(test.sink,result.vic,test.output.has_value());
        if(!frame)return false;
        auto& dest=index?test.steady:test.first;
        dest.reset(static_cast<uint32_t*>(std::calloc(words,sizeof(uint32_t))));
        if(!dest || !plz_tile_carrier(map,frame->raster.get(),w,h,dest.get(),words) ||
           !plz_verify_tiles(map,frame->raster.get(),w,h,dest.get(),words))return false;
        result.crc[index]=rgbCrc(frame->raster.get(),pixels);
        // This local packer models the two frames only. The live counter is
        // advanced separately on the exact VideoOut completion marker.
        if(!tx.complete(frame->ticket,true))return false;
    }
    return true;
}
bool startBars(const Sink& sink,const plz_output_sample& mode,BarRoute route){
    std::lock_guard<std::mutex> guard(probeLock);
    auto map=tileMap.load();
    unsigned vic=plz_output_vic(&mode);
    if(!map || bars || bridge || sequence || wire.waiting() || wire.state==WireState::Submitted ||
       report.load()==PLZ_DV_ARMED || report.load()==PLZ_DV_PROCESSING ||
       !videoOutUhd(vic) || !bridgeEligible(sink,mode,route!=BarRoute::External))return false;
    try{
        auto candidate=std::make_unique<BarSource>();
        candidate->sink=sink;candidate->mode=mode;
        BarReport result{};
        result.vic=vic;
        result.route=route;
        result.legacy=sink.legacy();
        if(route==BarRoute::Onboard){
            auto *driver=icc::platform.load();
            const uint64_t generation=driver?driver->available(sink,mode):0;
            if(!generation)return false;
            candidate->output.emplace(candidate->hardware.emplace(*driver,generation));
        }else if(route==BarRoute::Rehearsal){
            candidate->output.emplace(candidate->simulator.emplace(candidate->model.emplace()));
        }else if(route!=BarRoute::External)return false;
        if(!buildBars(*candidate,map,result))return false;
        candidate->deadline=WireClock::now()+std::chrono::seconds(route==BarRoute::Rehearsal?3:30);
        bars=std::move(candidate);
        barResult=result;
        barResult.state=BarState::Running;
        barsRunning.store(true);
        return true;
    }catch(const std::bad_alloc&){return false;}
}
static void finishBars(BarState state){
    if(bars->output){
        const bool ok=bars->output->stop();
        barResult.controller=bars->hardware?bars->hardware->stats:bars->simulator->stats;
        barResult.restored=ok && barResult.revealed && (!bars->model || bars->model->restored);
        if(!ok || (barResult.revealed && !barResult.restored))state=BarState::Recovery;
    }
    bars.reset();
    barResult.state=state;
    barsRunning.store(false);
}
void cancelBars(){
    std::lock_guard<std::mutex> guard(probeLock);
    if(bars)finishBars(BarState::Cancelled);
}
BarReport barReport(){
    std::lock_guard<std::mutex> guard(probeLock);
    return barResult;
}
static bool barLink(const plz_output_sample *mode,int (*readEdid)(uint8_t*)){
    uint8_t raw[PLZ_VIDEOOUT_EDID_BYTES]={};
    if(!mode || !plz_same_timing(&bars->mode,mode) || !readEdid || readEdid(raw)!=PLZ_EDID_READ)return false;
    try{return parseVideoOutEdid(raw,sizeof(raw)).edid==bars->sink.edid;}
    catch(const std::bad_alloc&){return false;}
}
}
extern "C" int pleazyng_dv_bars_active(){return plzdv::barsRunning.load();}
extern "C" int pleazyng_dv_bars_copy(uint64_t marker,const plz_output_sample *mode,int width,int height,
    size_t bytes,int (*readEdid)(uint8_t*),void (*copy)(const uint32_t*,size_t)){
    using namespace plzdv;
    std::lock_guard<std::mutex> guard(probeLock);
    if(!bars)return 0;
    if(WireClock::now()>=bars->deadline){
        finishBars(barResult.retired>=2?BarState::Ended:BarState::Interrupted);
        return 0;
    }
    if(!marker || marker<=bars->last || bars->pending || !copy || width!=3840 || height!=2160 ||
       bytes!=plz_tiled_words(width,height)*sizeof(uint32_t) || !barLink(mode,readEdid)){
        finishBars(BarState::Interrupted);
        return 0;
    }
    // Claim only after the first live pre-flip checks. The controller
    // stays muted through submission and until that exact flip retires.
    if(bars->output){
        bool ready=false;
        try{ready=bars->output->prepare(bars->sink,barResult.vic);}
        catch(const std::bad_alloc&){}
        if(!ready){finishBars(BarState::Refused);return 0;}
    }
    if(!bars->model)copy((barResult.retired?bars->steady:bars->first).get(),bytes);
    bars->pending=marker;
    return 1;
}
extern "C" void pleazyng_dv_bars_retire(uint64_t marker,const plz_output_sample *after,int (*readEdid)(uint8_t*)){
    using namespace plzdv;
    std::lock_guard<std::mutex> guard(probeLock);
    if(!bars)return;
    if(!marker || marker!=bars->pending || !barLink(after,readEdid)){
        finishBars(BarState::Interrupted);
        return;
    }
    if(bars->output){
        if(!bars->output->retire()){finishBars(BarState::Refused);return;}
        barResult.revealed=true;
        barResult.controller=bars->hardware?bars->hardware->stats:bars->simulator->stats;
    }
    bars->pending=0;bars->last=marker;
    bars->first.reset();
    ++barResult.retired;
}
