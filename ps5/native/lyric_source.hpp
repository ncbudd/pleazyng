// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Included after the native Hub. Resolve the authenticated source on each
// request. A closed sheet or a changed profile cannot receive an old reply.
#include "lyrics.hpp"

namespace plz {
struct LyricSource {
    using Sheet=plztv::Lyrics;
    using View=plztv::LyricView;
    static int time(cJSON* row,const char* name,bool ticks=false){
        auto value=prop(row,name);
        if(cJSON_IsString(value)){
            auto text=str(row,name);
            if(text.empty() || text.size()>12 || text.find_first_not_of("0123456789")!=string::npos)return -1;
            auto stamp=std::strtoll(text.c_str(),nullptr,10)/(ticks?10000:1);
            return stamp<=Sheet::maxTime?int(stamp):-1;
        }
        if(!cJSON_IsNumber(value))return -1;
        auto ms=value->valuedouble/(ticks?10000:1);
        return ms>=0 && ms<=Sheet::maxTime?int(ms):-1;
    }
    static string text(cJSON* item){
        if(cJSON_IsString(item))return item->valuestring;
        return prop(item,"text")?str(item,"text"):str(item,"Text");
    }
    static void parseJson(Sheet& sheet,const string& data,bool plex){
        auto root=CompanionProtocol::parse(data);
        cJSON *lines=prop(plex?prop(root.get(),"MediaContainer"):root.get(),"Lyrics"),*line;
        if(!plex){
            cJSON_ArrayForEach(line,lines)sheet.add(time(line,"Start",true),str(line,"Text"));
        }else{
            cJSON *group;
            cJSON_ArrayForEach(group,lines){
                cJSON_ArrayForEach(line,prop(group,"Line")){
                    int start=time(line,"startOffset");
                    string label;std::vector<Sheet::Span> words;
                    cJSON *span;
                    cJSON_ArrayForEach(span,prop(line,"Span")){
                        int when=time(span,"startOffset");
                        label+=text(span);
                        if(start<0)start=when;
                        if(when>=0)words.push_back({when,label.size()});
                    }
                    sheet.add(start,label.empty()?text(line):label,std::move(words));
                }
                if(!sheet.lines.empty())break;
            }
        }
        sheet.finish();
    }
    static void parsePlex(Sheet& sheet,const string& data){
        auto raw=Sheet::trimmed(data);
        if(raw.empty()){sheet.finish();return;}
        if(raw.front()=='{'){parseJson(sheet,raw,true);return;}
        if(raw.front()!='<'){sheet.parseText(raw);return;}
        auto doc=xml(raw);
        if(doc)visit(xmlDocGetRootElement(doc.get()),[&](xmlNode* node){
            if(!tag(node,"Lyrics"))return true;
            if(!sheet.lines.empty())return false;
            for(auto line=node->children;line;line=line->next){
                if(!tag(line,"Line"))continue;
                int start=Sheet::number(attr(line,"startOffset"));
                string label;std::vector<Sheet::Span> words;
                auto wordsFor=[](xmlNode* n){
                    auto s=attr(n,"text");
                    return s.empty()?takeXml(xmlNodeGetContent(n)):s;
                };
                for(auto span=line->children;span;span=span->next){
                    if(!tag(span,"Span"))continue;
                    int when=Sheet::number(attr(span,"startOffset"));
                    label+=wordsFor(span);
                    if(start<0)start=when;
                    if(when>=0)words.push_back({when,label.size()});
                }
                sheet.add(start,label.empty()?wordsFor(line):label,std::move(words));
            }
            return false;
        });
        sheet.finish();
    }
    static string plexStream(const string& data,const string& expected){
        auto doc=CompanionProtocol::parse(data);
        cJSON *track,*media,*part,*stream;
        string fallback;
        cJSON_ArrayForEach(track,prop(prop(doc.get(),"MediaContainer"),"Metadata")){
            if(str(track,"ratingKey")!=expected)continue;
            cJSON_ArrayForEach(media,prop(track,"Media")){
                cJSON_ArrayForEach(part,prop(media,"Part")){
                    cJSON_ArrayForEach(stream,prop(part,"Stream")){
                        if(time(stream,"streamType")!=4)continue;
                        // Never follow a server-provided URL with the account header.
                        auto key=str(stream,"key");
                        if(key.rfind("/library/streams/",0)!=0 || !Hub::decimalId(key.substr(17)))continue;
                        if(privateLower(str(stream,"format"))=="lrc" || privateLower(str(stream,"codec"))=="lrc")return key;
                        if(fallback.empty())fallback=key;
                    }
                }
            }
        }
        return fallback;
    }
    static void timing(const View& sheet,const string& owner,const string& scope){
        if(scope.empty() || !pleazyng_profile_credentials_is_active(owner.c_str()))return;
        string key="lyric-"+scope.substr(0,48);
        char stored[16]{};
        if(pleazyng_profile_credentials_read(key.c_str(),nullptr,nullptr,stored,sizeof stored)>0){
            char *end=nullptr;auto value=std::strtol(stored,&end,10);
            if(!*end && value>=-30000 && value<=30000)sheet->offset=int(value);
        }
        sheet->store=[key,owner](int value){
            if(!pleazyng_profile_credentials_is_active(owner.c_str()))return false;
            if(!value)return pleazyng_profile_credentials_remove(key.c_str())==0;
            auto text=std::to_string(value);
            return pleazyng_profile_credentials_write(key.c_str(),text.data(),text.size())==0;
        };
    }
    struct Request {
        std::weak_ptr<Sheet> sheet;
        string owner,provider,id,scope,stream;
        bool resolve(string& base,string& auth){
            if(!pleazyng_profile_credentials_is_active(owner.c_str()))return false;
            bool plex=provider=="plex";
            string user;
            if(!Hub::albumAuth(plex?"plex:"+Hub::plexScope(id):provider,base,auth,user) ||
               base.rfind("https://",0)!=0 || base.find_first_of("?#")!=string::npos)return false;
            if(base.back()=='/')base.pop_back();
            string identity=Hub::serviceScope(provider+"\n"+id+"\n"+base+"\n"+(plex?auth:user));
            if(scope.empty())scope=identity;
            return !scope.empty() && scope==identity;
        }
        string item()const{return id.substr(id.rfind(':')+1);}
        bool send(){
            string base,auth;
            if(!resolve(base,auth))return false;
            string url=base+(provider=="jellyfin"?"/Audio/"+item()+"/Lyrics":
                stream.empty()?"/library/metadata/"+item()+"?checkFiles=1&includeStreams=1":stream+"?format=xml");
            const char *headers[]={"X-Pleazyng-Private: 1",auth.c_str(),
                stream.empty()?"Accept: application/json":"Accept: application/xml"};
            auto req=std::make_unique<Request>(*this);
            if(evo_net_request_async("GET",url.c_str(),nullptr,headers,3,
               [](int ok,int code,const char* body,size_t size,void* ptr){
                    std::unique_ptr<Request> r(static_cast<Request*>(ptr));
                    auto view=r->sheet.lock();
                    if(!view)return;
                    string base,auth;
                    if(!ok || code!=200 || !body || !size || size>Sheet::limit || !r->resolve(base,auth)){
                        view->finish();return;
                    }
                    string data(body,size);
                    if(r->provider=="jellyfin")parseJson(*view,data,false);
                    else if(!r->stream.empty())parsePlex(*view,data);
                    else{
                        r->stream=plexStream(data,r->item());
                        if(r->stream.empty() || !r->send())view->finish();
                    }
               },req.get()))return false;
            req.release();return true;
        }
    };
    static View open(Hub& hub,const string& provider,const string& id){
        auto sheet=std::make_shared<Sheet>();
        string owner=hub.profileStore.activeId();
        if(provider.empty() && hub.musicPath(id,true)){
            timing(sheet,owner,Hub::serviceScope(id));
            const auto stem=id.substr(0,id.rfind('.'));
            for(auto ext:{".lrc",".LRC",".txt"}){
                auto path=stem+ext;
                struct stat st{};
                if(lstat(path.c_str(),&st) || !S_ISREG(st.st_mode))continue;
                sheet->parseText(readSmall(path,Sheet::limit));
                if(!sheet->lines.empty())return sheet;
            }
        }
        // Emby can interpret the Jellyfin suffix as a request to transcode.
        if(((provider=="plex" && id.rfind("track:@",0)==0) ||
            (provider=="jellyfin" && id.rfind("a:",0)==0)) && Hub::offlineId(provider,id)){
            Request req{sheet,owner,provider,id,{},{}};
            if(req.send()){timing(sheet,owner,req.scope);return sheet;}
        }
        sheet->finish();return sheet;
    }
};
} // namespace plz
