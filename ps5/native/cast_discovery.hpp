// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "cast_relay.hpp"
namespace plz {
// Send a unicast-response DNS-SD query from an ephemeral port. Use the
// responding LAN address only. Announcements are suggestions, never trust.
struct CastDiscovery {
    using Text=std::string;
    struct Device { Text ip,name;uint16_t port=8009; };
    using Clock=std::chrono::steady_clock;
    int fd=-1;
    Clock::time_point until{};
    std::vector<Device> devices;
    CastDiscovery()=default;
    CastDiscovery(const CastDiscovery&)=delete;
    CastDiscovery& operator=(const CastDiscovery&)=delete;
    ~CastDiscovery(){close();}
    void close(){CastRelay::drop(fd);}
    static bool label(const Text& s,size_t& cursor,Text& name){
        size_t p=cursor;bool jumped=false;
        name.clear();
        for(int i=0;i<48 && p<s.size();i++){
            unsigned n=static_cast<unsigned char>(s[p++]);
            if(!n){if(!jumped)cursor=p;return true;}
            if((n&192)==192){
                if(p>=s.size())return false;
                if(!jumped)cursor=p+1;
                auto to=size_t((n&63)*256+static_cast<unsigned char>(s[p]));
                if(to>=p-1)return false;
                p=to;jumped=true;
            }else{
                if(n>63 || p+n>s.size() || name.size()+n>=255)return false;
                if(!name.empty())name+='.';
                name+=s.substr(p,n);p+=n;
            }
        }
        return false;
    }
    static bool parse(const Text& s,Device& result){
        auto word=[&](size_t p){return int((uint8_t(s[p])<<8)|uint8_t(s[p+1]));};
        if(s.size()<12 || !(word(2)&0x8000) || (word(2)&15))return false;
        size_t pos=12;
        Text name,instance,friendly,owner;
        int q=word(4),count=word(6)+word(8)+word(10);
        if(q>8 || count>128)return false;
        for(int i=0;i<q;i++){
            if(!label(s,pos,name) || pos+4>s.size())return false;
            pos+=4;
        }
        const Text service="_googlecast._tcp.local";
        for(int i=0;i<count;i++){
            if(!label(s,pos,name) || pos+10>s.size())return false;
            int type=word(pos),length=word(pos+8);pos+=10;
            if(pos+length>s.size())return false;
            auto end=pos+length;
            if(type==12 && privateLower(name)==service){
                if(!label(s,pos,instance) || pos!=end)return false;
            }else if(type==33 && length>=7 && privateLower(name).find("."+service)!=Text::npos){
                owner=name;result.port=uint16_t(word(pos+4));
            }else if(type==16 && privateLower(name).find("."+service)!=Text::npos){
                while(pos<end){
                    size_t n=uint8_t(s[pos++]);if(pos+n>end)return false;
                    if(n>3 && s.compare(pos,3,"fn=")==0)friendly=s.substr(pos+3,n-3);
                    pos+=n;
                }
            }
            pos=end;
        }
        if(instance.empty())instance=owner;
        auto suffix=privateLower(instance).find("."+service);
        if(suffix==Text::npos || suffix+1+service.size()!=instance.size() || !result.port)return false;
        if(!owner.empty() && owner!=instance)return false;
        result.name=friendly.empty()?instance.substr(0,suffix):friendly;
        return CompanionProtocol::printable(result.name) && result.name.size()<=96;
    }
    bool start(){
        close();devices.clear();fd=socket(AF_INET,SOCK_DGRAM,0);
        if(fd<0 || !CastRelay::nonblock(fd)){close();return false;}
        const unsigned char query[]={0,0,0,0,0,1,0,0,0,0,0,0,11,'_','g','o','o','g','l','e','c','a','s','t',
            4,'_','t','c','p',5,'l','o','c','a','l',0,0,12,128,1};
        sockaddr_in to{};to.sin_family=AF_INET;to.sin_port=htons(5353);to.sin_addr.s_addr=inet_addr("224.0.0.251");
        if(sendto(fd,query,sizeof query,0,reinterpret_cast<sockaddr*>(&to),sizeof to)!=int(sizeof query)){
            close();return false;
        }
        until=Clock::now()+std::chrono::seconds(3);return true;
    }
    bool pump(){
        if(fd<0)return false;
        bool changed=false;
        for(int i=0;i<4 && devices.size()<24;i++){
            sockaddr_in addr{};socklen_t n=sizeof addr;char bytes[8192],ip[40]{};
            auto got=recvfrom(fd,bytes,sizeof bytes,0,reinterpret_cast<sockaddr*>(&addr),&n);
            if(got<=0)break;
            if(addr.sin_port!=htons(5353) || !inet_ntop(AF_INET,&addr.sin_addr,ip,sizeof ip) || !privateIPv4(ip))continue;
            Device device;
            if(!parse(Text(bytes,size_t(got)),device))continue;
            device.ip=ip;
            if(std::none_of(devices.begin(),devices.end(),[&](auto& d){return d.ip==ip && d.port==device.port;})){
                devices.push_back(device);changed=true;
            }
        }
        if(Clock::now()>=until){close();changed=true;}
        return changed;
    }
};
}
