// SPDX-License-Identifier: GPL-3.0-or-later
// Compile the generated Switch 2 submission path with a fake service and
// real FFmpeg bitstream filter, packet references and fallback decoder.
#include <assert.h>
#include <pthread.h>
#include <stdbool.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavcodec/bsf.h>

typedef uint64_t u64;
typedef int64_t s64;
typedef unsigned u32, Result, ViddecCodec, GsvDecodeImagePreference;
typedef struct { unsigned type; } Descriptor;
typedef struct { unsigned pool; void *backing; u64 backing_size; Descriptor descriptor; } VideoDecoderImage;
typedef struct {
    unsigned gsv_initialized, nv_initialized, sync_open, viddec_initialized, decoder_open;
    unsigned sync, decoder, tiling, image_count, started;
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
#define R_FAILED(r) ((r)!=0)
#define R_SUCCEEDED(r) ((r)==0)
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
    int64_t submitted_max_ns, frame_ns, previous;
} Video;
static int sent;
#define videoDecoderSubmit(d,b,n,t,l,timeout) (++sent, failure==3 && sent>=3 ? 1u : failure==4 ? 2u : 0u)
#define interrupted(v) false
#define fail(v,m) do {fprintf(stderr,"%s\n",m); abort();} while(0)
static bool takeFrames(Video *v, u64 timeout){
    (void)timeout;
    if (!failure && sent && v->hevc.pending) {
        plzHevcClear(&v->hevc);
        v->hevc.pending=false;
    }
    return true;
}
static void drain(Video *v){
    int rc;
    while((rc=avcodec_receive_frame(v->software,v->software_frame))==0){
        assert(!v->frames || v->software_frame->pts>v->previous);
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
    Result rc=plzHevcOpen(&v.decoder,&cfg,&v.hevc);
    if(failure==1 || failure==2) assert(rc && !reserved && !v.hevc.pending);
    else {
        assert(!rc && reserved && v.decoder.started);
        v.decoder_open=true;
        AVPacket *pkt=av_packet_alloc();
        sent=0;
        int count=0;
        while(av_read_frame(v.fmt,pkt)>=0){
            assert(!av_bsf_send_packet(v.bsf,pkt));
            assert(!av_bsf_receive_packet(v.bsf,pkt));
            assert(submit(&v,pkt,++count==32));
            av_packet_unref(pkt);
        }
        assert(count==32 && !v.hevc.pending && !v.hevc.count);
        if(!failure){assert(sent==32 && !v.software);videoDecoderClose(&v.decoder);}
        else assert(v.frames==32 && v.retried_hevc && !v.decoder_open && !reserved);
        av_packet_free(&pkt);
        plzHevcRelease(&v.hevc);
    }
    assert(!reserved);
    avcodec_free_context(&v.software);
    av_frame_free(&v.software_frame);
    av_bsf_free(&v.bsf);
    avformat_close_input(&v.fmt);
    pthread_mutex_destroy(&v.lock);
}
int main(int argc,char **argv){
    assert(argc==2);
    for(failure=0;failure<=5;++failure) run(argv[1]);
    puts("HEVC service simulation: admission, rejection, partial setup, refusal, timeout and no-output replay passed");
}
