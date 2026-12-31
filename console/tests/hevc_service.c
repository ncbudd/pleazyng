// SPDX-License-Identifier: GPL-3.0-or-later
// Compile the generated Switch 2 submission path with a fake service and
// real FFmpeg bitstream filter, packet references and fallback decoder.
#include <assert.h>
#include <pthread.h>
#include <stdbool.h>
#include <libavformat/avformat.h>
#include <libavutil/adler32.h>
#include <libavcodec/avcodec.h>
#include <libavcodec/bsf.h>

typedef uint64_t u64;
typedef int64_t s64;
typedef unsigned u32, Result, ViddecCodec, GsvDecodeImagePreference;
typedef unsigned char u8;
typedef struct { unsigned type; } Descriptor;
typedef struct { unsigned session; } TipcService;
typedef unsigned Handle;
typedef struct { TipcService s; unsigned initialized; } ViddecDecoder;
typedef struct { unsigned pool; void *backing; u64 backing_size; Descriptor descriptor; } VideoDecoderImage;
typedef struct {
    unsigned gsv_initialized, nv_initialized, sync_open, viddec_initialized, decoder_open;
    unsigned sync, tiling, image_count, started;
    ViddecDecoder decoder;
    VideoDecoderImage images[4];
    void *work;
    u64 work_size;
} VideoDecoder;
typedef struct {
    unsigned codec, input_format, output_format, output_mode, width, height, frame_rate, max_input_size, max_sample_size;
    const void *codec_config;
    size_t codec_config_size;
} VideoDecoderConfig, ViddecDecoderConfig;

#define VIDEO_DECODER_DEFAULT_IMAGES 4
#define VIDEO_DECODER_MAX_FRAME_RATE 60
#define VIDEO_DECODER_PIXEL_RATE 248832000ull
#define MAKERESULT(m,n) 1u
#define LibnxError_NotInitialized 0
#define LibnxError_BadInput 1
#define LibnxError_OutOfMemory 2
#define R_FAILED(r) ((r)!=0)
#define R_SUCCEEDED(r) ((r)==0)
#define INVALID_HANDLE 0xffffffffu
#define InfoType_ProgramId 0
#define CUR_PROCESS_HANDLE 0
#define SfOutHandleAttr_HipcMove 0
#define gsvCheckVideoDecoderAccess() 0xdeadu
#define gsvReleaseVideoDecoderAccess() ((void)0)
#define gsvGetServiceSession() ((TipcService*)0)
#define gsvExit() ((void)0)
#define VIDDEC_LIBRARY_VERSION 0x0000000300030000ull
#define gsvOpenVideoDecoderCreator(flag,ver,out) 0xdeadu
#define appletGetAppletResourceUserId() 0ull
#define svcGetInfo(...) ((void)0)
#define tipcDispatchIn(...) 0xdeadu
#define tipcDispatch(...) 0xdeadu
#define tipcCreate(s,h) do { (void)(s); (void)(h); } while(0)
#define tipcClose(s) do { (void)(s); } while(0)
#define viddecExit() ((void)0)
#define viddecDecoderClose(d) ((void)(d))
#define ViddecTilingMode_PitchLinear 1
#define ViddecOutputFormat_Nv12 3
#define GsvCpuImageType_Nv12PitchLinear 10
#define GsvCpuImageType_Nv12PitchLinearAlt 20
#define gsvInitialize() 0
#define nvInitialize() 0
#define gsvOpenSync(s) 0
#define viddecInitialize() 0
#define viddecOpenDecoder(d) 0
#define viddecMakeImagePreference(p,w,h,f,t) (*(p)=1,0)
#define viddecGetImagePoolSize(p,n,s,a) (assert(*(p)),*(s)=4096,*(a)=4096,0)
#define armDCacheFlush(p,n) ((void)0)
#define viddecImagePoolCreate(pool,p,n,b,s) (*(pool)=1,0)
#define viddecImagePoolGetImageId(pool,i) (*(pool))
#define gsvGetCpuImageDescriptor(id,d) (assert(id), (d)->type=10,0)
#define viddecDecoderRegisterImage(d,i,id) (failure==2 && (i)==2)
#define viddecDecoderStart(d) 0
#define viddecDecoderInitialize(d,c,p,n,e,s) (assert((c)->codec==2 && (c)->output_format==3 && (s)>5),failure==1)
#define KERNELRESULT(x) 2u
#define VIDDEC_RESULT_SUBMIT_BUSY 3u
#define SUBMIT_TIMEOUT_NS 1000
#define SUBMIT_TRIES 4
#define DEFAULT_FRAME_NS 41666667ll
#define T(s) (s)
#define codecName(id) "HEVC"
#define swframeThreads(n) 1
static int failure;
static u64 reserved;
static int plz_video_reserve(u64 n){assert(!reserved);reserved=n;return 1;}
static void plz_video_release(u64 n){assert(n==reserved);reserved=0;}
static void videoDecoderClose(VideoDecoder *d){
    for(unsigned i=0;i<d->image_count;i++) free(d->images[i].backing);
    free(d->work);
    *d=(VideoDecoder){0};
}
// Avoid charging the simulated service for an actual console work buffer.
static void *smallAlloc(size_t a,size_t n){return aligned_alloc(a,n>4096?4096:n);}
#define aligned_alloc smallAlloc
#include "hevc_service.h"
#undef aligned_alloc

typedef struct {
    VideoDecoder decoder;
    PlzHevcTrial hevc;
    pthread_mutex_t lock;
    AVFormatContext *fmt;
    AVBSFContext *bsf;
    AVCodecContext *software;
    AVFrame *software_frame;
    AVRational time_base;
    int stream, max_threads, frames;
    bool decoder_open, retried_hevc;
    char description[96], retry_description[96], error[128];
    int64_t submitted_max_ns, frame_ns, previous, skip_until_ns;
} Video;
static int sent, delivered, outstanding, stale;
static u64 clock_ns;
typedef struct { int64_t timestamp_ns; } VideoFrame;
typedef struct { int64_t pts_ns; } Slot;
static Slot slot;
#define TAIL_TIMEOUT_NS 1000
#define interrupted(v) false
#define fail(v,m) do {fprintf(stderr,"%s\n",m); abort();} while(0)
#define armGetSystemTick() clock_ns
#define armTicksToNs(t) (t)
#define videoDecoderReleaseFrame(d,f) do { assert(outstanding==1); outstanding=0; } while(0)
#define videoDecoderCopyFrame(d,f,y,w,u,p) (failure==8 && delivered==20)
#define takeSoftwareFrames(v) true
#define waitForSlot(v) (&slot)
static int64_t frameTime(int n){
    return av_rescale_q(n,(AVRational){1,24},(AVRational){1,1000000000});
}
static Result sendPacket(void){
    ++sent;
    if((failure==3 && sent>=3) || (failure==6 && sent==24)) return 1;
    if(failure==4 || (failure==7 && sent>=25)) return 2;
    return 0;
}
#define videoDecoderSubmit(d,b,n,t,l,timeout) sendPacket()
static Result videoDecoderGetFrame(VideoDecoder *d,VideoFrame *f,u64 timeout){
    assert(d->started && !outstanding);
    if(failure==23 && sent==30){
        assert(++stale<=PLZ_HEVC_TRIAL_PACKETS+1);
        outstanding=1;
        f->timestamp_ns=frameTime(20);
        return 0;
    }
    if(failure==22 && sent==30){
        assert(++stale<=PLZ_HEVC_TRIAL_PACKETS);
        outstanding=1;
        f->timestamp_ns=frameTime(63);
        return 0;
    }
    if(failure==19 && !sent && !stale){
        // A decoder can return an old zero timestamp before the first submit.
        stale=outstanding=1;
        f->timestamp_ns=0;
        return 0;
    }
    if((failure==18 || failure==21) && sent==64){
        // Delayed drain. All waits combined must fit the original timeout.
        assert(timeout<=TAIL_TIMEOUT_NS-clock_ns);
        if(delivered==64)assert(timeout==0);
        if(!timeout)return 2;
        u64 delay=failure==18?100:400;
        if(timeout<delay){clock_ns+=timeout;return 2;}
        clock_ns+=delay;
    }
    // Model reordering by holding four pictures until the end-of-stream drain.
    int ready=sent==64 && failure!=10 ? sent : sent-4;
    if(failure==5 || (failure==9 && delivered==21) || delivered>=ready) return 2;
    // Simulate successful service calls with missing or repeated output.
    // Picture 32 starts a new GOP, so dropping 31 tests history retention.
    if((failure==12 && delivered==31) || (failure==13 && delivered==51) ||
       (failure==14 && delivered==62) || (failure==16 && delivered==0) ||
       (failure==17 && delivered==40))++delivered;
    outstanding=1;
    f->timestamp_ns=frameTime(failure==15 && delivered==23 ? 22 : delivered);
    if(failure==20 && delivered==23)--f->timestamp_ns;
    ++delivered;
    return 0;
}
static bool commitSlot(Video *v,double ms){
    (void)ms;
    assert(sent>0 && slot.pts_ns==frameTime(v->frames));
    ++v->frames;
    return true;
}
// Reference pictures come from an uninterrupted MP4 decode. Compare
// the active bytes of each plane, ignoring allocator-specific strides.
static AVAdler reference[64][3];
static void checkPicture(Video *v){
    const AVFrame *f=v->software_frame;
    assert(v->frames<64 && f->format==AV_PIX_FMT_YUV420P);
    for(int c=0;c<3;c++){
        AVAdler sum=1;
        for(int y=0;y<(f->height>>!!c);y++)
            sum=av_adler32_update(sum,f->data[c]+y*f->linesize[c],f->width>>!!c);
        if(failure<0)reference[v->frames][c]=sum;
        else assert(sum==reference[v->frames][c]);
    }
}
static void drain(Video *v){
    int rc;
    while((rc=avcodec_receive_frame(v->software,v->software_frame))==0){
        int64_t pts=av_rescale_q(v->software_frame->pts,v->time_base,(AVRational){1,1000000000});
        if(pts<v->skip_until_ns){
            av_frame_unref(v->software_frame);
            continue;
        }
        assert(pts==frameTime(v->frames));
        assert(!v->frames || v->software_frame->pts>v->previous);
        checkPicture(v);
        v->previous=v->software_frame->pts;
        ++v->frames;
        av_frame_unref(v->software_frame);
    }
    assert(rc==AVERROR(EAGAIN) || rc==AVERROR_EOF);
}
static bool submitSoftware(Video *v,const AVPacket *p,bool last){
    assert(avcodec_send_packet(v->software,p)==0);
    drain(v);
    if(last){assert(avcodec_send_packet(v->software,NULL)==0);drain(v);}
    return true;
}
#include "hevc_trial.inc"

static void run(const char *file){
    Video v={.lock=PTHREAD_MUTEX_INITIALIZER};
    assert(!avformat_open_input(&v.fmt,file,NULL,NULL));
    assert(avformat_find_stream_info(v.fmt,NULL)>=0);
    AVStream *st=v.fmt->streams[0];
    AVCodecParameters *p=st->codecpar;
    assert(plzHevcEligible(p,24,0) && !plzHevcEligible(p,24,7) && !plzHevcEligible(p,61,0));
    AVCodecParameters wide=*p;
    wide.format=AV_PIX_FMT_YUV420P10LE;
    assert(!plzHevcEligible(&wide,24,0));
    assert(!av_bsf_alloc(av_bsf_get_by_name("hevc_mp4toannexb"),&v.bsf));
    assert(!avcodec_parameters_copy(v.bsf->par_in,p));
    v.time_base=v.bsf->time_base_in=st->time_base;
    assert(!av_bsf_init(v.bsf));
    VideoDecoderConfig cfg={.width=p->width,.height=p->height,.frame_rate=24,
        .codec_config=v.bsf->par_out->extradata,.codec_config_size=v.bsf->par_out->extradata_size};
    v.hevc.fps=24;
    if(failure<0){
        assert(openSoftware(&v,st,24,v.error,sizeof(v.error)));
        AVPacket *pkt=av_packet_alloc();
        int n=0;
        assert(pkt);
        while(av_read_frame(v.fmt,pkt)>=0){
            assert(submitSoftware(&v,pkt,++n==64));
            av_packet_unref(pkt);
        }
        assert(n==64 && v.frames==64);
        av_packet_free(&pkt);
    }else{
        Result rc=plzHevcOpen(&v.decoder,&cfg,&v.hevc);
        if(failure==1 || failure==2) assert(rc && !reserved && !v.hevc.pending);
        else {
            assert(!rc && reserved && v.decoder.started);
            v.decoder_open=true;
            AVPacket *pkt=av_packet_alloc();
            sent=delivered=stale=0;
            clock_ns=0;
            if(failure==11 || failure==13 || failure==17 || failure==23){
                v.skip_until_ns=frameTime(40);
                v.frames=40; // First expected presentation timestamp after seek.
            }
            int count=0;
            while(av_read_frame(v.fmt,pkt)>=0){
                assert(!av_bsf_send_packet(v.bsf,pkt));
                assert(!av_bsf_receive_packet(v.bsf,pkt));
                assert(submit(&v,pkt,++count==64));
                av_packet_unref(pkt);
            }
            assert(count==64 && finish(&v,true) && v.frames==64 && !outstanding);
            if(failure==18)assert(clock_ns==500);
            if(failure==19)assert(stale);
            if(failure==22)assert(stale==PLZ_HEVC_TRIAL_PACKETS);
            if(failure==23)assert(stale==PLZ_HEVC_TRIAL_PACKETS+1);
            if(failure==21)assert(clock_ns==TAIL_TIMEOUT_NS);
            if(!failure || failure==11 || failure==18 || failure==19){
                assert(sent==64 && !v.software && !v.hevc.pending);
                assert(v.hevc.count==16 && v.hevc.packets[0]->flags&AV_PKT_FLAG_KEY);
                plzHevcClear(&v.hevc);
                assert(!v.hevc.bytes && !v.hevc.count && v.hevc.pending && !v.hevc.since_output);
                videoDecoderClose(&v.decoder);
            }else{
                if(failure==16) assert(v.skip_until_ns==0);
                else if(failure==17 || failure==23) assert(v.skip_until_ns==frameTime(40));
                else if(failure>=6) assert(v.skip_until_ns>frameTime(16));
                assert(v.retried_hevc && !v.decoder_open && !reserved && !v.hevc.count);
            }
            av_packet_free(&pkt);
            plzHevcRelease(&v.hevc);
        }
    }
    assert(!reserved);
    avcodec_free_context(&v.software);
    av_frame_free(&v.software_frame);
    av_bsf_free(&v.bsf);
    avformat_close_input(&v.fmt);
    pthread_mutex_destroy(&v.lock);
}
static void checkHistoryLimits(void){
    PlzHevcTrial trial={0};
    AVPacket *pkt=av_packet_alloc();
    assert(pkt && av_new_packet(pkt,1)==0);
    AVRational tb={1,24};
    trial.pending=true;
    pkt->pts=4;
    assert(plzHevcHold(&trial,pkt));
    // No assumed frame interval. Gaps without an expected picture are valid.
    assert(!plzHevcMissedPicture(&trial,frameTime(4),0,tb));
    pkt->pts=8;
    assert(plzHevcHold(&trial,pkt));
    assert(plzHevcMissedPicture(&trial,frameTime(8),0,tb));
    assert(!plzHevcMissedPicture(&trial,frameTime(8),frameTime(5),tb));
    trial.packets[0]->flags|=AV_PKT_FLAG_DISCARD;
    assert(!plzHevcMissedPicture(&trial,frameTime(8),0,tb));
    plzHevcClear(&trial);
    pkt->pts=AV_NOPTS_VALUE;
    pkt->dts=8;
    assert(plzHevcHold(&trial,pkt));
    assert(!plzHevcMissedPicture(&trial,frameTime(8),0,tb));
    assert(plzHevcMissedPicture(&trial,frameTime(7),0,tb));
    plzHevcClear(&trial);
    for(unsigned i=0;i<PLZ_HEVC_HISTORY;++i){
        assert(plzHevcHold(&trial,pkt));
        plzHevcCopied(&trial,frameTime(i),(AVRational){1,24});
    }
    assert(!plzHevcHold(&trial,pkt) && trial.bytes==PLZ_HEVC_HISTORY);
    plzHevcClear(&trial);
    av_packet_unref(pkt);
    assert(av_new_packet(pkt,PLZ_HEVC_REPLAY)==0 && plzHevcHold(&trial,pkt));
    av_shrink_packet(pkt,1);
    assert(!plzHevcHold(&trial,pkt) && trial.count==1 && trial.bytes==PLZ_HEVC_REPLAY);
    av_packet_free(&pkt);
    plzHevcClear(&trial);
}
int main(int argc,char **argv){
    checkHistoryLimits();
    assert(argc==2);
    for(failure=-1;failure<=23;++failure) run(argv[1]);
    puts("HEVC service simulation: startup, midstream refusal, timeout, copy failure, stall, missing and repeated pictures, seek, stale output and bounded delayed drain passed with matching YUV checksums");
}
