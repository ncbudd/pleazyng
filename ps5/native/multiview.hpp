// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "audio.hpp"
#include "private_part.hpp"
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
        std::atomic<unsigned> version{0};
        unsigned drawn=0;
        std::mutex lock;
        std::vector<uint32_t> pixels;
        std::string url,agent;
        PartAccess access;
        int slot=0;
        struct Sound {
            AVCodecContext* ctx=nullptr;
            SwrContext* converter=nullptr;
            AVFrame* frame=av_frame_alloc();
            std::vector<int16_t> output;
            unsigned previous=0;
            int level=0;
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
                    if(made>0){
                        int peak=0;
                        for(int i=0;i<made*2;i+=8)peak=std::max(peak,std::abs(int(output[i])));
                        level=std::max(peak,level*8/10);
                        previewAudio.put(key,output.data(),size_t(made)*2);
                    }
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
            PrivatePart input(access,url,{interrupt,this});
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
                const AVInputFormat *demux=nullptr;
                if(access.get){
                    if(!input.attach(fmt) || av_probe_input_buffer2(fmt->pb,&demux,"",nullptr,0,0)<0 || !demux)return;
                    const std::string name=demux->name;
                    if(name!="mov,mp4,m4a,3gp,3g2,mj2" && name!="matroska,webm" && name!="mpegts" &&
                       name!="mpeg" && name!="avi" && name!="flac" && name!="mp3" && name!="ogg" &&
                       name!="wav" && name!="aac")return;
                    av_dict_set(&options,"protocol_whitelist","none",0);
                }
                if(avformat_open_input(&fmt,access.get?"":url.c_str(),demux,&options)<0 || avformat_find_stream_info(fmt,nullptr)<0)return;
                const AVCodec* decoder=nullptr;
                int index=av_find_best_stream(fmt,AVMEDIA_TYPE_VIDEO,-1,-1,&decoder,0);
                if(index<0 || !decoder || (fmt->streams[index]->disposition&AV_DISPOSITION_ATTACHED_PIC)){
                    // Audio-only streams must advance at presentation speed even
                    // when a different source is audible. Never decode cover art as video.
                    Sound music;
                    const int track=music.open(fmt,-1);
                    if(track<0)return;
                    AVStream *s=fmt->streams[track];
                    long long start=0,last=-1000;
                    int64_t fallback=0;
                    std::vector<uint32_t> cover(W*H,0xff17110eu);
                    while(!stop.load()){
                        expiry=now()+8000;
                        if(av_read_frame(fmt,packet)<0)break;
                        if(packet->stream_index==track){
                            auto pts=packet->pts==AV_NOPTS_VALUE?fallback:packet->pts;
                            auto ms=av_rescale_q(pts,s->time_base,AVRational{1,1000});
                            fallback=pts+std::max<int64_t>(1,packet->duration);
                            if(!start || start+ms-now()>1200 || now()-start-ms>1500)start=now()-ms;
                            while(!stop.load() && now()<start+ms)std::this_thread::sleep_for(std::chrono::milliseconds(4));
                            if(stop.load())break;
                            music.push(packet,slot);
                            if(now()-last>=75){
                                for(int y=0;y<H;y++){
                                    auto row=cover.data()+y*W;
                                    std::move(row+4,row+W,row);
                                    const int amplitude=previewAudio.token(slot)?music.level/160:0;
                                    auto ink=std::abs(y-H/2)<=std::min(H/2-5,amplitude+1)?0xfff2d782u:0xff17110eu;
                                    std::fill_n(row+W-4,4,ink);
                                }
                                std::lock_guard<std::mutex> guard(lock);
                                pixels=cover;present=true;last=now();++version;
                            }
                        }
                        av_packet_unref(packet);
                    }
                    return;
                }
                auto stream=fmt->streams[index];
                codec=avcodec_alloc_context3(decoder);
                if(!codec || avcodec_parameters_to_context(codec,stream->codecpar)<0)return;
                codec->thread_count=1;
                codec->max_pixels=1920*1088;
                if(avcodec_open2(codec,decoder,nullptr)<0)return;
                Sound sound;
                const int audio=sound.open(fmt,index);
                long long clockStart=0,last=-1000;
                auto rate=av_guess_frame_rate(fmt,stream,nullptr);
                AVRational cadence=rate.num>0 && rate.den>0?av_inv_q(rate):AVRational{1,30};
                int64_t fallback=0;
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
                        int64_t ms=stamp==AV_NOPTS_VALUE?fallback:av_rescale_q(stamp,stream->time_base,AVRational{1,1000});
                        if(ms< -864000000000LL || ms>864000000000LL)ms=fallback;
                        fallback=ms+std::clamp<int64_t>(av_rescale_q(1,cadence,AVRational{1,1000}),8,1000);
                        if(!clockStart || clockStart+ms-now()>1200 || now()-clockStart-ms>1500)clockStart=now()-ms;
                        while(!stop.load() && now()<clockStart+ms)std::this_thread::sleep_for(std::chrono::milliseconds(2));
                        // Follow the source cadence. Drop stale pictures while catching
                        // up instead of throttling every feed to a fixed preview rate.
                        if(stop.load() || now()-last<10 || now()-clockStart-ms>90){av_frame_unref(frame);continue;}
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
                            pixels.swap(buf);present=true;last=now();++version;
                            if(buf.empty())buf.resize(W*H);
                        }
                        av_frame_unref(frame);
                    }
                }
            };
            run();
            av_dict_free(&options);av_frame_free(&frame);av_packet_free(&packet);
            sws_freeContext(scaler);avcodec_free_context(&codec);avformat_close_input(&fmt);
            url.clear();agent.clear();access={};++version;done=true;
        }
        ~Feed(){stop=true;if(worker.joinable())worker.join();}
    };
    std::array<Feed,4> feeds;
    std::vector<uint32_t> buffer;
    bool painted=false;
    int count=0;
public:
    static constexpr int width=W*2,height=H*2;
    int focus=0,audible=0;
    bool floating=false,locked=false,muted=false;
    int corner=0;
    bool reading=false,editing=false;
    // A normalized origin and width keep a 16:9 stack in bounds at all
    // scales. A zero width uses the corner preset for the current pane count.
    struct Placement {float left=0,top=0,width=0;} placement;
    struct Stack {int x,y,w,h;};
    Stack stack()const{
        const int n=std::max(1,count-1);
        int limit=std::min(width/2,((height-24-6*(n-1))/n)*16/9);
        int w=placement.width>0?std::clamp(int(placement.width*width+.5f),width/5,limit):n==1?320:256;
        int h=w*9/16,total=n*h+(n-1)*6;
        if(placement.width<=0)return {corner&1?12:width-w-12,corner&2?12:height-total-12,w,h};
        return {std::clamp(int(placement.left*width+.5f),0,width-w),
                std::clamp(int(placement.top*height+.5f),0,height-total),w,h};
    }
    void adjust(int dx,int dy,int scale){
        auto box=stack();
        placement={float(box.x+dx*24)/width,float(box.y+dy*14)/height,float(box.w+scale*16)/width};
        box=stack();placement={float(box.x)/width,float(box.y)/height,float(box.w)/width};
        painted=false;
    }
    void sound(){
        if(!locked)audible=focus;
        if(active)previewAudio.select(muted?-1:audible);
        painted=false;
    }
    void lockAudio(){locked=!locked;audible=focus;muted=false;sound();}
    void mute(){muted=!muted;sound();}
    void cycle(){floating=!floating;editing=false;painted=false;}
    void shift(){corner=(corner+1)%4;placement={};painted=false;}
    void restore(int cursor,int audio,bool pin,bool silent){
        if(!active)return;
        focus=std::clamp(cursor,0,count-1);
        audible=std::clamp(audio,0,count-1);
        locked=pin;muted=silent;sound();
    }
    bool active=false;
    ~Mosaic(){close();}
    bool open(const std::vector<std::string>& sources,const std::vector<std::string>& agents={},bool game=false,
              const std::vector<PartAccess>& access={},bool book=false) {
        if(!access.empty() && sources.size()!=access.size())return false;
        if(!agents.empty() && sources.size()!=agents.size())return false;
        if(active || (book && game) || sources.empty() ||
           sources.size()+game+book<2 || sources.size()+game+book>4)return false;
        for(auto& f:feeds) if(f.worker.joinable() && !f.done.load())return false;
        for(auto& f:feeds) if(f.worker.joinable())f.worker.join();
        reading=book;editing=false;count=(int)sources.size()+game;focus=game?count-1:0;active=true;painted=false;
        locked=muted=false;sound();
        buffer.assign(width*height,0xff181410u);
        if(game){feeds[count-1].pixels.clear();feeds[count-1].present=false;}
        for(int i=0;i<(int)sources.size();++i){
            auto& f=feeds[i];
            f.access=access.empty()?PartAccess{}:access[i];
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
        f.present=true;painted=false;
    }
    void close(){if(active)previewAudio.select(-1);for(auto& f:feeds)f.stop=true;reading=editing=active=false;buffer.clear();}
    void move(int delta){
        if(!active || !count)return;
        focus=((focus+delta)%count+count)%count;
        if(!locked)sound();
        painted=false;
    }
    bool ready(int i)const{return i>=0 && i<count && feeds[i].present.load();}
    const uint32_t* draw(){
        if(!active)return nullptr;
        if(painted && std::none_of(feeds.begin(),feeds.begin()+count,
            [](const Feed& f){return f.drawn!=f.version.load();}))return buffer.data();
        painted=true;
        // Both layouts use the same decoder threads. Swapping the primary
        // pane, moving a floating stack or changing audio never restarts them.
        std::fill(buffer.begin(),buffer.end(),0xff0b0807u);
        auto paint=[&](int i,int x0,int y0,int w,int h){
            auto& f=feeds[i];std::lock_guard<std::mutex> guard(f.lock);
            f.drawn=f.version.load();
            const uint32_t border=i==focus?0xfffaf7f5u:0xff262321u;
            for(int y=0;y<h;++y){
                auto row=buffer.data()+(y0+y)*width+x0;
                if(f.pixels.empty())std::fill_n(row,w,f.done?0xff293368u:0xff271507u);
                else{
                    const auto from=f.pixels.data()+y*H/h*W;
                    if(w==W)std::copy_n(from,W,row);
                    else for(int x=0;x<w;x++)row[x]=from[x*W/w];
                }
                if(y<2 || y>=h-2)std::fill_n(row,w,border);
                else {std::fill_n(row,2,border);std::fill_n(row+w-2,2,border);}
                if(!muted && i==audible && y>=h-8 && y<h-3)std::fill_n(row+6,w/5,0xff8cebd2u);
            }
        };
        if(count==1 || floating){
            paint(focus,0,0,width,height);
            auto box=stack();
            for(int i=0;i<count;i++)if(i!=focus){
                paint(i,box.x,box.y,box.w,box.h);
                box.y+=box.h+6;
            }
        }else{
            for(int i=0;i<count;i++){
                int x=count==3 && i==2?W/2:(i%2)*W;
                int y=count==2?H/2:(i/2)*H;
                paint(i,x,y,W,H);
            }
        }
        return buffer.data();
    }
};
}
