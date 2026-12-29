// SPDX-License-Identifier: GPL-3.0-or-later
// Model an ideal RGB8 HDMI transmitter downstream of the actual prepared
// renderer. Packet insertion here is software only, outside libSceVideoOut.
#include "pleazyng/dv_output.hpp"
#include "pleazyng/videoout_report.hpp"
#include "edid.hpp"
#include <cassert>
#include <fstream>
#include <iostream>

extern "C" void wire_open();
extern "C" plz_probe_link wire_sample();
extern "C" int wire_flip(const uint32_t*,uint32_t*,int64_t,unsigned,int);
extern "C" void wire_close();

using namespace plzdv;

static void packet(std::ostream& out,const Island& words,bool first){
    out<<"[";
    bool comma=false;
    for(auto clock:encodeTerc4(words,first)){
        if(comma)out<<",";
        out<<"["<<clock[0]<<","<<clock[1]<<","<<clock[2]<<"]";
        comma=true;
    }
    out<<"]";
}

static void check_report(plz_link_report r){
    assert(outputTiming(r.active)=="3840 x 2160  /  59.940 Hz  /  VIC 97");
    r.requested=1;r.requestedRefresh=13;r.flips=32;
    r.settled=r.active;
    assert(std::string(rateStatus(r))=="Different rate");
    r.probe={r.active,r.active,37,UINT64_C(9007199254740993)};
    for(int attempt=0;attempt<3;attempt++){
        if(attempt==1)r.probe.before.mode.depth++;
        cJSON *root=cJSON_CreateObject();
        writeLink(root,r,attempt==2?38:37,97);
        auto get=[](cJSON *o,const char *k){return cJSON_GetObjectItemCaseSensitive(o,k);};
        auto link=get(root,"videoOutLink");
        assert(link && !get(link,"dolbyVsifSubmitted")->valueint);
        auto marker=get(link,"compatibilityMarker");
        if(attempt==2)assert(!marker && !get(link,"afterFlip"));
        else{
            assert(marker && std::string(marker->valuestring)=="9007199254740993");
            assert(get(link,"referenceTimingMatches")->valueint==(attempt==0));
        }
        cJSON_Delete(root);
    }
}

int main(){
    wire_open();
    auto report=pleazyng_videoout_link();
    check_report(report);
    unsigned vic=plz_output_vic(&report.active);
    auto edid=fixture::standard();
    auto sink=parseEdid(edid.data(),edid.size());
    constexpr int w=3840,h=2160;
    constexpr size_t pixels=w*h,words=pixels*3/2;
    std::shared_ptr<uint16_t> yuv(new uint16_t[words],std::default_delete<uint16_t[]>());
    std::vector<uint32_t> readback(pixels);
    for(size_t i=0;i<words;i++)yuv.get()[i]=(i*47+i/659+23)%4096;
    StandardDvMetadata m;
    m.opponent_to_rgb_q13={9574,0,13802,9574,-1540,-5348,9574,17610,0};
    m.rgb_to_lms_q14={7222,8771,390,2654,12430,1300,0,422,15962};
    m.source_min_pq=16;m.source_max_pq=3079;m.source_diagonal=42;
    m.level1={50,2999,1200};
    m.level2={{3079,2010,2012,2120,2000,2022,UINT16_MAX},{2099,2030,2020,2080,2040,1980,5}};
    Stream stream;
    auto id=stream.epoch();
    std::ofstream trace("virtual.jsonl"),prefixes("virtual.rgb",std::ios::binary);
    std::array<char,15360*3> prefix{};
    std::optional<Scanout> frame;
    for(int tick=0;tick<60;tick++){
        const int index=tick*2/5;
        if(!frame || frame->pts!=index){
            m.level1[2]=1200+index/3;
            yuv.get()[pixels-1]=index;
            auto acquire=[&]{
                assert(stream.enqueue(id,m,yuv,words,w,h,index));
                frame=stream.acquire(id,index,sink,vic);
                assert(frame && frame->infoframes.intact() && frame->infoframes.avi[7]==vic);
            };
            acquire();
            auto send=[&](unsigned timing,bool reject){
                return wire_flip(frame->raster.get(),readback.data(),index,timing,reject);
            };
            if(index==6){
                assert(!send(93,false)); // same dimensions, wrong refresh
                assert(!send(vic,true)); // rejected flip must not advance metadata
                assert(stream.complete(frame->ticket,false));
                acquire();
            }
            assert(send(vic,false));
            for(size_t i=0;i<pixels;i++)
                assert(readback[i]==(frame->raster.get()[i]|0xff000000u));
            for(size_t i=0;i<prefix.size();i++)
                prefix[i]=char(readback[i/3]>>(16-8*(i%3)));
            assert(stream.complete(frame->ticket,true));
        }
        prefixes.write(prefix.data(),prefix.size());
        trace<<"{\"ns\":"<<tick*1001000000LL/60<<",\"picture\":"<<index
             <<",\"width\":3840,\"height\":2160,\"bits\":8,\"drm\":null,\"aviTerc4\":";
        packet(trace,frame->aviIsland,true);
        trace<<",\"vsifTerc4\":";
        packet(trace,frame->vendorIsland,false);
        if(!tick){
            auto crc=rgbCrc(readback.data(),pixels);
            auto *probe=cJSON_CreateObject(),*packets=cJSON_CreateArray();
            cJSON_AddItemToObject(probe,"dvLiveInfoFrames",packets);
            appendSignal(packets,frame->infoframes);
            cJSON_AddNumberToObject(probe,"simulated",1);
            cJSON_AddNumberToObject(probe,"dvEdidLiveRead",2);
            cJSON_AddNumberToObject(probe,"dvEdidLive",int(sink.status));
            cJSON_AddNumberToObject(probe,"dvCarrierState",PLZ_DV_PACKED);
            cJSON_AddNumberToObject(probe,"dvTiledVerified",1);
            cJSON_AddNumberToObject(probe,"dvCarrierWidth",w);
            cJSON_AddNumberToObject(probe,"dvCarrierHeight",h);
            cJSON_AddNumberToObject(probe,"dvCarrierPackets",frame->packets);
            cJSON_AddNumberToObject(probe,"dvReferenceVic",vic);
            cJSON_AddNumberToObject(probe,"dvReferenceRgbCrc32",rgbCrc(frame->raster.get(),pixels));
            cJSON_AddStringToObject(probe,"dvReferencePts","0");
            auto link=pleazyng_videoout_link();
            link.probe=wire_sample();
            writeLink(probe,link,link.probe.token,vic);
            auto *json=cJSON_PrintUnformatted(probe);
            assert(json);
            std::ofstream("virtual-probe.json")<<json;
            std::free(json);
            cJSON_Delete(probe);
            trace<<",\"reference\":true,\"pts\":0,\"rgbCrc32\":"<<crc;
        }
        trace<<"}\n";
    }
    prefixes.close();trace.close();
    assert(prefixes && trace);
    assert(pleazyng_flip_stats().retired==24);
    wire_close();
    std::cout<<"Virtual HDMI: all 24 UHD rasters matched through both tiled VideoOut buffers\n";
}
