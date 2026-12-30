// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "videoout_mode.h"
#include "dv_hdmi.hpp"
#include "dv_sequence.hpp"
#include "cJSON.h"
#include <string>

namespace plzdv {
inline void writeSequence(cJSON *root,const SequenceReport& report){
    if(report.state==SequenceState::Idle)return;
    auto *obj=cJSON_CreateObject();
    if(!obj)return;
    if(!cJSON_AddItemToObject(root,"dvSequence",obj)){cJSON_Delete(obj);return;}
    cJSON_AddStringToObject(obj,"status",sequenceName(report.state));
    cJSON_AddStringToObject(obj,"sink",report.virtualSink?"virtual":"live-edid");
    cJSON_AddItemToObject(obj,"simulation",cJSON_CreateBool(!report.analyzer));
    cJSON_AddItemToObject(obj,"dolbyVsifSubmitted",cJSON_CreateFalse());
    cJSON_AddNumberToObject(obj,"vic",report.vic);
    cJSON_AddNumberToObject(obj,"stableTiming",report.stableTiming);
    if(!report.vic)return;
    HdmiFrames info{uint8_t(report.vic)};
    VendorImages images(info);
    auto hex=[&](const char *key,const auto& bytes){
        constexpr char digits[]="0123456789abcdef";
        std::string text;
        for(uint8_t b:bytes){text+=digits[b>>4];text+=digits[b&15];}
        cJSON_AddStringToObject(obj,key,text.c_str());
    };
    hex("avi",info.avi);hex("flava3Bank",images.flava3);hex("verdeCandidate",images.verde);
    hex("gsp3",images.gsp3);hex("gsp6",images.gsp6);
    // Complete unsubmitted service requests, including group lengths.
    // Never treat these as samples read back from the transmitter.
    for(auto chip:{Converter::Flava3,Converter::Verde}){
        for(bool enable:{true,false}){
            auto cmd=HdmiCommand::make(chip,report.vic,enable);
            if(!cmd)continue;
            std::string key=chip==Converter::Flava3?"modelFlava3":"modelVerde";
            key+=enable?"Start":"Stop";
            hex(key.c_str(),std::vector<uint8_t>(cmd->bytes(),cmd->bytes()+cmd->size()));
        }
    }
    auto *samples=cJSON_CreateArray();
    if(!samples)return;
    if(!cJSON_AddItemToObject(obj,"samples",samples)){cJSON_Delete(samples);return;}
    for(unsigned i=0;i<report.count;++i){
        auto *entry=cJSON_CreateObject();
        if(!entry)return;
        cJSON_AddItemToArray(samples,entry);
        const auto& frame=report.samples[i];
        cJSON_AddStringToObject(entry,"pts",std::to_string(frame.pts).c_str());
        cJSON_AddStringToObject(entry,report.analyzer?"carrierMarker":"compatibilityMarker",std::to_string(frame.marker).c_str());
        if(report.analyzer)cJSON_AddNumberToObject(entry,"rasterRgbCrc32",frame.rasterCrc);
        cJSON_AddNumberToObject(entry,"profile",frame.profile);
        cJSON_AddNumberToObject(entry,"metadataId",frame.metadataId);
        cJSON_AddNumberToObject(entry,"packets",frame.packets);
        cJSON_AddNumberToObject(entry,"prefixRgbCrc32",frame.prefixCrc);
    }
}
inline void appendSignal(cJSON *packets,const HdmiFrames& bytes){
    auto *entry=cJSON_CreateObject();
    if(!entry)return;
    cJSON_AddItemToArray(packets,entry);
    cJSON_AddNumberToObject(entry,"vic",bytes.avi[7]);
    auto append=[&](const char *name,const auto& values){
        auto *out=cJSON_CreateArray();
        if(!out)return;
        cJSON_AddItemToObject(entry,name,out);
        for(auto value:values)cJSON_AddItemToArray(out,cJSON_CreateNumber(value));
    };
    auto symbols=[&](const char *name,const Terc4& clocks){
        auto *out=cJSON_CreateArray();
        if(!out)return;
        cJSON_AddItemToObject(entry,name,out);
        for(auto clock:clocks){
            auto *triple=cJSON_CreateArray();
            if(!triple)return;
            cJSON_AddItemToArray(out,triple);
            for(auto channel:clock)cJSON_AddItemToArray(triple,cJSON_CreateNumber(channel));
        }
    };
    append("vendor",bytes.vendor);append("avi",bytes.avi);
    auto avi=encodeIsland(bytes.avi),vendor=encodeIsland(bytes.vendor);
    append("vendorIsland",vendor);append("aviIsland",avi);
    symbols("aviTerc4",encodeTerc4(avi,true));
    symbols("vendorTerc4",encodeTerc4(vendor,false));
}
inline std::string outputTiming(const plz_output_sample& s){
    if(s.modeRc)return "Main HDMI mode unavailable";
    auto mhz=plz_refresh_millihz(s.mode.refresh);
    std::string timing=std::to_string(s.width)+" x "+std::to_string(s.height);
    if(s.portRc)timing="Port unavailable";
    if(mhz)timing+="  /  "+std::to_string(mhz/1000)+"."+std::to_string(1000+mhz%1000).substr(1)+" Hz";
    else timing+="  /  Unknown refresh";
    if(auto vic=plz_output_vic(&s))timing+="  /  VIC "+std::to_string(vic);
    else timing+="  /  No matching carrier timing";
    return timing;
}
inline const char *rateStatus(const plz_link_report& r){
    if(!r.requested)return "No request";
    if(r.configureRc)return "Refused";
    if(!r.flips)return "Awaiting flip";
    if(!r.requestedRefresh)return "Default requested";
    auto& s=r.settled;
    if(s.modeRc || s.portRc || !plz_refresh_millihz(s.mode.refresh) ||
       s.mode.refresh!=s.portRefresh)return "Unconfirmed";
    if(s.mode.refresh==r.requestedRefresh)return "Matched";
    return r.flips<32?"Settling":"Different rate";
}
inline void writeLink(cJSON *root,const plz_link_report& r,uint64_t observed,unsigned referenceVic,WireReport wire={}){
    auto *link=cJSON_CreateObject();
    if(!link)return;
    cJSON_AddItemToObject(root,"videoOutLink",link);
    auto sample=[&](const char *name,const plz_output_sample& s){
        auto *o=cJSON_CreateObject();
        if(!o)return;
        cJSON_AddItemToObject(link,name,o);
        auto number=[&](const char *key,double n){cJSON_AddNumberToObject(o,key,n);};
        auto exact=[&](const char *key,uint64_t n){cJSON_AddStringToObject(o,key,std::to_string(n).c_str());};
        number("modeRc",s.modeRc);number("capsRc",s.capsRc);
        number("outputRc",s.outputRc);number("portRc",s.portRc);
        if(!s.modeRc){
            number("encoding",s.mode.encoding);number("range",s.mode.range);
            number("colorimetry",s.mode.colorimetry);number("depth",s.mode.depth);
            exact("refresh",s.mode.refresh);exact("resolution",s.mode.resolution);
            number("refreshMilliHz",plz_refresh_millihz(s.mode.refresh));
        }
        if(!s.capsRc){
            exact("capabilities",s.capabilities);
            number("bt2020Pq",(s.capabilities&PLZ_VO_CAPABILITY_BT2020_PQ)!=0);
        }
        if(!s.outputRc){
            exact("flags",s.flags);exact("outputRefresh",s.outputRefresh);
            number("dynamicRange",s.dynamicRange);
        }
        if(!s.portRc){
            exact("portRefresh",s.portRefresh);
            number("width",s.width);number("height",s.height);
        }
        number("vic",plz_output_vic(&s));
    };
    sample("active",r.active);
    if(r.requested){
        cJSON_AddNumberToObject(link,"configureRc",r.configureRc);
        cJSON_AddNumberToObject(link,"requestedRefresh",r.requestedRefresh);
        cJSON_AddNumberToObject(link,"flips",r.flips);
        cJSON_AddStringToObject(link,"rateStatus",rateStatus(r));
        if(r.flips)sample("postConfigure",r.settled);
    }
    if(wire.state!=WireState::Idle)
        cJSON_AddStringToObject(link,"analyzerStatus",wireName(wire.state));
    bool carrier=wire.state==WireState::Retired && wire.token && wire.token==r.probe.token &&
                 wire.marker && wire.marker==r.probe.marker;
    if(carrier || (observed && r.probe.token==observed && r.probe.marker)){
        cJSON_AddStringToObject(link,carrier?"carrierMarker":"compatibilityMarker",std::to_string(r.probe.marker).c_str());
        sample("beforeFlip",r.probe.before);
        sample("afterFlip",r.probe.after);
        bool match=referenceVic && referenceVic==plz_output_vic(&r.probe.before) &&
                   plz_same_timing(&r.probe.before,&r.probe.after) &&
                   (carrier || plz_same_timing(&r.probe.after,&r.active));
        cJSON_AddNumberToObject(link,"referenceTimingMatches",match);
    }
    cJSON_AddNumberToObject(link,"dolbyVsifSubmitted",false);
}
}
