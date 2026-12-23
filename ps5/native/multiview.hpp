// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <atomic>
#include <array>
#include <chrono>
#include <thread>
#include <mutex>
#include <string>
#include <vector>
#include <algorithm>
#include <memory>
extern "C" {
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
}
namespace plz {
// Independent, silent previews. Fullscreen promotion returns playback to the
// regular controller, preserving its audio, subtitle and display pipeline.
class Mosaic {
    using Clock=std::chrono::steady_clock;
    static constexpr int W=480,H=270;
    struct Feed {
        std::atomic<bool> stop{false}, done{false}, present{false};
        std::atomic<long long> expiry{0};
        std::mutex lock;
        std::vector<uint32_t> pixels;
        std::string url;
        std::thread worker;
        static long long now(){
            return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch()).count();
        }
        static int interrupt(void* ptr) {
            Feed* f=static_cast<Feed*>(ptr);
            return f->stop.load() || now()>f->expiry.load();
        }
        void decode(){
            AVFormatContext* fmt=avformat_alloc_context();
            AVCodecContext* codec=nullptr;
            SwsContext* scaler=nullptr;
            AVFrame* frame=av_frame_alloc();
            AVPacket* packet=av_packet_alloc();
            AVDictionary* options=nullptr;
            const bool local=url.size() && url[0]=='/';
            auto run=[&] {
                if(!fmt || !frame || !packet)return;
                fmt->interrupt_callback={interrupt,this};
                expiry=now()+12000;
                av_dict_set(&options,"protocol_whitelist",local?"file":"https,http,tls,tcp,crypto",0);
                av_dict_set(&options,"rw_timeout","4000000",0);
                if(url.rfind("https://",0)==0){
                    av_dict_set(&options,"tls_verify","1",0);
                    av_dict_set(&options,"ca_file","/app0/assets/certs/cacert.pem",0);
                }
                if(avformat_open_input(&fmt,url.c_str(),nullptr,&options)<0 || avformat_find_stream_info(fmt,nullptr)<0)return;
                const AVCodec* decoder=nullptr;
                int index=av_find_best_stream(fmt,AVMEDIA_TYPE_VIDEO,-1,-1,&decoder,0);
                if(index<0 || !decoder)return;
                auto stream=fmt->streams[index];
                codec=avcodec_alloc_context3(decoder);
                if(!codec || avcodec_parameters_to_context(codec,stream->codecpar)<0)return;
                codec->thread_count=1;
                codec->max_pixels=1920*1088;
                if(avcodec_open2(codec,decoder,nullptr)<0)return;
                long long clockStart=0,last=-1000;
                std::vector<uint32_t> buf(W*H);
                while(!stop.load()){
                    expiry=now()+8000;
                    if(av_read_frame(fmt,packet)<0)break;
                    int ret=packet->stream_index==index ? avcodec_send_packet(codec,packet) : -1;
                    av_packet_unref(packet);
                    if(ret<0)continue;
                    while(!stop.load() && avcodec_receive_frame(codec,frame)==0){
                        if(frame->width<1 || frame->height<1 || frame->width>1920 || frame->height>1088)return;
                        auto stamp=frame->best_effort_timestamp;
                        if(stamp!=AV_NOPTS_VALUE){
                            auto ms=av_rescale_q(stamp,stream->time_base,AVRational{1,1000});
                            if(!clockStart || clockStart+ms-now()>1200 || now()-clockStart-ms>1500)clockStart=now()-ms;
                            while(!stop.load() && now()<clockStart+ms)std::this_thread::sleep_for(std::chrono::milliseconds(4));
                        }
                        if(now()-last<75){av_frame_unref(frame);continue;}
                        int w=std::max(1,std::min(W,H*frame->width/frame->height));
                        int h=std::max(1,std::min(H,W*frame->height/frame->width));
                        scaler=sws_getCachedContext(scaler,frame->width,frame->height,(AVPixelFormat)frame->format,
                                w,h,AV_PIX_FMT_RGBA,SWS_FAST_BILINEAR,nullptr,nullptr,nullptr);
                        if(!scaler)return;
                        std::fill(buf.begin(),buf.end(),0xff000000u);
                        uint8_t* dest[]={reinterpret_cast<uint8_t*>(buf.data()+(H-h)/2*W+(W-w)/2),nullptr,nullptr,nullptr};
                        int pitch[]={W*4,0,0,0};
                        if(sws_scale(scaler,frame->data,frame->linesize,0,frame->height,dest,pitch)>0){
                            std::lock_guard<std::mutex> guard(lock);
                            pixels=buf;present=true;last=now();
                        }
                        av_frame_unref(frame);
                    }
                }
            };
            run();
            av_dict_free(&options);av_frame_free(&frame);av_packet_free(&packet);
            sws_freeContext(scaler);avcodec_free_context(&codec);avformat_close_input(&fmt);
            done=true;
        }
        ~Feed(){stop=true;if(worker.joinable())worker.join();}
    };
    std::array<Feed,4> feeds;
    std::vector<uint32_t> buffer;
    long long next=0;
    int count=0;
public:
    static constexpr int width=W*2,height=H*2;
    int focus=0;
    bool active=false;
    ~Mosaic(){close();}
    bool open(const std::vector<std::string>& sources) {
        if(active || sources.size()<2 || sources.size()>4)return false;
        for(auto& f:feeds) if(f.worker.joinable() && !f.done.load())return false;
        for(auto& f:feeds) if(f.worker.joinable())f.worker.join();
        count=(int)sources.size();focus=0;active=true;next=0;
        buffer.assign(width*height,0xff181410u);
        for(int i=0;i<count;++i){
            auto& f=feeds[i];
            f.pixels.clear();f.url=sources[i];f.stop=false;f.present=false;f.done=false;
            f.worker=std::thread(&Feed::decode,&f);
        }
        return true;
    }
    void close(){for(auto& f:feeds)f.stop=true;active=false;buffer.clear();}
    void move(int delta){focus=(focus+count+delta)%count;next=0;}
    bool ready(int i)const{return i>=0 && i<count && feeds[i].present.load();}
    const uint32_t* draw(){
        if(!active)return nullptr;
        if(Feed::now()<next)return buffer.data();
        next=Feed::now()+80;
        for(int i=0;i<count;++i) {
            auto& f=feeds[i];std::lock_guard<std::mutex> guard(f.lock);
            for(int y=0;y<H;++y) {
                auto row=buffer.data()+((i/2)*H+y)*width+(i%2)*W;
                if(f.pixels.empty())std::fill_n(row,W,f.done?0xff293368u:0xff271507u);
                else std::copy_n(f.pixels.data()+y*W,W,row);
                uint32_t border=i==focus ? 0xffced656u:0xff141414u;
                if(y<3||y>=H-3)std::fill_n(row,W,border);
                else {std::fill_n(row,3,border);std::fill_n(row+W-3,3,border);}
            }
        }
        return buffer.data();
    }
};
}
