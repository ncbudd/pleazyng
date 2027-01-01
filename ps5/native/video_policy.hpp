// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <algorithm>
#include <arpa/inet.h>
#include <string>

namespace plz {
struct VideoPreset {
    int kbps,width,height,quality;
    const char* label;
};
// Display order from lib/models/transcode_quality_preset.dart. Persist the
// bitrate rather than a row index so inserting a preset won't change a limit.
inline constexpr std::array<VideoPreset,11> videoPresets={{
    {0,0,0,0,"Original"},
    {20000,1920,1080,100,"1080p 20 Mbps"},{12000,1920,1080,90,"1080p 12 Mbps"},
    {10000,1920,1080,75,"1080p 10 Mbps"},{8000,1920,1080,60,"1080p 8 Mbps"},
    {4000,1280,720,100,"720p 4 Mbps"},{3000,1280,720,75,"720p 3 Mbps"},
    {2000,1280,720,60,"720p 2 Mbps"},{1500,720,480,60,"480p 1.5 Mbps"},
    {720,576,320,40,"320p 720 kbps"},{320,420,240,30,"240p 320 kbps"}
}};
inline const VideoPreset* videoPreset(int kbps){
    for(const auto& p:videoPresets)if(p.kbps==kbps)return &p;
    return nullptr;
}
struct VideoPolicy {
    int home=0,away=-1;
    bool last=false;
    bool valid()const{return videoPreset(home) && (away==-1 || videoPreset(away));}
    const VideoPreset& limit(bool remote)const{
        const auto* p=videoPreset(remote && away>=0?away:home);
        return p?*p:videoPresets.front();
    }
};
namespace video {
using std::string;
inline bool localEndpoint(const string& base){
    auto at=base.find("://");
    if(at==string::npos)return false;
    at+=3;
    auto end=base.find_first_of("/?#",at);
    auto host=base.substr(at,end-at);
    if(host.empty() || host.find('@')!=string::npos)return false;
    if(host[0]=='['){
        auto close=host.find(']');
        if(close==string::npos)return false;
        in6_addr ip{};
        if(inet_pton(AF_INET6,host.substr(1,close-1).c_str(),&ip)!=1)return false;
        return IN6_IS_ADDR_LOOPBACK(&ip) || IN6_IS_ADDR_LINKLOCAL(&ip) || (ip.s6_addr[0]&0xfe)==0xfc;
    }
    host=host.substr(0,host.find(':'));
    if(host.empty())return false;
    for(char& c:host)if(c>='A' && c<='Z')c+='a'-'A';
    if(host.back()=='.')host.pop_back();
    auto suffix=[&](const string& s){return host.size()>s.size() && !host.compare(host.size()-s.size(),s.size(),s);};
    if(suffix(".plex.direct")){
        host=host.substr(0,host.find('.'));
        std::replace(host.begin(),host.end(),'-','.');
    }
    in_addr ip{};
    if(inet_pton(AF_INET,host.c_str(),&ip)==1){
        uint32_t addr=ntohl(ip.s_addr);
        return (addr>>24)==10 || (addr>>24)==127 || (addr>>20)==0xac1 ||
               (addr>>16)==0xc0a8 || (addr>>16)==0xa9fe;
    }
    return !host.empty() && (host.find('.')==string::npos || suffix(".local") ||
                            suffix(".home.arpa") || suffix(".home") || suffix(".lan"));
}
}
}
