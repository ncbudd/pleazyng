// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "audio.hpp"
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
#include <libswresample/swresample.h>
}
namespace plz {
// Independent previews. Fullscreen promotion returns playback to the
// regular controller, preserving its audio, subtitle and display pipeline.
class Mosaic {
    using Clock=std::chrono::steady_clock;
    static constexpr int W=480,H=270;
    struct Feed {
        std::atomic<bool> stop{false}, done{false}, present{false};
        std::atomic<long long> expiry{0};
        std::mutex lock;
        std::vector<uint32_t> pixels;
        std::string url,agent;
        int slot=0;
        struct Sound {
            AVCodecContext* ctx=nullptr;
            SwrContext* converter=nullptr;
            AVFrame* frame=av_frame_alloc();
            std::vector<int16_t> output;
            unsigned previous=0;
            ~Sound(){
                swr_free(&converter);avcodec_free_context(&ctx);av_frame_free(&frame);
            }
            int open(AVFormatContext* format,int video){
                const AVCodec* decoder=nullptr;
                int id=av_find_best_stream(format,AVMEDIA_TYPE_AUDIO,-1,video,&decoder,0);
                if(id<0 || !decoder || !frame)return -1;
                ctx=avcodec_alloc_context3(decoder);
                if(!ctx || avcodec_parameters_to_context(ctx,format->streams[id]->codecpar)<0)return -1;
                ctx->thread_count=1;
                return avcodec_open2(ctx,decoder,nullptr)<0?-1:id;
            }
            void push(const AVPacket* packet,int index){
                auto key=previewAudio.token(index);
                if(!key)return;
                if(previous!=key){
                    avcodec_flush_buffers(ctx);swr_free(&converter);previous=key;
                }
                if(avcodec_send_packet(ctx,packet)<0)return;
                while(avcodec_receive_frame(ctx,frame)==0){
                    if(frame->sample_rate<8000 || frame->sample_rate>384000 || frame->ch_layout.nb_channels<1 ||
                       frame->ch_layout.nb_channels>16 || frame->nb_samples>65536)continue;
                    if(!converter){
                        AVChannelLayout stereo=AV_CHANNEL_LAYOUT_STEREO;
                        if(swr_alloc_set_opts2(&converter,&stereo,AV_SAMPLE_FMT_S16,48000,&frame->ch_layout,
                            (AVSampleFormat)frame->format,frame->sample_rate,0,nullptr)<0 || swr_init(converter)<0){
                            swr_free(&converter);return;
                        }
                        output.resize(24000);
                    }
                    uint8_t* dst=reinterpret_cast<uint8_t*>(output.data());
                    int made=swr_convert(converter,&dst,(int)output.size()/2,
                        const_cast<const uint8_t**>(frame->extended_data),frame->nb_samples);
                    if(made>0)previewAudio.put(key,output.data(),size_t(made)*2);
                }
            }
        };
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
                if(!agent.empty())av_dict_set(&options,"user_agent",agent.c_str(),0);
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
                Sound sound;
                const int audio=sound.open(fmt,index);
                long long clockStart=0,last=-1000;
                std::vector<uint32_t> buf(W*H);
                while(!stop.load()){
                    expiry=now()+8000;
                    if(av_read_frame(fmt,packet)<0)break;
                    if(packet->stream_index==audio)sound.push(packet,slot);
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
            url.clear();agent.clear();done=true;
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
    bool open(const std::vector<std::string>& sources,const std::vector<std::string>& agents={},bool game=false) {
        if(!agents.empty() && sources.size()!=agents.size())return false;
        if(active || sources.size()+game<2 || sources.size()+game>4)return false;
        for(auto& f:feeds) if(f.worker.joinable() && !f.done.load())return false;
        for(auto& f:feeds) if(f.worker.joinable())f.worker.join();
        count=(int)sources.size()+game;focus=game?count-1:0;active=true;next=0;
        previewAudio.select(focus);
        buffer.assign(width*height,0xff181410u);
        if(game){feeds[count-1].pixels.clear();feeds[count-1].present=false;}
        for(int i=0;i<(int)sources.size();++i){
            auto& f=feeds[i];
            f.pixels.clear();f.url=sources[i];f.agent=agents.empty()?"":agents[i];f.slot=i;f.stop=false;f.present=false;f.done=false;
            f.worker=std::thread(&Feed::decode,&f);
        }
        return true;
    }
    void gameFrame(const uint32_t* src,int w,int h){
        if(!active || !src || w<=0 || h<=0)return;
        auto& f=feeds[count-1];
        std::lock_guard<std::mutex> guard(f.lock);
        f.pixels.resize(W*H);
        for(int y=0;y<H;y++)for(int x=0;x<W;x++)f.pixels[y*W+x]=src[(y*h/H)*w+x*w/W];
        f.present=true;next=0;
    }
    void close(){if(active)previewAudio.select(-1);for(auto& f:feeds)f.stop=true;active=false;buffer.clear();}
    void move(int delta){focus=(focus+count+delta)%count;previewAudio.select(focus);next=0;}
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
