// SPDX-License-Identifier: GPL-3.0-or-later
// Link with ps5_fel_smoke.c or ps5_p8_smoke.c. The demuxer and composition
// are real. Only the display, port replies and flip interrupts are modeled.
#include "pleazyng/dv_output.hpp"
#include "edid.hpp"
#include "icc_loopback.hpp"
#ifdef PLZ_QUERY_REFERENCE
#include "icc_query_peer.hpp"
#endif
#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <condition_variable>
#include <thread>
extern "C" {
#include <libavutil/mathematics.h>
}

extern "C" void wire_open();
extern "C" void wire_close();
extern "C" void wire_analyzer(uint64_t,int64_t,const uint8_t*,int,uint32_t*);
extern "C" void wire_compatibility(uint64_t,int64_t,const uint8_t*,int);

static auto edid=fixture::standard();
static auto display=plzdv::parseEdid(edid.data(),edid.size());
static bool burst,continuous,timed,direct,rehearsal,paced;
static unsigned pictures,total;
static bool onboard,lateOffer,managed;
#ifdef PLZ_QUERY_REFERENCE
static plzdv::FlavaRehearsal queryPeer;
extern "C" void wire_owner_offer(const uint8_t *);
static bool claimed,handback;
static int inspectDriver(void*,int32_t handle,plz_dv_snapshot *snapshot){
    assert(handle==42);
    if(handback)return -1;
    snapshot->generation=2;
    snapshot->properties=PLZ_OWNER_REQUIRED;
    snapshot->vic=97;
    snapshot->edid_bytes=display.edid.size();
    std::copy(display.edid.begin(),display.edid.end(),snapshot->edid);
    return 0;
}
static int claimDriver(void*,uint64_t generation){
    assert(!claimed && generation==2);
    fixture::connectQuery(queryPeer,display,97);
    claimed=true;
    return 0;
}
static int driverQuery(void*,uint64_t generation,uint8_t *tx,uint8_t *rx,unsigned budget){
    assert(claimed && !handback && generation==2 && budget==100);
    return test_query(tx,rx,0);
}
static void restoreDriver(void*,uint64_t generation,int clean){
    assert(claimed && !handback && generation==2 && clean && !pleazyng_dv_allow_modeset());
    queryPeer.restore(1,clean);
    assert(!queryPeer.enabled && queryPeer.revealed && queryPeer.restored);
    handback=true;
}
#endif
static std::chrono::steady_clock::time_point startup,completion;
#ifdef __linux__
static std::optional<fixture::Loopback> peripheral;
static pid_t receiver;
#endif
static std::FILE *checks,*rows;

extern "C" int begin_test(unsigned expected){
    if(continuous){assert(total==expected);return paced;} // Timed cycles must keep one uninterrupted session.
    total=expected;
    wire_open();
    continuous=std::getenv("PS5_BRIDGE_VIDEO")!=nullptr;
    timed=std::getenv("PS5_BRIDGE_TIMED")!=nullptr;
    burst=std::getenv("PS5_ANALYZER_SEQUENCE")!=nullptr;
    paced=std::getenv("PS5_BRIDGE_PACED")!=nullptr;
    assert(!paced || (continuous && timed && expected>=3));
    lateOffer=std::getenv("PS5_LATE_OFFER")!=nullptr;
    if(paced)startup=std::chrono::steady_clock::now();
    auto mode=pleazyng_videoout_link().active;
    if(auto path=std::getenv("PS5_COMPARE_RASTERS")){
        assert(burst!=continuous && !timed);
        checks=std::fopen(path,burst?"wb":"rb");
        assert(checks);
    }
    if(continuous){
        direct=std::getenv("PS5_DIRECT_VIDEO")!=nullptr;
        rehearsal=std::getenv("PS5_REHEARSE_VIDEO")!=nullptr;
        assert(!rehearsal || !checks);
        if(!timed)if(auto output=std::getenv("PS5_BRIDGE_ROWS")){
            rows=std::fopen(output,"wb");
            assert(rows);
        }
#ifdef PLZ_QUERY_REFERENCE
        if(std::getenv("PS5_TEST_QUERY")){
            using namespace plzdv;
            assert(direct && !rehearsal && !std::getenv("PS5_TEST_ICC"));
            plz_dv_owner driver{PLZ_OWNER_ABI,sizeof(plz_dv_owner),nullptr,inspectDriver,
                                claimDriver,driverQuery,restoreDriver};
            if(std::getenv("PS5_TEST_HDMI14")){
                edid=fixture::legacy();
                // For byte-identical comparisons vary the VSIF alone. A
                // DM2/3 sink would correctly omit CM4 levels from the RGB.
                edid[144]|=8;
                fixture::fix(edid);
                display=parseEdid(edid.data(),edid.size());
                assert(display.legacy() && display.dmVersion==4);
            }
            assert(pleazyng_dv_bind_videoout(&driver));
            wire_owner_offer(edid.data());
            assert(pleazyng_dv_auto_ready() && !claimed);
            assert(!pleazyng_dv_bridge_active());
            onboard=managed=true;
            return paced;
        }
#endif
        if(std::getenv("PS5_TEST_ICC")){
#ifdef __linux__
            using namespace plzdv;
            assert(direct && !rehearsal);
            auto& hw=peripheral.emplace();
            assert(icc::install(hw.port));
            // Publish a live mode, but never arm the transmitter here.
            // The tested foreground decoder must select it itself.
            assert(hw.port.publish({2,Converter::Flava3,97,8,true,true,true,true},display,&mode));
            assert(!pleazyng_dv_bridge_active());
            receiver=hw.start(timed?900:90);
            onboard=true;
            return paced;
#else
            std::abort();
#endif
        }
        assert(rehearsal?plzdv::armRehearsal(display,mode,direct):
               direct?plzdv::armDirect(display,mode):plzdv::armBridge(display,mode));
        return paced;
    }
    assert(burst?plzdv::armAnalyzerSequence(display,mode):plzdv::armWire(display,mode));
    return 0;
}

static int displayPicture(uint64_t token,int64_t pts,int index,unsigned sourceProfile){
    const bool fel=sourceProfile==0;
    const unsigned profile=fel?7u:sourceProfile;
    using namespace plzdv;
    if(continuous){
        if(!token || index!=int(pictures%24))return 0;
        std::vector<uint32_t> capture;
        if(!timed && !rehearsal)capture.resize(3840*2160);
        wire_analyzer(token,pts,edid.data(),rehearsal?9:0,capture.empty()?nullptr:capture.data());
        if(paced)completion=std::chrono::steady_clock::now();
        auto report=bridgeReport();
        ++pictures;
        // A render tick after the first decode can register the pool
        // while the remaining pictures are still being prepared.
        const unsigned staged=paced?(lateOffer?unsigned(PLZ_DV_BASE_READY):0u):1u;
        if(report.controller.managed!=managed || report.legacy!=display.legacy() ||
           report.dmVersion!=display.dmVersion)return 0;
        if(onboard && (report.controller.sent!=3 || report.controller.replies!=3 ||
                       report.controller.error!=icc::Failure::None))return 0;
        if(report.automatic!=onboard || report.onboard!=onboard || report.signalAccepted!=onboard || report.rehearsal!=rehearsal ||
           report.directRequested!=direct || report.directOffered!=direct || report.directRc ||
           report.directFrames!=(direct && pictures>staged?pictures-staged:0))return 0;
        if(rehearsal && (!report.modelEnabled || !report.modelRevealed))return 0;
        if(rehearsal && pictures==2880){
            if(report.state!=BridgeState::Complete || !report.modelRestored)return 0;
        }else if(!report.active())return 0;
        if(report.felShown!=(fel?pictures:0u))return 0;
        if(report.shown!=pictures || report.pts!=pts || report.profile!=profile ||
           report.skipped || report.held || pleazyng_dv_observed())return 0;
        if(checks){
            uint32_t expected;
            if(std::fread(&expected,sizeof(expected),1,checks)!=1 ||
               expected!=rgbCrc(capture.data(),capture.size()))return 0;
        }
        if(rows){
            unsigned char rgb[3840*3];
            for(int y:{0,1,2,3,1080}){
                for(int x=0;x<3840;x++){
                    uint32_t pixel=capture[y*3840+x];
                    for(int c=0;c<3;c++)rgb[3*x+c]=pixel>>(16-8*c);
                }
                if(std::fwrite(rgb,1,sizeof(rgb),rows)!=sizeof(rgb))return 0;
            }
        }
        if(pictures==total){
            if(rows && std::fclose(rows))return 0;
            if(checks && (std::fgetc(checks)!=EOF || std::ferror(checks) || std::fclose(checks)))return 0;
            stopBridge();
            auto end=bridgeReport();
#ifdef __linux__
            if(onboard && !managed)peripheral->expectHandback(receiver,end.controller);
#endif
#ifdef PLZ_QUERY_REFERENCE
            if(managed && (!handback || end.controller.driverCalls!=5 || end.controller.driverResult ||
                           end.controller.sent!=5 || end.controller.replies!=5 ||
                           end.controller.lastId!=2 || end.controller.error!=icc::Failure::None))return 0;
#endif
            if(rehearsal && (!end.modelRestored || end.controller.sent!=5 || end.controller.replies!=5 ||
                             end.controller.error!=icc::Failure::None || end.controller.polled!=1))return 0;
            wire_close();
            std::printf("%u continuous Profile %u frames, %u direct, %u long intervals, max %llu us, %s\n",
                        pictures,profile,report.directFrames,report.overBudget,(unsigned long long)report.longestGapUs,
                        managed?(report.legacy?"driver query with HDMI 1.4b":"driver query with Dolby OUI"):
                        onboard?"two-process ICC simulation, 5 exchanges, packed RGB":
                        rehearsal?"controller simulated, normal video":"packed RGB");
        }
        return 1;
    }
    if(burst){
        if(!token || index<0 || index>=24)return 0;
        std::vector<uint32_t> capture(3840*2160);
        wire_analyzer(token,pts,edid.data(),0,capture.data());
        auto run=sequenceReport();
        auto& sample=run.samples[index];
        if(!run.analyzer || run.stableTiming!=unsigned(index+1) || run.count!=run.stableTiming ||
           sample.pts!=pts || sample.profile!=profile || sample.rasterCrc!=rgbCrc(capture.data(),capture.size()) ||
           pleazyng_dv_observed())return 0;
        if(checks && std::fwrite(&sample.rasterCrc,sizeof(sample.rasterCrc),1,checks)!=1)return 0;
        if(index!=23)return run.active();
        if(checks && std::fclose(checks))return 0;
        wire_close();
        return run.state==SequenceState::Complete;
    }
    if(!index){
        if(!token || wireReport().state!=WireState::Ready)return 0;
        std::vector<uint32_t> capture(3840*2160);
        wire_analyzer(token,pts,edid.data(),0,capture.data());
        auto ref=probeReference(display);
        if(!ref || ref->pts!=pts || ref->rgbCrc!=rgbCrc(capture.data(),capture.size()))return 0;
        std::printf("Profile %u analyzer picture %d at %lld us, RGB CRC %08x\n",
                    profile,index,(long long)pts,ref->rgbCrc);
    }else{
        if(token)return 0;
        wire_compatibility(0,pts,edid.data(),0);
    }
    if(index==23)wire_close();
    return wireReport().state==WireState::Retired && !pleazyng_dv_observed();
}

// Only tokens cross this queue. The real bridge retains the
// decoded pictures. Keep one producer slot reserved until the display
// retires a picture, so the next decode can never silently overflow it.
class PacedDisplay {
    using Clock=std::chrono::steady_clock;
    using Us=std::chrono::microseconds;
    struct Frame {
        uint64_t token;
        int64_t pts;
        int index;
        unsigned profile;
        Clock::time_point ready;
    };
    std::array<Frame,PLZ_DV_READY> slots{};
    unsigned depth=PLZ_DV_BASE_READY;
    std::thread consumer;
    std::mutex lock;
    std::condition_variable changed;
    unsigned sent=0,shown=0,stalls=0;
    const bool variable=std::getenv("PS5_VARIABLE_LOAD")!=nullptr;
    bool stopped=false;

    void present(){
        auto origin=Clock::now();
        unsigned starved=0,missed=0;
        unsigned decodeMisses=0,wakeMisses=0,flipMisses=0;
        int64_t maxWait=0,firstFlip=0,maxWake=0,maxFlip=0;
        std::unique_lock<std::mutex> guard(lock);
        while(shown<total){
            changed.wait(guard,[&]{return stopped || sent>shown;});
            if(stopped)return;
            const Frame frame=slots[shown%depth];
            guard.unlock();
            const auto due=origin+Us(frame.pts);
            const auto deadline=origin+Us(av_rescale_q(shown+1,
                 (frame.profile==0 || frame.profile==7)?AVRational{1001,24000}:AVRational{1,24},AVRational{1,1000000}));
            if(frame.ready>due){
                ++starved;
                maxWait=std::max<int64_t>(maxWait,std::chrono::duration_cast<Us>(frame.ready-due).count());
            }
            std::this_thread::sleep_until(due);
            const auto awake=Clock::now();
            const bool ok=displayPicture(frame.token,frame.pts,frame.index,frame.profile)!=0;
            // Include registration and controller startup. Measure the last
            // completion before waiting for shutdown and reaping the peer.
            if(!shown)firstFlip=std::chrono::duration_cast<Us>(completion-startup).count();
            // Attribute each missed deadline to the first stage that crossed it.
            // Producer starvation at PTS alone may still recover before the next PTS.
            maxWake=std::max<int64_t>(maxWake,std::chrono::duration_cast<Us>(
                awake-std::max(due,frame.ready)).count());
            maxFlip=std::max<int64_t>(maxFlip,std::chrono::duration_cast<Us>(completion-awake).count());
            if(completion>deadline){
                ++missed;
                if(frame.ready>deadline)++decodeMisses;
                else if(awake>deadline)++wakeMisses;
                else ++flipMisses;
            }
            guard.lock();
            if(!ok)stopped=true;
            else ++shown;
            changed.notify_one();
            if(stopped)return;
        }
        std::printf("{\"producerStalls\":%u,\"managedQuery\":%s,\"pacedPictures\":%u,\"prerollPictures\":%u,\"notReadyAtPts\":%u,"
                    "\"producerMisses\":%u,\"wakeMisses\":%u,\"flipMisses\":%u,"
                    "\"maxWakeUs\":%lld,\"maxFlipUs\":%lld,\"maxStarvationUs\":%lld,\"missedNextPts\":%u,\"firstFlipUs\":%lld,\"hardwareVerified\":false}\n",
                    stalls,managed?"true":"false",shown,depth,starved,decodeMisses,wakeMisses,flipMisses,(long long)maxWake,
                    (long long)maxFlip,(long long)maxWait,missed,(long long)firstFlip);
    }
public:
    int submit(uint64_t token,int64_t pts,int index,unsigned profile){
        std::unique_lock<std::mutex> guard(lock);
        if(stopped || !token || sent>=total || sent-shown>=depth)return 0;
        // Delay the producer only, leaving queued pictures free to retire.
        // Exercise sub-frame and multi-frame interruptions after preroll.
        if(variable && sent && sent%24==0){
            constexpr unsigned delays[]={8000,24000,48000,72000};
            const auto delay=Us(delays[stalls++%4]);
            guard.unlock();
            std::this_thread::sleep_for(delay);
            guard.lock();
            if(stopped)return 0;
        }
        if(!sent && !lateOffer){
            pleazyng_dv_prepare_surfaces();
            if(plzdv::bridgeReport().surfaces==PLZ_DV_SURFACES && total>=PLZ_DV_READY)depth=PLZ_DV_READY;
        }
        slots[sent%depth]={token,pts,index,profile,Clock::now()};
        if(++sent==depth)consumer=std::thread(&PacedDisplay::present,this);
        changed.notify_one();
        changed.wait(guard,[&]{return stopped || (sent==total?shown==total:sent-shown<depth);});
        return !stopped;
    }
    ~PacedDisplay(){
        if(!consumer.joinable())return;
        {
            std::lock_guard<std::mutex> guard(lock);
            stopped=true;
            changed.notify_one();
        }
        consumer.join();
    }
};

extern "C" int retire_profile(uint64_t token,int64_t pts,int index,unsigned profile){
    if(!paced)return displayPicture(token,pts,index,profile);
    static PacedDisplay player;
    return player.submit(token,pts,index,profile);
}

extern "C" int retire_picture(uint64_t token,int64_t pts,int index){
    return retire_profile(token,pts,index,0);
}
