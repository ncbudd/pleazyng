// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "subtitle_review.hpp"
#include "evo_net.h"
extern "C" {
#include <libavutil/base64.h>
}

namespace plztv {
// PlayerScreen outlives the library screen's request generation. Keep just
// the result alive until evo_net_poll delivers it on the main thread.
struct SubtitleUpload {
    using Text=std::string;
    using Receipt=std::shared_ptr<SubtitleReview::Receipt>;
    Text base,auth,media,scope;
    bool plex=false;
    template<class H> bool resolve(const Text& provider,const Text& id,const Text& owner){
        *this={};
        plex=provider=="plex";
        if(owner.empty() || !H::offlineId(provider,id) ||
           id.rfind(plex?"video:@":"i:",0)!=0)return false;
        Text user;
        if(!H::albumAuth(plex?"plex:"+H::plexScope(id):provider,base,auth,user) ||
           base.find_first_of("?#")!=Text::npos || base.size()>1024)return false;
        if(base.back()=='/')base.pop_back();
        media=id.substr(id.rfind(':')+1);
        scope=H::serviceScope(owner+"\n"+provider+"\n"+id+"\n"+base+"\n"+(plex?auth:user));
        return !scope.empty();
    }
    bool send(const Text& expected,const Text& raw,const Text& language,bool forced,bool hearing,
              const Receipt& receipt)const{
        if(!receipt || expected.empty() || expected!=scope ||
           language.size()!=3 || language.find_first_not_of("abcdefghijklmnopqrstuvwxyz")!=Text::npos ||
           raw.empty() || raw.size()>(8u<<20) || raw.find('\0')!=Text::npos)return false;
        Text url,encoded;
        const char *type;
        if(plex){
            type="Content-Type: application/octet-stream";
            url=base+"/library/metadata/"+media+"/subtitles?title=Pleazyng."+language+
                ".srt&format=srt&language="+language+"&forced="+(forced?"1":"0")+
                "&hearingImpaired="+(hearing?"1":"0");
        }else{
            type="Content-Type: application/json";
            url=base+"/Videos/"+media+"/Subtitles";
            Text data(AV_BASE64_SIZE(raw.size()),'\0');
            if(!av_base64_encode(data.data(),int(data.size()),
                reinterpret_cast<const uint8_t*>(raw.data()),int(raw.size())))return false;
            data.resize(data.size()-1);
            encoded="{\"Language\":\""+language+"\",\"Format\":\"srt\",\"IsForced\":"+
                    (forced?"true":"false")+",\"IsHearingImpaired\":"+(hearing?"true":"false")+
                    ",\"Data\":\""+data+"\"}";
        }
        const char* headers[]={"X-Pleazyng-Private: 1",auth.c_str(),type};
        auto context=std::make_unique<Receipt>(receipt);
        int status=evo_net_request_async("POST",url.c_str(),plex?raw.c_str():encoded.c_str(),headers,3,
            [](int ok,int code,const char*,size_t,void* ptr){
                std::unique_ptr<Receipt> done(static_cast<Receipt*>(ptr));
                (*done)->message=ok && code>=200 && code<300?"Version attached to server":
                    code==401 || code==403?"Server refused this upload. Local copy kept.":
                    code>=400?"Upload failed ("+std::to_string(code)+"). Local copy kept.":
                    "Upload unconfirmed. Check server before retrying.";
            },context.get());
        if(status!=0)return false;
        context.release();
        return true;
    }
};
}
