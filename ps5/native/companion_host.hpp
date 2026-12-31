// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "companion_protocol.hpp"

namespace plz {
// One controller per active profile. All descriptors and counters have a
// single owner. Each UI tick reads at most 24 KiB and dispatches one message.
class CompanionHost {
    using Text=std::string;
    using Clock=std::chrono::steady_clock;
    using Time=Clock::time_point;
public:
    // Indices in lib/models/companion_remote/remote_command.dart are wire IDs.
    enum Action { Up, Down, Left, Right, Select, Back, Context, Play, Pause, Toggle, Stop,
        Forward, Rewind, Next, Previous, Intro, Credits, Louder, Quieter, Mute, Volume,
        NextTab, PreviousTab, Discover, Libraries, SearchTab, Downloads, Settings, Home,
        Search, Subtitles, Audio, Quality, Fullscreen, Ping, Pong, Device, Disconnect,
        Ack, Sync, MusicGroup=45, MusicHistory=46, MusicConnect=47, AppleMusic=50, None=-1 };
    struct Event { Action action=None;Text payload; };
private:
    CompanionProtocol protocol;
    enum Phase { Http, Challenge, Ready } phase=Http;
    int server=-1,udp=-1,sock=-1,port=0,failures=0;
    Time deadline{},locked{},announce{};
    Text ip,rx,tx,part;
    int fragment=0;
    bool advertised=false,mediaAccount=false,peerHistory=false,peerGroup=false,peerCast=false;
    Text peerName,historyUser;
    bool historyAllowed()const{
        return mediaAccount || (!historyUser.empty() && protocol.authenticatedUser()==historyUser);
    }
    static bool nonblocking(int fd){
        int flags=fcntl(fd,F_GETFL,0);
        return flags>=0 && fcntl(fd,F_SETFL,flags|O_NONBLOCK)==0;
    }
    static bool again(){return errno==EINTR || errno==EAGAIN || errno==EWOULDBLOCK;}
    static void drop(int& fd){if(fd>=0){close(fd);fd=-1;}}
    static bool lan(const Text& host){
#ifdef PLZ_COMPANION_LOOPBACK_TEST
        if(host=="127.0.0.1")return true;
#endif
        return privateIPv4(host);
    }
    void disconnect(){
        peerCast=peerHistory=peerGroup=false;peerName.clear();
        drop(sock);rx.clear();tx.clear();part.clear();fragment=0;
        phase=Http;protocol.reset();
    }
    void reject(Time now){
        if(phase!=Ready && ++failures>=5){
            failures=0;locked=now+std::chrono::seconds(30);
        }
        disconnect();
    }
    void broadcast(Time now){
        if(udp<0 || now<announce)return;
        announce=now+std::chrono::seconds(3);
        auto packet=protocol.beacon(ip,port,std::time(nullptr));
        sockaddr_in target{};target.sin_family=AF_INET;target.sin_port=htons(48633);
        target.sin_addr.s_addr=htonl(INADDR_BROADCAST);
        advertised=!packet.empty() && sendto(udp,packet.data(),packet.size(),0,
            reinterpret_cast<sockaddr*>(&target),sizeof target)==ssize_t(packet.size());
    }
    bool writeSome(){
        if(tx.empty())return true;
        auto n=send(sock,tx.data(),tx.size(),MSG_NOSIGNAL);
        if(n<0)return again();
        if(!n)return false;
        tx.erase(0,size_t(n));return true;
    }
    bool frame(int type,const Text& data){
        if(data.empty() && type==1)return false;
        if(data.size()>65535 || tx.size()+data.size()>65535)return false;
        tx+=char(128|type);
        if(data.size()<126)tx+=char(data.size());
        else{tx+=char(126);tx+=char(data.size()>>8);tx+=char(data.size()&255);}
        tx+=data;return true;
    }
    bool upgrade(size_t end){
        if(rx.compare(0,18,"GET /ws HTTP/1.1\r\n") || end>8192)return false;
        bool upgrade=false,connection=false,version=false;
        Text key;
        for(size_t i=18;i<end;){
            auto next=rx.find("\r\n",i),colon=rx.find(':',i);
            if(next==Text::npos || colon>=next)return false;
            Text name=privateLower(rx.substr(i,colon-i)),value=rx.substr(colon+1,next-colon-1);
            value.erase(0,value.find_first_not_of(" \t"));value.erase(value.find_last_not_of(" \t")+1);
            if(name=="sec-websocket-version")version=value=="13";
            if(name=="sec-websocket-key"){
                if(!key.empty())return false;
                key=value;
            }
            if(name=="upgrade")upgrade=privateLower(value)=="websocket";
            if(name=="connection"){
                value=","+privateLower(value)+",";
                value.erase(std::remove_if(value.begin(),value.end(),[](char c){return c==' ' || c=='\t';}),value.end());
                connection=value.find(",upgrade,")!=Text::npos;
            }
            if(name=="origin" || name=="transfer-encoding" || name=="content-length")return false;
            i=next+2;
        }
        unsigned char raw[18],digest[EVP_MAX_MD_SIZE];unsigned size=0;
        if(!upgrade || !connection || !version || key.size()!=24 ||
           EVP_DecodeBlock(raw,reinterpret_cast<const unsigned char*>(key.data()),24)!=18 ||
           CompanionProtocol::base64(raw,16)!=key)return false;
        const auto seed=key+"258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
        if(!EVP_Digest(seed.data(),seed.size(),digest,&size,EVP_sha1(),nullptr))return false;
        rx.erase(0,end+4);
        tx="HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
           "Sec-WebSocket-Accept: "+CompanionProtocol::base64(digest,size)+"\r\n\r\n";
        phase=Challenge;
        return frame(1,protocol.challenge());
    }
    bool message(int opcode,const Text& data,Time now,Event& event){
        if(phase==Challenge){
            if(opcode!=1 || !protocol.authenticate(data))return false;
            phase=Ready;failures=0;deadline=now+std::chrono::seconds(90);
            return sendJson(R"({"type":"authSuccess"})") &&
                sendJson(Text(R"({"t":36,"d":{"name":"Pleazyng PS5","id":"ps5","platform":"ps5","role":"host","appleMusicRemoteVersion":1,"musicConnectVersion":1,"musicGroupVersion":1)")+
                    (historyAllowed()?R"(,"musicHistoryVersion":1}})":"}}"));
        }
        Text clear;
        if(opcode!=2 || !protocol.packet(false,data,clear))return false;
        auto msg=CompanionProtocol::parse(clear);
        auto tag=cJSON_GetObjectItemCaseSensitive(msg.get(),"t");
        if(!cJSON_IsNumber(tag) || tag->valuedouble<0 || tag->valuedouble>255 ||
           tag->valuedouble!=tag->valueint)return false;
        deadline=now+std::chrono::seconds(90);
        int kind=tag->valueint;
        if(kind==Ping)return sendJson(R"({"t":35,"d":null})");
        if(kind==Device){
            auto data=cJSON_GetObjectItemCaseSensitive(msg.get(),"d");
            auto value=cJSON_GetObjectItemCaseSensitive(data,"musicHistoryVersion");
            peerHistory=historyAllowed() && cJSON_IsNumber(value) && value->valuedouble==1;
            value=cJSON_GetObjectItemCaseSensitive(data,"musicGroupVersion");
            peerGroup=cJSON_IsNumber(value) && value->valuedouble==1;
            value=cJSON_GetObjectItemCaseSensitive(data,"musicCastPickerVersion");
            peerCast=cJSON_IsNumber(value) && value->valuedouble==1;
            peerName=privateJsonString(data,"name");return true;
        }
        if(kind==Pong || kind==Ack)return true;
        if(kind==Disconnect)return false;
        if(!sendJson(R"({"t":38,"d":null})"))return false;
        if(kind<=Fullscreen || kind==AppleMusic || kind==MusicConnect || (kind==MusicGroup && peerGroup) || (kind==MusicHistory && peerHistory)){
            event.action=Action(kind);event.payload=std::move(clear);
        }
        return true;
    }
    bool consume(Time now,Event& event){
        if(phase==Http){
            auto end=rx.find("\r\n\r\n");
            return end==Text::npos?rx.size()<8192:upgrade(end);
        }
        if(rx.size()<2)return true;
        const auto* h=reinterpret_cast<const unsigned char*>(rx.data());
        int type=h[0]&15;
        bool last=(h[0]&128)!=0;
        if((h[0]&112) || !(h[1]&128))return false;
        size_t n=h[1]&127,pos=2;
        if(n==127 || (type>=8 && (!last || n>125)))return false;
        if(n==126){
            if(rx.size()<4)return true;
            n=(h[2]<<8)|h[3];pos=4;
            if(n<126)return false;
        }
        if(n+part.size()>(phase==Ready?65535u:8192u))return false;
        if(rx.size()<pos+4+n)return true;
        Text data=rx.substr(pos+4,n);
        for(size_t i=0;i<n;i++)data[i]^=h[pos+i%4];
        rx.erase(0,pos+4+n);
        if(type==9)return frame(10,data);
        if(type==10)return true;
        if(type>2 || (type!=0)==(fragment!=0))return false;
        if(type)fragment=type;
        part+=data;
        if(!last)return true;
        type=fragment;fragment=0;
        Text full;full.swap(part);
        return message(type,full,now,event);
    }
public:
    CompanionHost()=default;
    ~CompanionHost(){stop();}
    bool enabled()const{return server>=0;}
    bool castReady()const{return connected() && peerCast;}
    bool requestCastPicker(){
        return castReady() && writable() && sendJson(R"({"t":49,"d":{"version":1}})");
    }
    bool groupReady()const{return connected() && peerGroup;}
    bool historyReady()const{return connected() && peerHistory;}
    const Text& historyDevice()const{return peerName;}
    bool roomFor(size_t bytes)const{return connected() && bytes<=65535-tx.size();}
    bool writable()const{return connected() && tx.size()<32000;}
    bool connected()const{return phase==Ready;}
    bool broadcasting()const{return advertised;}
    Text address()const{return ip+":"+std::to_string(port);}
    void stop(){
        disconnect();drop(udp);drop(server);ip.clear();port=failures=0;
        locked={};announce={};advertised=false;protocol.clear();historyUser.clear();
    }
    bool start(const Text& host,const CompanionProtocol::Identity& identity,
               const Text& capability,const Text& installation,const Text& listener={}){
        stop();
        if(!lan(host) || !protocol.configure(identity,capability,installation))return false;
        historyUser=identity.backend==CompanionProtocol::Backend::PlexHome && identity.members.count(listener)?
            listener:Text{};
        mediaAccount=identity.backend==CompanionProtocol::Backend::MediaBrowser;
        sockaddr_in local{};local.sin_family=AF_INET;local.sin_addr.s_addr=inet_addr(host.c_str());
        socklen_t size=sizeof local;
        server=socket(AF_INET,SOCK_STREAM,0);
        if(server<0 || !nonblocking(server) || bind(server,reinterpret_cast<sockaddr*>(&local),size) ||
           listen(server,4) || getsockname(server,reinterpret_cast<sockaddr*>(&local),&size)){
            stop();return false;
        }
        ip=host;port=ntohs(local.sin_port);local.sin_port=0;
        if(privateIPv4(ip)){
            int one=1;
            udp=socket(AF_INET,SOCK_DGRAM,0);
            if(udp>=0 && (!nonblocking(udp) || setsockopt(udp,SOL_SOCKET,SO_BROADCAST,&one,sizeof one) ||
               bind(udp,reinterpret_cast<sockaddr*>(&local),sizeof local)))drop(udp);
        }
        return true;
    }
    bool sendJson(const Text& clear){
        Text packet;
        if(!connected())return false;
        if(protocol.packet(true,clear,packet) && frame(2,packet))return true;
        disconnect();return false;
    }
    Event pump(Time now=Clock::now()){
        Event event;
        if(!enabled())return event;
        broadcast(now);
        sockaddr_in peer{};socklen_t size=sizeof peer;
        int fd=accept(server,reinterpret_cast<sockaddr*>(&peer),&size);
        if(fd>=0){
            char name[INET_ADDRSTRLEN]{};
            if(sock>=0 || now<locked || !inet_ntop(AF_INET,&peer.sin_addr,name,sizeof name) ||
               !lan(name) || !nonblocking(fd))drop(fd);
            else{sock=fd;deadline=now+std::chrono::seconds(10);}
        }
        if(sock<0)return event;
        if(now>=deadline || !writeSome()){disconnect();return event;}
        if(rx.size()<65544){
            char buffer[24576];
            auto n=recv(sock,buffer,std::min(sizeof buffer,65544-rx.size()),0);
            if(!n || (n<0 && !again())){disconnect();return event;}
            if(n>0)rx.append(buffer,size_t(n));
        }
        if(!consume(now,event))reject(now);
        return event;
    }
};
} // namespace plz
