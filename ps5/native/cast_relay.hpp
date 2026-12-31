// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "companion_protocol.hpp"
#include <functional>
#include <memory>
namespace plz {
// A single selected receiver can read one media item. The random path is
// replaced on every load. Requests never select an upstream URL or header.
struct CastRelay {
    using Text=std::string;
    using Reply=std::function<void(Text)>;
    using Read=std::function<bool(int64_t,int64_t,Reply)>;
    using Clock=std::chrono::steady_clock;
    struct Block {Text bytes;bool ready=false;};
    int listener=-1,client=-1;
    Text path,url,mime,input,output;
    in_addr_t receiver=0;
    int64_t size=0,at=0,end=0;
    size_t pending=0;
    Clock::time_point timeout{};
    Read read;
    std::shared_ptr<Block> block;
    CastRelay()=default;
    CastRelay(const CastRelay&)=delete;
    CastRelay& operator=(const CastRelay&)=delete;
    ~CastRelay(){clear();}
    static void drop(int& fd){if(fd>=0)close(fd);fd=-1;}
    static bool nonblock(int fd){
        int flags=fcntl(fd,F_GETFL,0);
        return flags>=0 && !fcntl(fd,F_SETFL,flags|O_NONBLOCK);
    }
    static bool lan(const Text& ip){
#ifdef PLZ_CAST_LOOPBACK_TEST
        if(ip=="127.0.0.1")return true;
#endif
        in_addr addr{};
        return inet_pton(AF_INET,ip.c_str(),&addr)==1 && privateIPv4(ip);
    }
    void reset(){
        drop(client);block.reset();input.clear();output.clear();pending=0;at=end=0;
    }
    void clear(){reset();drop(listener);url.clear();path.clear();read={};size=0;}
    bool open(const Text& ip,const Text& device,const Text& type,int64_t length,Read source){
        clear();
        if(!lan(ip) || !lan(device) || !source || (type.rfind("audio/",0)!=0 && type!="video/mp4" && type!="video/webm" && type!="text/vtt") || length<=0 ||
           length>(1LL<<40) || type.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789.-/")!=Text::npos)return false;
        if(!bindLan(ip,device))return false;
        mime=type;size=length;read=std::move(source);return true;
    }
    bool bindLan(const Text& ip,const Text& device){
        clear();
        if(!lan(ip) || !lan(device))return false;
        auto id=CompanionProtocol::randomId();
        if(id.empty())return false;
        sockaddr_in local{};local.sin_family=AF_INET;local.sin_addr.s_addr=inet_addr(ip.c_str());
        listener=socket(AF_INET,SOCK_STREAM,0);
        socklen_t n=sizeof local;
        if(listener<0 || !nonblock(listener) || bind(listener,reinterpret_cast<sockaddr*>(&local),n) ||
           listen(listener,2) || getsockname(listener,reinterpret_cast<sockaddr*>(&local),&n)){
            clear();return false;
        }
        receiver=inet_addr(device.c_str());path="/"+id;
        url="http://"+ip+":"+std::to_string(ntohs(local.sin_port))+path;return true;
    }
    static bool number(const Text& part,int64_t& result){
        if(part.empty() || part.size()>16 || part.find_first_not_of("0123456789")!=Text::npos)return false;
        result=std::strtoll(part.c_str(),nullptr,10);return true;
    }
    bool range(const Text& value){
        auto dash=value.find('-');
        if(value.substr(0,6)!="bytes=" || dash==Text::npos || dash<6)return false;
        auto first=value.substr(6,dash-6),last=value.substr(dash+1);
        int64_t n;
        if(first.empty()){
            if(!number(last,n) || n==0)return false;
            at=std::max<int64_t>(0,size-n);
        }else{
            if(!number(first,at) || at>=size)return false;
            if(!last.empty()){
                if(!number(last,n) || n<at)return false;
                end=std::min(size,n+1);
            }
        }
        return true;
    }
    bool headers(){
        auto e=input.find("\r\n");
        if(e==Text::npos)return false;
        auto line=input.substr(0,e);
        bool head=line=="HEAD "+path+" HTTP/1.1",options=line=="OPTIONS "+path+" HTTP/1.1";
        if(!head && !options && line!="GET "+path+" HTTP/1.1")return false;
        bool partial=false;
        at=0;end=size;
        while(e+2<input.size()){
            auto begin=e+2;e=input.find("\r\n",begin);
            if(e==Text::npos)return false;
            if(e==begin)break;
            auto field=privateLower(input.substr(begin,e-begin));
            if(field.rfind("range:",0)==0){
                auto start=field.find_first_not_of(" \t",6);
                if(partial || start==Text::npos)return false;
                if(!range(field.substr(start))){
                    output="HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */"+std::to_string(size)+
                        "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";at=end;return true;
                }
                partial=true;
            }
        }
        output=partial?"HTTP/1.1 206 Partial Content\r\n":"HTTP/1.1 200 OK\r\n";
        output+="Connection: close\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, HEAD, OPTIONS\r\n"
                "Access-Control-Allow-Headers: Range\r\nAccess-Control-Expose-Headers: Content-Range, Accept-Ranges, Content-Length\r\n"
                "Cache-Control: no-store\r\nAccept-Ranges: bytes\r\nContent-Type: "+mime+"\r\n";
        if(partial)output+="Content-Range: bytes "+std::to_string(at)+"-"+std::to_string(end-1)+"/"+std::to_string(size)+"\r\n";
        output+="Content-Length: "+std::to_string(options?0:end-at)+"\r\n\r\n";
        if(head || options)at=end;
        return true;
    }
    void pump(){
        if(listener<0)return;
        sockaddr_in addr{};socklen_t n=sizeof addr;
        int fd=accept(listener,reinterpret_cast<sockaddr*>(&addr),&n);
        auto now=Clock::now();
        if(fd>=0){
            if(addr.sin_addr.s_addr!=receiver || !nonblock(fd))drop(fd);
            else{
                // Receivers reopen the same URL to seek. Retire the old read.
                reset();client=fd;timeout=now+std::chrono::seconds(8);
            }
        }
        serve();
    }
    void serve(){
        auto now=Clock::now();
        if(client<0)return;
        if(now>=timeout){reset();return;}
        if(!end){
            char data[4096];
            auto got=recv(client,data,sizeof data,0);
            if(got<0 && (errno==EAGAIN || errno==EWOULDBLOCK || errno==EINTR))return;
            if(got<=0 || input.size()+size_t(got)>8192){reset();return;}
            input.append(data,size_t(got));
            if(input.find("\r\n\r\n")==Text::npos)return;
            if(!headers()){reset();return;}
        }
        if(block){
            if(!block->ready)return;
            if(block->bytes.size()!=pending){reset();return;}
            output.swap(block->bytes);block.reset();at+=int64_t(pending);
        }
        if(!output.empty()){
            auto wrote=send(client,output.data(),output.size(),MSG_NOSIGNAL);
            if(wrote<0 && (errno==EAGAIN || errno==EWOULDBLOCK || errno==EINTR))return;
            if(wrote<=0){reset();return;}
            output.erase(0,size_t(wrote));timeout=now+std::chrono::seconds(20);
            if(!output.empty())return;
        }
        if(at>=end){reset();return;}
        pending=size_t(std::min<int64_t>(end-at,512*1024));
        block=std::make_shared<Block>();
        if(!read(at,at+int64_t(pending)-1,[weak=std::weak_ptr<Block>(block)](Text data){
            if(auto b=weak.lock()){b->bytes=std::move(data);b->ready=true;}
        }))reset();
    }
};
}
