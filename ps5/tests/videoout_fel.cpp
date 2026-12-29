// SPDX-License-Identifier: GPL-3.0-or-later
// Link with ps5_fel_smoke.c or ps5_p8_smoke.c. The demuxer and composition
// are real. Only the display, port replies and flip interrupts are modeled.
#include "pleazyng/dv_output.hpp"
#include "edid.hpp"
#include <cassert>
#include <cstdio>
#include <cstdlib>

extern "C" void wire_open();
extern "C" void wire_close();
extern "C" void wire_analyzer(uint64_t,int64_t,const uint8_t*,int,uint32_t*);
extern "C" void wire_compatibility(uint64_t,int64_t,const uint8_t*,int);

static auto edid=fixture::standard();
static auto display=plzdv::parseEdid(edid.data(),edid.size());
static bool burst,continuous,timed,direct,rehearsal;
static unsigned pictures,total;
static std::FILE *checks,*rows;

extern "C" void begin_test(unsigned expected){
    total=expected;
    if(continuous)return; // Timed cycles must keep one uninterrupted session.
    wire_open();
    continuous=std::getenv("PS5_BRIDGE_VIDEO")!=nullptr;
    timed=std::getenv("PS5_BRIDGE_TIMED")!=nullptr;
    burst=std::getenv("PS5_ANALYZER_SEQUENCE")!=nullptr;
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
        assert(rehearsal?plzdv::armRehearsal(display,mode,direct):
               direct?plzdv::armDirect(display,mode):plzdv::armBridge(display,mode));
        return;
    }
    assert(burst?plzdv::armAnalyzerSequence(display,mode):plzdv::armWire(display,mode));
}

extern "C" int retire_profile(uint64_t token,int64_t pts,int index,unsigned profile){
    using namespace plzdv;
    if(continuous){
        if(!token || index!=int(pictures%24))return 0;
        std::vector<uint32_t> capture;
        if(!timed && !rehearsal)capture.resize(3840*2160);
        wire_analyzer(token,pts,edid.data(),rehearsal?9:0,capture.empty()?nullptr:capture.data());
        auto report=bridgeReport();
        ++pictures;
        if(report.onboard || report.signalAccepted || report.rehearsal!=rehearsal ||
           report.directRequested!=direct || report.directOffered!=direct || report.directRc ||
           report.directFrames!=(direct?pictures-1:0))return 0;
        if(rehearsal && (!report.modelEnabled || !report.modelRevealed))return 0;
        if(rehearsal && pictures==2880){
            if(report.state!=BridgeState::Complete || !report.modelRestored)return 0;
        }else if(!report.active())return 0;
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
            if(rehearsal && (!end.modelRestored || end.controller.sent!=5 || end.controller.replies!=5 ||
                             end.controller.error!=icc::Failure::None || end.controller.polled!=1))return 0;
            wire_close();
            std::printf("%u continuous Profile %u frames, %u direct, %u long intervals, max %llu us, %s\n",
                        pictures,profile,report.directFrames,report.overBudget,(unsigned long long)report.longestGapUs,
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

extern "C" int retire_picture(uint64_t token,int64_t pts,int index){
    return retire_profile(token,pts,index,7);
}
