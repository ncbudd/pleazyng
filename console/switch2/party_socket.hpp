// SPDX-License-Identifier: GPL-3.0-or-later
// One connection owner. Use the port's HTTPS trust store even if the media
// source disabled certificate checks. Only send HTTP/1.1 upgrades on this handle.
#pragma once
#include <curl/curl.h>
#include <atomic>
#include <chrono>
#include <cstring>
#include <cctype>
#include <deque>
#include <memory>
#include <string>
#include <pthread.h>
#include <mutex>
#ifdef __SWITCH__
#include <switch.h>
#include <mbedtls/md.h>
#include <mbedtls/base64.h>
#else
#include <openssl/evp.h>
#include <openssl/rand.h>
#endif

class PartySocket {
    using Text=std::string;
    using Clock=std::chrono::steady_clock;
    static constexpr size_t limit=65536;
    std::mutex lock;
    std::deque<Text> input,output;
    std::atomic<bool> stop{false},done{true},opened{false};
    CURL *client=nullptr;
    pthread_t worker{};
    bool running=false,continued=false;
    Text buffer,fragment,host,port,path;
    Clock::time_point last;

    static Text encode(const unsigned char *data,int n){
        unsigned char out[64]{};
#ifdef __SWITCH__
        size_t size=0;
        if(mbedtls_base64_encode(out,sizeof out,&size,data,n))return {};
#else
        int size=EVP_EncodeBlock(out,data,n);
#endif
        return Text(reinterpret_cast<char*>(out),size);
    }
    static int randomBytes(unsigned char *out,int n) {
#ifdef __SWITCH__
        randomGet(out,n);return 1;
#else
        return RAND_bytes(out,n);
#endif
    }
    static bool digestKey(const Text& input,unsigned char *out){
#ifdef __SWITCH__
        auto md=mbedtls_md_info_from_type(MBEDTLS_MD_SHA1);
        return md && !mbedtls_md(md,reinterpret_cast<const unsigned char*>(input.data()),input.size(),out);
#else
        unsigned n=0;
        return EVP_Digest(input.data(),input.size(),out,&n,EVP_sha1(),nullptr)==1 && n==20;
#endif
    }
    static void waitBriefly() {
#ifdef __SWITCH__
        svcSleepThread(8000000);
#else
        struct timespec ts={0,8000000};
        nanosleep(&ts,nullptr);
#endif
    }
    bool writeAll(const Text& data) {
        auto deadline=Clock::now()+std::chrono::seconds(3);
        for(size_t pos=0;pos<data.size();) {
            if(Clock::now()>=deadline)return false;
            size_t n=0;
            auto rc=curl_easy_send(client,data.data()+pos,data.size()-pos,&n);
            if(rc==CURLE_AGAIN){if(stop)return false;waitBriefly();continue;}
            if(rc!=CURLE_OK||!n)return false;
            pos+=n;
        }
        return true;
    }
    bool readSome() {
        char block[4096];
        size_t n=0;
        auto rc=curl_easy_recv(client,block,sizeof block,&n);
        if(rc==CURLE_AGAIN){waitBriefly();return true;}
        if(rc!=CURLE_OK||!n||buffer.size()+n>limit+sizeof block+10)return false;
        buffer.append(block,n);last=Clock::now();return true;
    }
    // Prepared from the same Upgrade and RFC 6455 parsing code as the PS5 client.
    #include "party_wire.inc"

    static int cancelled(void *ptr,curl_off_t,curl_off_t,curl_off_t,curl_off_t) {
        return static_cast<PartySocket*>(ptr)->stop.load()?1:0;
    }
    void run() {
        Text authority=port=="443"?host:host+":"+port;
        Text url="https://"+authority;
        if(!(client=curl_easy_init()))return;
        curl_easy_setopt(client,CURLOPT_URL,url.c_str());
        curl_easy_setopt(client,CURLOPT_PROXY,"");
        curl_easy_setopt(client,CURLOPT_HTTP_VERSION,CURL_HTTP_VERSION_1_1);
        curl_easy_setopt(client,CURLOPT_NOSIGNAL,1L);
        curl_easy_setopt(client,CURLOPT_CONNECT_ONLY,1L);
        curl_easy_setopt(client,CURLOPT_CONNECTTIMEOUT,7L);
        curl_easy_setopt(client,CURLOPT_TIMEOUT,10L);
        curl_easy_setopt(client,CURLOPT_SSL_VERIFYPEER,1L);
        curl_easy_setopt(client,CURLOPT_SSL_VERIFYHOST,2L);
        curl_easy_setopt(client,CURLOPT_XFERINFOFUNCTION,cancelled);
        curl_easy_setopt(client,CURLOPT_XFERINFODATA,this);
        curl_easy_setopt(client,CURLOPT_NOPROGRESS,0L);
#ifdef PLZ_RELAY_TEST
        curl_easy_setopt(client,CURLOPT_CAINFO,std::getenv("PLZ_TEST_CA"));
#endif
        if(curl_easy_perform(client)!=CURLE_OK||stop||!upgrade(authority,path))return;
        opened=true;
        while(process()) {
            std::deque<Text> batch;
            bool finish;
            {
                std::lock_guard<std::mutex> guard(lock);
                batch.swap(output);finish=stop;
            }
            for(auto& msg:batch)if(!frame(1,msg))return;
            if(finish){frame(8,Text("\x03\xe8",2));return;}
            if(!readSome()||Clock::now()-last>std::chrono::seconds(16))return;
        }
    }
    static void *entry(void *ptr) {
        auto& self=*static_cast<PartySocket*>(ptr);
        self.run();
        if(self.client)curl_easy_cleanup(self.client);
        self.client=nullptr;self.done=true;
        return nullptr;
    }
public:
    ~PartySocket(){shutdown();}
    bool ready()const{return opened&&!done;}
    bool finished()const{return done;}
    void closeSoon(){stop=true;}
    void shutdown(){closeSoon();if(running)pthread_join(worker,nullptr);running=false;}
    bool open(Text h,Text p,Text prefix) {
        if(!done)return false;
        shutdown();input.clear();output.clear();buffer.clear();fragment.clear();
        host=std::move(h);port=std::move(p);path=std::move(prefix);continued=false;
        stop=false;opened=false;done=false;
        if(pthread_create(&worker,nullptr,entry,this)!=0){done=true;return false;}
        return running=true;
    }
    bool send(const Text& s) {
        std::lock_guard<std::mutex> guard(lock);
        if(stop||done||s.size()>=limit||output.size()>=32)return false;
        output.push_back(s);return true;
    }
    std::deque<Text> drain() {
        std::lock_guard<std::mutex> guard(lock);
        std::deque<Text> batch;
        batch.swap(input);return batch;
    }
};
