// SPDX-License-Identifier: GPL-3.0-or-later
// Link with tools/dv-engine/ps5_fel_smoke.c. The demuxer and composition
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
static bool burst,continuous,timed;
static unsigned pictures;
static std::FILE *checks;

extern "C" void begin_test(){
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
    if(continuous){assert(plzdv::armBridge(display,mode));return;}
    assert(burst?plzdv::armAnalyzerSequence(display,mode):plzdv::armWire(display,mode));
}

extern "C" int retire_picture(uint64_t token,int64_t pts,int index){
    using namespace plzdv;
    if(continuous){
        if(!token || index!=int(pictures%24))return 0;
        std::vector<uint32_t> capture;
        if(!timed)capture.resize(3840*2160);
        wire_analyzer(token,pts,edid.data(),0,timed?nullptr:capture.data());
        auto report=bridgeReport();
        if(!report.active() || report.shown!=++pictures || report.pts!=pts || report.profile!=7 ||
           report.skipped || report.held || pleazyng_dv_observed())return 0;
        if(checks){
            uint32_t expected;
            if(std::fread(&expected,sizeof(expected),1,checks)!=1 ||
               expected!=rgbCrc(capture.data(),capture.size()))return 0;
        }
        if(!timed && index==23){
            if(checks)std::fclose(checks);
            stopBridge();
            wire_close();
            std::puts("All 24 continuous FEL flips retired in order");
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
           sample.pts!=pts || sample.profile!=7 || sample.rasterCrc!=rgbCrc(capture.data(),capture.size()) ||
           pleazyng_dv_observed())return 0;
        if(checks && std::fwrite(&sample.rasterCrc,sizeof(sample.rasterCrc),1,checks)!=1)return 0;
        if(index!=23)return run.active();
        if(checks)std::fclose(checks);
        wire_close();
        return run.state==SequenceState::Complete;
    }
    if(!index){
        if(!token || wireReport().state!=WireState::Ready)return 0;
        std::vector<uint32_t> capture(3840*2160);
        wire_analyzer(token,pts,edid.data(),0,capture.data());
        auto ref=probeReference(display);
        if(!ref || ref->pts!=pts || ref->rgbCrc!=rgbCrc(capture.data(),capture.size()))return 0;
        std::printf("Reordered FEL analyzer picture %d at %lld us, RGB CRC %08x\n",
                    index,(long long)pts,ref->rgbCrc);
    }else{
        if(token)return 0;
        wire_compatibility(0,pts,edid.data(),0);
    }
    if(index==23)wire_close();
    return wireReport().state==WireState::Retired && !pleazyng_dv_observed();
}
