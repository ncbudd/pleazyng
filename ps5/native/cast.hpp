// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "cast_hls.hpp"
#include <openssl/ssl.h>
#include <cmath>

namespace plz {
// Cast v2, UTF-8 messages only. The receiver can address this sender or
// broadcast, but cannot choose a URL, a local file or the next queue entry.
struct CastMessage {
    using Text=std::string;
    Text from,to,channel,data;
    static void var(Text& s,size_t n){
        while(n>=128){s+=char(128|(n&127));n>>=7;}
        s+=char(n);
    }
    Text packet()const{
        Text s("\x08\x00",2);
        auto field=[&](char key,const Text& value){s+=key;var(s,value.size());s+=value;};
        field(18,from);field(26,to);field(34,"urn:x-cast:com.google.cast."+channel);
        s.append("\x28\x00",2);field(50,data);
        auto len=htonl(uint32_t(s.size()));
        return Text(reinterpret_cast<const char*>(&len),4)+s;
    }
    bool decode(const Text& s){
        size_t i=0;
        auto get=[&](size_t& n){
            n=0;
            for(int shift=0;i<s.size() && shift<28;shift+=7){
                unsigned char b=s[i++];n|=size_t(b&127)<<shift;
                if(!(b&128))return true;
            }
            return false;
        };
        unsigned seen=0;
        while(i<s.size()){
            size_t key,n;
            if(!get(key) || !get(n))return false;
            auto field=key>>3;
            if(!field || field>6 || (seen&(1u<<field)))return false;
            seen|=1u<<field;
            if(field==1 || field==5){
                if((key&7)!=0 || n!=0)return false;
            }else{
                if((key&7)!=2 || n>s.size()-i || !n || (field!=6 && n>512))return false;
                auto& value=field==2?from:field==3?to:field==4?channel:data;
                value=s.substr(i,n);i+=n;
                if(value.find('\0')!=Text::npos)return false;
            }
        }
        const Text prefix="urn:x-cast:com.google.cast.";
        if(seen!=126 || channel.compare(0,prefix.size(),prefix))return false;
        channel.erase(0,prefix.size());return true;
    }
};

class CastSender {
    using Text=std::string;
    using Clock=std::chrono::steady_clock;
    using Time=Clock::time_point;
    using Json=CompanionProtocol::Json;
    static cJSON* field(cJSON *p,const char *key){return cJSON_GetObjectItemCaseSensitive(p,key);}
    static Text text(cJSON *p,const char *key){return privateJsonString(p,key);}
    static int number(cJSON *p,const char *key){
        auto n=field(p,key);
        return cJSON_IsNumber(n) && n->valueint>=0 && n->valueint==n->valuedouble?n->valueint:-1;
    }
    static Text quoted(const Text& value){
        Json json(cJSON_CreateString(value.c_str()),cJSON_Delete);
        auto raw=cJSON_PrintUnformatted(json.get());
        Text out=raw?raw:"";std::free(raw);return out;
    }
    int fd=-1,serial=0,pending=0,session=-1;
    SSL_CTX *ctx=nullptr;
    SSL *tls=nullptr;
    Text rx,tx,transport,application,id;
    size_t writing=0;
    Time expires{},heartbeat{},nextStatus{},lastSeen{};
    const Text receiver="receiver-0";
    bool send(const Text& to,const Text& channel,const Text& payload){
        auto packet=CastMessage{id,to,channel,payload}.packet();
        if(packet.size()+tx.size()>65536)return false;
        tx+=packet;return true;
    }
    bool request(const Text& kind,const Text& args={},bool media=false){
        if(serial==INT_MAX)return false;
        auto body=R"({"type":")"+kind+R"(","requestId":)"+std::to_string(++serial)+args+"}";
        return send(media?transport:receiver,media?"media":"receiver",body);
    }
    bool applicationStatus(cJSON *message){
        auto apps=field(field(message,"status"),"applications");
        auto app=cJSON_IsArray(apps)?apps->child:nullptr;
        for(;app;app=app->next)if(text(app,"appId")=="CC1AD845")break;
        if(phase==Launch){
            if(!app){
                if(pending!=number(message,"requestId"))return true;
                if(launched)return false;
                launched=true;
                if(!request("LAUNCH",R"(,"appId":"CC1AD845")"))return false;
                pending=serial;return true;
            }
            transport=text(app,"transportId");application=text(app,"sessionId");
            if(!CompanionProtocol::printable(transport) || !CompanionProtocol::printable(application))return false;
            if(!send(transport,"tp.connection",R"({"type":"CONNECT"})"))return false;
            phase=Ready;return true;
        }
        return phase<Launch || (app && text(app,"transportId")==transport && text(app,"sessionId")==application);
    }
    bool mediaStatus(cJSON *message){
        auto list=field(message,"status");
        if(!cJSON_IsArray(list) || (phase!=Loading && phase!=Playing))return true;
        auto item=list->child;
        if(!item)return phase==Loading && session<0;
        auto media=field(item,"media");
        int current=number(item,"mediaSessionId");
        if(phase==Loading && session<0){
            if(pending!=number(message,"requestId"))return true;
            if(current<0 || text(media,"contentId")!=content)return false;
            session=current;
        }
        if(session!=current || (media && text(media,"contentId")!=content))return false;
        auto state=text(item,"playerState");
        if(state=="IDLE"){
            if(text(item,"idleReason")!="FINISHED")return false;
            releaseMedia();phase=Finished;return true;
        }
        auto sec=field(item,"currentTime");
        if(cJSON_IsNumber(sec) && sec->valuedouble>=0 && sec->valuedouble<=86400)position=sec->valuedouble;
        if(state=="PLAYING" || state=="PAUSED"){
            paused=state=="PAUSED";phase=Playing;
            if(awaiting && number(message,"requestId")==awaiting)awaiting=0;
        }
        return true;
    }
    bool acceptMessage(const Text& frame){
        CastMessage m;
        if(!m.decode(frame))return false;
        if((m.to!=id && m.to!="*") || (m.from!=receiver && m.from!=transport))return true;
        auto message=CompanionProtocol::parse(m.data);
        auto type=text(message.get(),"type");
        if(type.empty())return false;
        if(m.channel=="tp.heartbeat")return type!="PING" || send(m.from,m.channel,R"({"type":"PONG"})");
        if(m.channel=="tp.connection" && type=="CLOSE")return false;
        if(m.channel=="receiver" && m.from==receiver && type=="RECEIVER_STATUS")return applicationStatus(message.get());
        if(m.channel=="media" && m.from==transport && type=="MEDIA_STATUS")return mediaStatus(message.get());
        return type!="LOAD_FAILED" && type!="LOAD_CANCELLED" && type!="LAUNCH_ERROR" &&
            type!="INVALID_PLAYER_STATE" && type!="INVALID_REQUEST";
    }
    bool retry(int result)const{
        auto error=SSL_get_error(tls,result);
        return error==SSL_ERROR_WANT_READ || error==SSL_ERROR_WANT_WRITE;
    }
    bool run(Time now){
        if((phase==Connecting || phase==Handshake || phase==Launch || phase==Loading || phase==Stopping ||
            phase==Confirm) && now>=expires)return false;
        if(phase==Connecting){
            int problem=0;socklen_t n=sizeof problem;
            if(getsockopt(fd,SOL_SOCKET,SO_ERROR,&problem,&n) || problem)return false;
            sockaddr_in addr{};n=sizeof addr;
            if(getpeername(fd,reinterpret_cast<sockaddr*>(&addr),&n))return errno==ENOTCONN || errno==EINVAL;
            if(addr.sin_addr.s_addr!=inet_addr(device.c_str()))return false;
            phase=Handshake;
        }
        if(phase==Handshake){
            int result=SSL_connect(tls);
            if(result!=1)return retry(result);
            auto cert=SSL_get_peer_certificate(tls);
            unsigned char hash[EVP_MAX_MD_SIZE];unsigned n=0;
            bool ok=cert && X509_digest(cert,EVP_sha256(),hash,&n)==1 && n==32;
            X509_free(cert);
            if(!ok)return false;
            fingerprint=CompanionProtocol::hex(hash,n);
            // No automatic trust of LAN advertisements or self-signed
            // device certificates. Ask before sending even the track title.
            phase=Confirm;expires=now+std::chrono::seconds(60);lastSeen=now;
        }
        if(phase==Confirm)return true;
        if(now-lastSeen>std::chrono::seconds(25))return false;
        if(now>=heartbeat){
            heartbeat=now+std::chrono::seconds(5);
            if(!send(receiver,"tp.heartbeat",R"({"type":"PING"})"))return false;
        }
        if((phase==Playing || (phase==Loading && session>=0)) && now>=nextStatus){
            nextStatus=now+std::chrono::seconds(2);
            if(!request("GET_STATUS",sessionArg(),true))return false;
        }
        if(!tx.empty()){
            if(!writing)writing=tx.size();
            int n=SSL_write(tls,tx.data(),int(writing));
            if(n<=0)return retry(n);
            tx.erase(0,size_t(n));writing=0;
        }
        if(phase==Stopping && tx.empty())return false;
        for(int i=0;i<4;i++){
            char buf[16384];
            auto n=SSL_read(tls,buf,sizeof buf);
            if(n<=0)return retry(n);
            lastSeen=now;rx.append(buf,size_t(n));
            while(rx.size()>=4){
                uint32_t len;std::memcpy(&len,rx.data(),4);len=ntohl(len);
                if(!len || len>65536)return false;
                if(rx.size()<4+len)break;
                if(!acceptMessage(rx.substr(4,len)))return false;
                rx.erase(0,len+4);
            }
        }
        return true;
    }
    Text sessionArg()const{return R"(,"mediaSessionId":)"+std::to_string(session);}
public:
    enum State { Idle,Connecting,Handshake,Confirm,Launch,Ready,Loading,Playing,Finished,Stopping,Failed };
    State phase=Idle;
    CastRelay relay,captions;
    CastHls hls;
    Text content;
    int awaiting=0;
    void releaseMedia(){
        relay.clear();captions.clear();hls.clear();content.clear();awaiting=0;
    }
    bool paused=false,launched=false;
    double position=0;
    Text fingerprint,device,local;
    CastSender()=default;
    CastSender(const CastSender&)=delete;
    CastSender& operator=(const CastSender&)=delete;
    ~CastSender(){clear();}
    void clear(){
        releaseMedia();SSL_free(tls);tls=nullptr;SSL_CTX_free(ctx);ctx=nullptr;
        CastRelay::drop(fd);phase=Idle;rx.clear();tx.clear();writing=0;transport.clear();application.clear();
        session=-1;serial=pending=0;launched=false;fingerprint.clear();device.clear();local.clear();
        nextStatus=heartbeat={};paused=false;position=0;
    }
    bool start(const Text& ip,uint16_t port=8009){
        clear();
        if(!CastRelay::lan(ip) || !port)return false;
        device=ip;id="sender-"+CompanionProtocol::randomId();
        sockaddr_in address{};address.sin_family=AF_INET;address.sin_port=htons(port);address.sin_addr.s_addr=inet_addr(ip.c_str());
        fd=socket(AF_INET,SOCK_STREAM,0);
        if(fd<0 || !CastRelay::nonblock(fd) ||
           (connect(fd,reinterpret_cast<sockaddr*>(&address),sizeof address) && errno!=EINPROGRESS) || // connect-ok: socket is nonblocking; the event loop enforces a 10-second deadline.
           !(ctx=SSL_CTX_new(TLS_client_method())) || !SSL_CTX_set_min_proto_version(ctx,TLS1_2_VERSION) ||
           !(tls=SSL_new(ctx)) || !SSL_set_fd(tls,fd)){clear();return false;}
        SSL_set_mode(tls,SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER);
        phase=Connecting;expires=Clock::now()+std::chrono::seconds(10);return true;
    }
    bool approve(const Text& expected){
        if(phase!=Confirm || fingerprint.empty() || fingerprint!=expected)return false;
        sockaddr_in addr{};socklen_t n=sizeof addr;char ip[INET_ADDRSTRLEN]{};
        if(getsockname(fd,reinterpret_cast<sockaddr*>(&addr),&n) ||
           !inet_ntop(AF_INET,&addr.sin_addr,ip,sizeof ip) || !CastRelay::lan(ip))return false;
        local=ip;phase=Launch;lastSeen=Clock::now();expires=lastSeen+std::chrono::seconds(20);
        if(!send(receiver,"tp.connection",R"({"type":"CONNECT"})") || !request("GET_STATUS"))return false;
        pending=serial;return true;
    }
    struct Adaptive { Text root,scope;CastHls::Fetch fetch; };
    bool load(const Text& title,const Text& type,int64_t size,double seconds,CastRelay::Read read,
              bool autoplay=true,const Text& subtitles={},const Adaptive* stream=nullptr){
        if((phase!=Ready && phase!=Playing && phase!=Finished) || !std::isfinite(seconds) ||
           seconds<0 || seconds>86400 || subtitles.size()>(4u<<20))return false;
        releaseMedia();
        if(stream){
            if(!hls.open(local,device,stream->root,stream->scope,stream->fetch))return false;
            content=hls.server.url;
        }else{
            if(!relay.open(local,device,type,size,std::move(read)))return false;
            content=relay.url;
        }
        Text tracks;
        if(!subtitles.empty()){
            if(subtitles.rfind("WEBVTT",0)!=0 || !captions.open(local,device,"text/vtt",int64_t(subtitles.size()),
               [subtitles](int64_t first,int64_t last,CastRelay::Reply r){
                   r(subtitles.substr(size_t(first),size_t(last-first+1)));return true;
               })){releaseMedia();return false;}
            tracks=R"(,"tracks":[{"trackId":1,"type":"TEXT","subtype":"SUBTITLES","name":"Subtitles","trackContentType":"text/vtt","trackContentId":)"+quoted(captions.url)+"}]";
        }
        position=seconds;session=-1;phase=Loading;expires=Clock::now()+std::chrono::seconds(45);
        Text args=autoplay?R"(,"autoplay":true)":R"(,"autoplay":false)";
        if(!tracks.empty())args+=R"(,"activeTrackIds":[1])";
        args+=R"(,"currentTime":)"+std::to_string(seconds)+
            R"(,"media":{"contentId":)"+quoted(content)+R"(,"streamType":"BUFFERED","contentType":)"+
            quoted(stream?"application/vnd.apple.mpegurl":type)+tracks+
            R"(,"metadata":{"metadataType":)"+(stream || type.rfind("video/",0)==0?"0":"3")+R"(,"title":)"+quoted(title)+"}}";
        if(!request("LOAD",args,true)){clear();return false;}
        pending=serial;return true;
    }
    bool textTrack(bool on){
        return !captions.url.empty() && phase==Playing && session>=0 &&
            request("EDIT_TRACKS_INFO",sessionArg()+(on?R"(,"activeTrackIds":[1])":R"(,"activeTrackIds":[])"),true);
    }
    bool control(const Text& type,double seconds=0){
        if(phase!=Playing || session<0)return false;
        auto args=sessionArg();
        if(type=="SEEK" && std::isfinite(seconds) && seconds>=0 && seconds<=86400)
            args+=R"(,"currentTime":)"+std::to_string(seconds);
        else if(type!="STOP" && type!="PAUSE" && type!="PLAY")return false;
        if(!request(type,args,true))return false;
        if(type=="STOP"){phase=Stopping;expires=Clock::now()+std::chrono::seconds(2);releaseMedia();}
        else awaiting=serial;
        return true;
    }
    void pump(){
        if(phase==Idle || phase==Failed)return;
        if(!run(Clock::now())){
            auto stopped=phase==Stopping;clear();if(!stopped)phase=Failed;
        }else{relay.pump();hls.pump();captions.pump();}
    }
};
}
