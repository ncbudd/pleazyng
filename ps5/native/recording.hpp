// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// The REST client buffers entire responses. Live TS instead streams to a
// private temporary file on a separate worker, using the player's TLS roots.
#include "evo_net.h"
#include "record_hls.h"
#include "record_window.h"
#include <ctime>
#include <openssl/ssl.h>
#include <openssl/x509v3.h>
#include <arpa/inet.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <netdb.h>
#include <unistd.h>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <memory>
#include <string>
#include <thread>
#include <cerrno>

namespace plz {
class LiveRecording {
    using Text=std::string;
    using Clock=std::chrono::steady_clock;
    std::thread worker;
    std::atomic<bool> stop{false}, discard{false}, running{false};
    std::atomic<unsigned> mib{0}, countdown{0};
    std::atomic<const char*> result{"Choose a duration, then enter the HTTPS MPEG-TS or HLS media address."};

    struct Connection {
        int fd=-1;
        SSL *tls=nullptr;
        ~Connection(){if(tls)SSL_free(tls);if(fd>=0)::close(fd);}
        bool openTls(const Text& authority){
            auto colon=authority.find(':');
            Text host=authority.substr(0,colon);
            Text port=colon==Text::npos?"443":authority.substr(colon+1);
            addrinfo hints{},*addresses=nullptr;
            hints.ai_family=AF_INET;hints.ai_socktype=SOCK_STREAM;
            if(getaddrinfo(host.c_str(),port.c_str(),&hints,&addresses)||!addresses)return false;
            fd=evo_net_connect_list(addresses,3500);
            freeaddrinfo(addresses);
            if(fd<0)return false;
#ifdef SO_NOSIGPIPE
            int yes=1;setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof yes);
#endif
            auto ctx=evo_net_get_ssl_ctx();
            if(!ctx || !(tls=SSL_new(ctx)))return false;
            SSL_set_verify(tls,SSL_VERIFY_PEER,nullptr);
            auto params=SSL_get0_param(tls);
            if(!params || !X509_VERIFY_PARAM_clear_flags(params,X509_V_FLAG_NO_CHECK_TIME))return false;
            in_addr ip{};
            if(inet_pton(AF_INET,host.c_str(),&ip)==1){
                if(!X509_VERIFY_PARAM_set1_ip_asc(params,host.c_str()))return false;
            }else if(!X509_VERIFY_PARAM_set1_host(params,host.c_str(),host.size()) || !SSL_set_tlsext_host_name(tls,host.c_str()))return false;
            return SSL_set_fd(tls,fd) && SSL_connect(tls)==1 && SSL_get_verify_result(tls)==X509_V_OK;
        }
    };
    // Accept only 200 identity responses. Never follow an authenticated URL
    // to a different host or treat a redirect, HLS manifest or error as TS.
    struct Body {
        PlzTs ts{};
        uint8_t out[PLZ_TS_CHUNK+187];
        uint64_t left=0;
        bool chunked=false,finite=false,complete=false;
        static bool number(const Text& v,unsigned base,uint64_t& n){
            if(v.empty()||v.size()>16)return false;
            n=0;
            for(unsigned char c:v){
                unsigned d=c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:c>='A'&&c<='F'?c-'A'+10:16;
                if(d>=base)return false;
                n=n*base+d;
            }
            return true;
        }
        bool headers(Text s){
            if(s.compare(0,13,"HTTP/1.1 200 ") && s.compare(0,13,"HTTP/1.0 200 "))return false;
            for(char& c:s)if(c>='A'&&c<='Z')c+='a'-'A';
            size_t start=s.find("\r\n")+2;
            while(start<s.size()){
                auto end=s.find("\r\n",start);
                if(end==Text::npos)return false;
                if(end==start)break;
                auto colon=s.find(':',start);
                if(colon>=end)return false;
                auto key=s.substr(start,colon-start),value=s.substr(colon+1,end-colon-1);
                value.erase(0,value.find_first_not_of(" \t"));
                value.erase(value.find_last_not_of(" \t")+1);
                if(key=="transfer-encoding"){
                    if(chunked||finite||value!="chunked")return false;
                    chunked=true;
                }else if(key=="content-length"){
                    if(finite||chunked||!number(value,10,left)||!left)return false;
                    finite=true;
                }else if(key=="content-encoding"&&value!="identity")return false;
                start=end+2;
            }
            return true;
        }
        bool feed(Text& buf,FILE *file,Text *memory,size_t limit){
            size_t pos=0;
            while(pos<buf.size()&&!complete){
                if(chunked&&!left){
                    auto end=buf.find("\r\n",pos);
                    if(end==Text::npos){if(buf.size()-pos>128)return false;break;}
                    if(end-pos>128)return false;
                    auto line=buf.substr(pos,end-pos);
                    if(!number(line.substr(0,line.find(';')),16,left))return false;
                    pos=end+2;
                    if(!left){complete=true;break;}
                }
                size_t count=buf.size()-pos;
                if((finite||chunked)&&left<count)count=size_t(left);
                // Keep the last bytes until both chunk delimiters have arrived.
                if(chunked&&count==left){
                    if(buf.size()-pos-count<2)break;
                    if(buf.compare(pos+count,2,"\r\n"))return false;
                }
                if(memory){
                    if(count>limit-memory->size())return false;
                    memory->append(buf,pos,count);
                }else{
                    int n=plz_ts_feed(&ts,reinterpret_cast<const uint8_t*>(buf.data()+pos),count,out);
                    if(n<0||(n&&std::fwrite(out,1,n,file)!=size_t(n)))return false;
                }
                pos+=count;
                if(finite||chunked){
                    left-=count;
                    if(!left){if(chunked)pos+=2;else complete=true;}
                }
                if(ts.bytes==PLZ_TS_LIMIT)complete=true;
            }
            buf.erase(0,pos);
            return true;
        }
    };
    bool fetch(const Text& authority,const Text& path,Clock::time_point end,FILE *file,
               Text *memory=nullptr,size_t limit=0){
        Connection c;
        if(!c.openTls(authority)||stop)return false;
        Text req="GET "+path+" HTTP/1.1\r\nHost: "+authority+
            "\r\nAccept: video/mp2t, */*\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n";
        if(SSL_write(c.tls,req.data(),int(req.size()))!=int(req.size()))return false;
        // Check for Stop between short socket waits, even if the peer
        // pauses partway through a TLS record. Keep the engine's idle limit.
        timeval slice{0,200000};
        if(setsockopt(c.fd,SOL_SOCKET,SO_RCVTIMEO,&slice,sizeof(slice))!=0)return false;
        auto idle=Clock::now()+std::chrono::seconds(6);
        auto body=std::make_unique<Body>();
        Text pending;
        bool header=false;
        char bytes[16384];
        while(!stop&&!body->complete && Clock::now()<end){
            int got=SSL_read(c.tls,bytes,sizeof bytes);
            if(got<=0){
                if(stop||Clock::now()>=end)break;
                int error=SSL_get_error(c.tls,got);
                if(error==SSL_ERROR_WANT_READ && Clock::now()<idle)continue;
                if(!header||body->chunked||body->finite||error!=SSL_ERROR_ZERO_RETURN)return false;
                body->complete=true;
                break;
            }
            if(stop||Clock::now()>=end)break;
            idle=Clock::now()+std::chrono::seconds(6);
            pending.append(bytes,size_t(got));
            if(!header){
                auto cut=pending.find("\r\n\r\n");
                if(cut==Text::npos){if(pending.size()>16384)return false;continue;}
                if(cut>16384||!body->headers(pending.substr(0,cut+4)))return false;
                pending.erase(0,cut+4);header=true;
            }
            if(!body->feed(pending,file,memory,limit))return false;
            if(!memory)mib=unsigned(body->ts.bytes>>20);
        }
        if(memory)return body->complete&&!memory->empty()&&!discard;
        return !discard && plz_ts_ready(&body->ts) && (!body->complete||!body->ts.pending);
    }
    bool stream(const Text& authority,const Text& path,unsigned seconds,FILE *file) {
        auto deadline=Clock::now()+std::chrono::seconds(seconds);
        if(!plz_hls_url(path.c_str()))return fetch(authority,path,deadline,file);
        const Text origin="https://"+authority,base=origin+path;
        auto list=std::make_unique<PlzPlaylist>();
        PlzHlsCursor cursor{};
        uint64_t total=0;
        auto finished=[&]{return stop||Clock::now()>=deadline||cursor.duration>=seconds*1000u;};
        unsigned stale=0;
        while(!finished()){
            Text body;
            if(!fetch(authority,path,deadline,nullptr,&body,PLZ_HLS_LIST)){
                if(finished())break;
                return false;
            }
            if(!plz_hls_parse(list.get(),body.data(),body.size(),&cursor))return false;
            for(unsigned i=list->first;i<list->count&&!finished();++i){
                if(!plz_hls_fits(&cursor,list.get(),i,seconds))return total>=5*188&&!discard;
                char url[PLZ_HLS_URL];
                if(!plz_hls_path(base.c_str(),list->part[i].url,url))return false;
                Text segment;
                if(!fetch(authority,url+origin.size(),deadline,nullptr,&segment,PLZ_HLS_PART)){
                    if(finished())break;
                    return false;
                }
                if(!plz_hls_segment(reinterpret_cast<const uint8_t*>(segment.data()),segment.size()))return false;
                if(segment.size()>PLZ_TS_LIMIT-total)return total>=5*188&&!discard;
                if(std::fwrite(segment.data(),1,segment.size(),file)!=segment.size())return false;
                total+=segment.size();mib=unsigned(total>>20);
                plz_hls_advance(&cursor,list.get(),i);
            }
            if(list->ended)break;
            stale=list->first==list->count?stale+1:0;
            if(stale>=8)return false;
            for(unsigned i=0;i<list->target*5&&!finished();++i)
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
        return total>=5*188&&!discard;
    }
    const char *save(const Text& authority,const Text& path,const Text& dest,unsigned seconds){
        struct stat st{};
        if(!lstat(dest.c_str(),&st)||errno!=ENOENT)return "Choose a new recording name.";
        auto temp=dest+".part";
        auto f=std::fopen(temp.c_str(),"wbx");
        if(!f)return "Unable to create a recording. Check storage.";
        bool good=stream(authority,path,seconds,f);
        if(std::fclose(f)!=0)good=false;
        if(good&&!discard&&lstat(dest.c_str(),&st)<0&&errno==ENOENT&&!std::rename(temp.c_str(),dest.c_str()))
            return "Saved a transport stream in Downloads.";
        std::remove(temp.c_str());
        return discard?"Recording discarded.":"Recording failed. Check HTTPS, MPEG-TS framing and available storage.";
    }
public:
    ~LiveRecording(){shutdown();}
    bool active()const{return running;}
    bool waiting()const{return running && countdown.load()!=0;}
    Text status()const{
        if(!running)return result.load();
        if(stop)return "Closing recording…";
        if(auto left=countdown.load())return "Starts in "+std::to_string(left)+" s  •  Keep the app open and console awake.";
        return "Recording  •  "+std::to_string(mib.load())+" MiB  •  Limit 4095 MiB";
    }
    void finish(bool cancel){if(cancel)discard=true;stop=true;}
    void shutdown(){finish(true);if(worker.joinable())worker.join();}
    bool begin(Text authority,Text path,Text dest,unsigned seconds,unsigned delay=0){
        PlzRecordWindow window{};
        if(running||!plz_record_plan(&window,std::time(nullptr),delay,seconds)||authority.empty()||authority.size()>255||
           authority.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")!=Text::npos||
           path.empty()||path.front()!='/'||path.size()>2048)return false;
        for(unsigned char c:path)if(c<=32||c>=127||c=='\\'||c=='#')return false;
        shutdown();discard=false;stop=false;running=true;mib=0;
        countdown=delay;
        worker=std::thread([this,authority,path,dest,window]{
            int phase;
            while((phase=plz_record_phase(&window,std::time(nullptr)))<0 && !stop){
                countdown=unsigned(-phase);
                std::this_thread::sleep_for(std::chrono::milliseconds(200));
            }
            countdown=0;
            if(stop)result="Recording cancelled.";
            else if(!phase)result="Recording window missed. Check the console clock.";
            else result=save(authority,path,dest,unsigned(phase));
            running=false;
        });
        return true;
    }
};
}
