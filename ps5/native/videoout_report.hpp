// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "videoout_mode.h"
#include "dv_hdmi.hpp"
#include "cJSON.h"
#include <string>

namespace plzdv {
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
inline void writeLink(cJSON *root,const plz_link_report& r,uint64_t observed,unsigned referenceVic){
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
            number("bt2020Pq",(s.capabilities&0x80)!=0);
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
    if(observed && r.probe.token==observed && r.probe.marker){
        cJSON_AddStringToObject(link,"compatibilityMarker",std::to_string(r.probe.marker).c_str());
        sample("beforeFlip",r.probe.before);
        sample("afterFlip",r.probe.after);
        bool match=referenceVic && referenceVic==plz_output_vic(&r.active) &&
                   plz_same_timing(&r.probe.before,&r.probe.after) &&
                   plz_same_timing(&r.probe.after,&r.active);
        cJSON_AddNumberToObject(link,"referenceTimingMatches",match);
    }
    cJSON_AddNumberToObject(link,"dolbyVsifSubmitted",false);
}
}
