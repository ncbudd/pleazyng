// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "cast_relay.hpp"
#include <array>
#include <map>

namespace plz {
// Only the media server can populate the table. The receiver sees short
// indices, never the upstream origin, tokens, manifest queries or session.
struct CastHls {
    using Text=std::string;
    using Clock=CastRelay::Clock;
    using Fetch=std::function<bool(const Text&,CastRelay::Reply)>;
    struct Resource { Text url;bool playlist; };
    struct Pending {
        CastRelay socket;
        size_t index=0;
        bool waiting=false;
        std::shared_ptr<CastRelay::Block> result;
        void clear(){socket.clear();result.reset();waiting=false;}
    };
    CastRelay server;
    std::array<Pending,4> requests;
    std::vector<Resource> files;
    std::map<Text,size_t> lookup;
    Text scope,origin;
    Fetch fetch;
    size_t stored=0;
    void clear(){
        server.clear();for(auto& p:requests)p.clear();
        files.clear();lookup.clear();scope.clear();origin.clear();fetch={};stored=0;
    }
    bool open(const Text& local,const Text& device,const Text& root,const Text& allowed,Fetch read){
        clear();
        auto slash=allowed.find('/',8);
        if(!read || slash==Text::npos || allowed.rfind("https://",0) || allowed.back()!='/' ||
           root.rfind(allowed,0)!=0 || !server.bindLan(local,device))return false;
        scope=allowed;origin=scope.substr(0,slash);fetch=std::move(read);
        files.push_back({root,true});lookup.emplace(root,0);return true;
    }
    Text rewrite(size_t index,const Text& raw){
        if(index>=files.size() || raw.size()>4u<<20 || raw.rfind("#EXTM3U",0) || raw.find('\0')!=Text::npos)return {};
        auto base=files[index].url.substr(0,files[index].url.find('?'));
        base.resize(base.rfind('/')+1);
        Text result;
        for(size_t start=0;start<raw.size();){
            auto e=raw.find('\n',start);
            auto line=raw.substr(start,e-start);start=e==Text::npos?raw.size():e+1;
            if(!line.empty() && line.back()=='\r')line.pop_back();
            if(line.empty())continue;
            if(line.size()>8192 || line.find('\r')!=Text::npos)return {};
            if(line.front()=='#'){
                // Accept only muxed MPEG-TS playlists. Reject keys, remote
                // renditions, maps and unknown URI-bearing extensions.
                if(line.find("URI=")!=Text::npos || line.find("://")!=Text::npos ||
                   line.rfind("#EXT-X-KEY",0)==0 || line.rfind("#EXT-X-BYTERANGE",0)==0)return {};
                if(line.rfind("#EXT",0))continue;
                result+=line+"\n";continue;
            }
            if(line.rfind("//",0)==0 || line.find_first_of(" \t#\\")!=Text::npos)return {};
            auto absolute=line.front()=='/'?origin+line:line.rfind("https://",0)==0?line:base+line;
            auto path=absolute.substr(0,absolute.find('?'));
            if(path.rfind(scope,0)!=0 || path.find("..")!=Text::npos ||
               path.substr(scope.size()).find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_/.:")!=Text::npos ||
               absolute.size()>=4096)return {};
            auto dot=path.rfind('.');
            if(dot==Text::npos)return {};
            auto ext=path.substr(dot);
            if(ext!=".m3u8" && ext!=".ts")return {};
            auto it=lookup.find(absolute);
            if(it==lookup.end()){
                if(files.size()>=32768 || (stored+=absolute.size())>12u<<20)return {};
                it=lookup.emplace(absolute,files.size()).first;
                files.push_back({absolute,ext==".m3u8"});
            }
            if(it->second==index)return {};
            result+=server.url+"/"+std::to_string(it->second)+ext+"\n";
        }
        return result;
    }
    bool resolve(Pending& p){
        auto& c=p.socket;
        auto e=c.input.find("\r\n");
        if(e==Text::npos)return false;
        auto line=c.input.substr(0,e);
        auto space=line.find(' ');
        if(space==Text::npos || line.size()<space+11 || line.substr(line.size()-9)!=" HTTP/1.1")return false;
        auto verb=line.substr(0,space);
        if(verb!="GET" && verb!="OPTIONS" && verb!="HEAD")return false;
        c.path=line.substr(space+1,line.size()-space-10);
        p.index=0;
        if(c.path!=server.path){
            if(c.path.rfind(server.path+"/",0))return false;
            auto field=c.path.substr(server.path.size()+1);
            auto dot=field.find('.');
            int64_t v;
            if(dot==Text::npos || !CastRelay::number(field.substr(0,dot),v) || size_t(v)>=files.size() ||
               field.substr(dot)!=(files[size_t(v)].playlist?".m3u8":".ts"))return false;
            p.index=size_t(v);
        }
        c.mime=files[p.index].playlist?"application/vnd.apple.mpegurl":"video/mp2t";
        if(verb=="OPTIONS"){c.size=1;return c.headers();}
        p.waiting=true;c.timeout=Clock::now()+std::chrono::seconds(32);
        p.result=std::make_shared<CastRelay::Block>();
        return fetch(files[p.index].url,[weak=std::weak_ptr<CastRelay::Block>(p.result)](Text value){
            if(auto b=weak.lock()){b->bytes=std::move(value);b->ready=true;}
        });
    }
    bool advance(Pending& p){
        auto& c=p.socket;
        if(Clock::now()>=c.timeout)return false;
        if(!p.waiting && !c.end){
            char buf[4096];auto n=recv(c.client,buf,sizeof buf,0);
            if(n<0)return errno==EAGAIN || errno==EINTR || errno==EWOULDBLOCK;
            if(n==0 || c.input.size()+n>8192)return false;
            c.input.append(buf,size_t(n));
            if(c.input.find("\r\n\r\n")==Text::npos)return true;
            if(!resolve(p))return false;
        }
        if(p.waiting){
            if(!p.result->ready)return true;
            auto& data=p.result->bytes;
            if(files[p.index].playlist)data=rewrite(p.index,data);
            if(data.empty() || data.size()>16u<<20)return false;
            c.size=int64_t(data.size());
            if(!c.headers())return false;
            c.read=[&p](int64_t first,int64_t last,CastRelay::Reply done){
                done(p.result->bytes.substr(size_t(first),size_t(last-first+1)));return true;
            };
            p.waiting=false;
        }
        c.serve();return c.client>=0;
    }
    void pump(){
        if(server.listener<0)return;
        for(auto& p:requests){
            auto& c=p.socket;
            if(c.client<0){
                sockaddr_in peer{};socklen_t len=sizeof peer;
                int fd=accept(server.listener,reinterpret_cast<sockaddr*>(&peer),&len);
                if(fd<0)continue;
                if(peer.sin_addr.s_addr!=server.receiver || !CastRelay::nonblock(fd)){CastRelay::drop(fd);continue;}
                c.client=fd;c.timeout=Clock::now()+std::chrono::seconds(8);
            }
            if(!advance(p))p.clear();
        }
    }
};
}
