// SPDX-License-Identifier: GPL-3.0-or-later
// The fixture is one second of a white box on black, 96x64 SDR BT.709,
// 24 fps H.264 with two keyframes, silent and tone AAC tracks, and SubRip.
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Web.Http.h>
#include <winrt/Windows.Web.Http.Headers.h>
#include <winrt/Windows.Media.Core.h>
#include <d3d11.h>
#include <mfapi.h>
#include <mfobjects.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <deque>
#include <fstream>
#include "Feeds.h"
#include "DvrPlan.h"
#include "Room.h"
#include <memory>
#include <vector>

using namespace winrt;
using namespace Windows::Foundation;
using namespace Windows::Web::Http;
using S=std::wstring;
#include "Embedded.h"

int main() {
    using namespace embedded;
    try {
        init_apartment(apartment_type::multi_threaded);
        check_hresult(MFStartup(MF_VERSION));
        Uri base(L"https://example.org/stream/index.m3u");
        auto channels=feeds::parse(base,L"#EXTM3U\n#EXTINF:-1 group-title=\"News, Sports\",Sports\nmatch.ts\nhttp://other.example.org/test\n");
        require(channels.size()==1&&channels.front().title==L"Sports"&&channels.front().url==L"https://example.org/stream/match.ts");
        require(feeds::parse(base,L"#EXTM3U\n#EXT-X-TARGETDURATION:4\npart.ts").empty());
        auto podcasts=feeds::parse(base,L"<rss><channel><item><title>Test</title><enclosure url='test.mp3'/></item></channel></rss>");
        require(podcasts.size()==1&&podcasts.front().audio&&podcasts.front().title==L"Test");
        auto atom=feeds::parse(base,LR"(<feed xmlns="http://www.w3.org/2005/Atom">
            <entry><title>News</title><link rel="alternate" href="index.html"/>
              <link rel="enclosure" type="audio/mpeg" href="audio.mp3"/></entry>
            <entry><link rel="enclosure" type="video/mp4" href="/video.mp4"/></entry>
            <entry><link rel="enclosure" href="http://example.org/insecure.mp3"/></entry></feed>)");
        require(atom.size()==2 && atom[0].audio && !atom[1].audio && atom[1].episode && atom[0].title==L"News");
        require(atom[0].url==L"https://example.org/stream/audio.mp3"&&atom[1].url==L"https://example.org/video.mp4");
        puts("M3U, HLS separation, origin downgrade, RSS and Atom enclosure checks passed");
        auto plan=Windows::Data::Json::JsonObject::Parse(LR"({"ProgramId":"p1","ChannelId":"c2","StartDate":"2026-12-30T00:00:00Z","EndDate":"2026-12-30T01:00:00Z","PrePaddingSeconds":180})");
        require(dvr::matches(plan,L"p1",L"c2"));
        require(!dvr::matches(plan,L"p1",L"c3")&&!dvr::matches(plan,L"p2",L"c2"));
        require(!dvr::validId(L"../Timers")&&!dvr::validId(L""));
        plan.Remove(L"EndDate");
        require(!dvr::matches(plan,L"p1",L"c2"));
        puts("DVR program, channel, period and path checks passed");
        require(together::normalize(L"a2c-3P4")==L"A2C3P4");
        require(together::endpoint(L"A2C3P4")==L"wss://eu.relay.openwatch.party/v1/ws");
        together::Room room;
        auto joined=Windows::Data::Json::JsonObject::Parse(LR"({"code":"A2C3P4","you":{"peerId":"guest"},"media":{"title":"Title","durationMs":60000},"room":{"rev":1,"epoch":1,"code":"A2C3P4","participants":[{"host":true,"connected":true,"peerId":"host"},{"host":false,"connected":true,"peerId":"guest"}],"phase":"playing","positionMs":2000,"atMs":5000,"rate":1.25}})");
        require(room.accept(joined,true,L"Title",60001)&&room.matched&&!room.host&&room.count==2);
        require(room.target(3000)==2000&&room.target(6000)==3250&&room.target(100000)==60000);
        auto update=joined.GetNamedObject(L"room");
        require(!room.accept(update,false,L"Title",60001));
        together::put(update,L"rev",2);
        update.SetNamedValue(L"phase",Windows::Data::Json::JsonValue::CreateStringValue(L"paused"));
        require(room.accept(update,false,L"Title",60001)&&room.target(10000)==2000);
        require(room.status(L"ready",60001).GetNamedObject(L"match").GetNamedNumber(L"deltaMs")==1);
        bool reject=false;
        try{together::Room{}.accept(joined,true,L"Other",60000);}catch(hresult_invalid_argument const&){reject=true;}
        require(reject);
        reject=false;
        try{together::describe(L"https://example.org/?token=test",5000,0);}catch(hresult_invalid_argument const&){reject=true;}
        require(reject);
        puts("Watch Together room matching, relay regions, drift, pause, stale revision and privacy checks passed");
        std::ifstream file("fixture.mkv",std::ios::binary);
        std::vector<uint8_t> fixture((std::istreambuf_iterator<char>(file)),{});
        require(!fixture.empty());
        auto d=std::make_shared<Decoder>();
        InMemoryRandomAccessStream input; DataWriter writer;
        writer.WriteBytes(fixture);input.WriteAsync(writer.DetachBuffer()).get();
        {
            auto pane=std::make_shared<Decoder>();
            pane->input.file=input.CloneStream();
            pane->open(false,false,false,true);
            require(!pane->motion&&!pane->profile);
            unsigned frames=0;
            while(auto s=pane->next(false)) {
                require(s.Buffer().Length()==96*64*3/2);
                ++frames;
            }
            require(frames==24&&pane->pictures.snapshot().delivered==24&&pane->pictures.snapshot().generated==0);
            puts("Grid SDR playback counted all source pictures without interpolation");
        }
        d->input.file=input;
        puts("Opening H.264 + AAC via the packaged UWP libraries");
        d->open(true,true);
        require(d->width==96&&d->height==64&&d->motion&&!d->profile&&d->audio.codec);
        auto source=Decoder::create(d);
        require(bool(source));
        int64_t last=-1;
        unsigned count=0,pcm=0;
        while(auto sample=d->next(false)) {
            auto now=sample.Timestamp().count();
            require(now>last&&sample.Buffer().Length()==96*64*3/2);
            last=now;++count;
        }
        while(auto sample=d->next(true))pcm+=sample.Buffer().Length();
        printf("%u output pictures, %u generated, %u PCM bytes\n",count,d->pictures.snapshot().generated,pcm);
        require(count==47&&d->pictures.snapshot().generated==23&&d->pictures.snapshot().delivered==24&&pcm>=48000*4);
        d->seek(5000000);
        auto first=d->next(false);
        require(first&&first.Timestamp().count()>=5000000);
        require(!d->pending);
        require(d->choices.size()==2&&d->captions.size()==1&&source.ExternalTimedMetadataTracks().Size()==1);
        require(d->captions.front().recent.size()==2);
        require(d->captions.front().recent.front().cue.Lines().GetAt(0).Text()==L"First");
        auto midpoint=d->next(false);
        require(midpoint&&d->pending);
        auto realTimestamp=d->pending.Timestamp();
        d->selectAudio(d->choices[1].descriptor);
        require(d->audio.stream==d->choices[1].index);
        auto resumed=d->next(false);
        require(resumed&&resumed.Timestamp()==realTimestamp);
        auto alternate=d->next(true);
        require(alternate&&alternate.Timestamp().count()>=5000000);
        bool audible=false;
        while(alternate) {
            auto bytes=alternate.Buffer();
            for(unsigned j=0;j<bytes.Length();j++)if(bytes.data()[j])audible=true;
            alternate=d->next(true);
        }
        require(audible&&d->captions.front().recent.size()==2);
        d->seek(0);d->selectAudio(d->choices[0].descriptor);
        require(d->audio.stream==d->choices[0].index&&d->next(false));
        auto silent=d->next(true);require(bool(silent));
        auto silence=silent.Buffer();
        for(unsigned j=0;j<silence.Length();j++)require(silence.data()[j]==0);
        require(CaptionTrack::supports(AV_CODEC_ID_ASS)&&CaptionTrack::supports(AV_CODEC_ID_SSA));
        require(CaptionTrack::dialogue(R"(Dialogue: Marked=0,0:00:01.00,0:00:03.50,Default,,0,0,0,,A\hB)")=="A B");
        require(CaptionTrack::dialogue(R"(2,0,Style,,0,0,0,,{\p1}m 0 0 l 100 50)").empty());
        require(CaptionTrack::dialogue("2,0,Style").empty());
        {
            auto &sub=d->captions.front();
            auto original=sub.format;
            sub.format=AV_CODEC_ID_ASS;
            std::string line=R"(2,0,Style,,0,0,0,,{\i1}First,\Nsecond)";
            AVPacket pkt{};
            pkt.data=reinterpret_cast<uint8_t*>(line.data());
            pkt.size=int(line.size());pkt.pts=1;pkt.duration=1;pkt.pos=100000;
            sub.add(&pkt,AVRational{1,1},0,50000000);
            auto lines=sub.recent.back().cue.Lines();
            require(lines.Size()==2&&lines.GetAt(0).Text()==L"First,"&&lines.GetAt(1).Text()==L"second");
            sub.format=original;
        }
        puts("Embedded audio selection, seek, SRT, ASS and SSA dialogue and cue deduplication passed");
        d->input.stopped=true;
        require(Reader::read(&d->input,fixture.data(),1)==AVERROR_EXIT);
        source.Close();
        // Exercise the exact unpacker with aligned rows, padding, SIMD and tail samples.
        AVPixelFormat offered[]={AV_PIX_FMT_YUV420P10LE,AV_PIX_FMT_D3D11,AV_PIX_FMT_NONE};
        require(Hardware::choose(nullptr,offered)==AV_PIX_FMT_D3D11);
        offered[1]=AV_PIX_FMT_NONE;
        require(Hardware::choose(nullptr,offered)==AV_PIX_FMT_YUV420P10LE);
        Hardware test;
        require(test.surface&&test.planar);
        for(auto f:{test.surface,test.planar}) {
            f->width=34;f->height=18;
            f->format=f==test.surface?AV_PIX_FMT_P010LE:AV_PIX_FMT_YUV420P10LE;
            require(av_frame_get_buffer(f,64)==0);
        }
        for(int y=0;y<18;y++)for(int i=0;i<34;i++) {
            plz_row(test.surface,0,y)[i]=uint16_t((i+41*y)<<6);
            if(y<9)plz_row(test.surface,1,y)[i]=uint16_t((1023-i-20*y)<<6);
        }
        Hardware::unpack(test.surface,test.planar);
        for(int y=0;y<18;y++)for(int i=0;i<34;i++) {
            require(plz_row(test.planar,0,y)[i]==i+41*y);
            if(y<9)require(plz_row(test.planar,1+(i%2),y)[i/2]==1023-i-20*y);
        }
        printf("P010 D3D11VA transfer layout passed. FFmpeg HEVC D3D11VA config: %s\n",
               Hardware::supported(avcodec_find_decoder(AV_CODEC_ID_HEVC))?"present":"absent");
        av_frame_unref(test.surface);
        test.surface->width=34;test.surface->height=18;test.surface->format=AV_PIX_FMT_NV12;
        require(av_frame_get_buffer(test.surface,64)==0);
        for(int i=0;i<2;i++)for(int y=0;y<(18>>i);y++)
            memset(test.surface->data[i]+test.surface->linesize[i]*y,90*i+y,34);
        std::vector<uint8_t> nv(34*27);
        Hardware::copyNV12(test.surface,nv.data());
        require(nv[0]==0&&nv[34*18-1]==17&&nv[34*18]==90&&nv.back()==98);
        puts("NV12 D3D11VA neural input with padded strides passed");
        // Base frames retain every code and only shift to P010 packing.
        AVFrame *frame=av_frame_alloc();
        require(frame!=nullptr);
        frame->width=frame->height=32;frame->format=AV_PIX_FMT_YUV420P10LE;
        require(av_frame_get_buffer(frame,32)==0);
        for(int c=0;c<3;c++)for(int y=0;y<(c?16:32);y++)
            for(int i=0;i<(c?16:32);i++)plz_row(frame,c,y)[i]=c?512:300;
        PQTransform color;
        std::vector<uint16_t> p010(32*32*3/2);
        color.write(frame,p010.data(),false);
        require(p010[0]==(300<<6)&&p010.back()==(512<<6));
        // The base path must decode limited-range PQ before SDR conversion.
        std::vector<uint8_t> sdr(32*32*3/2),sdrGpu(sdr.size());
        for(int i=0;i<32;++i)plz_row(frame,0,0)[i]=uint16_t(64+876*i/31);
        color.write(frame,sdr.data(),false,true);
        require(sdr[0]==16&&sdr[31]==235&&sdr.back()==128);
        for(int i=1;i<32;++i)require(sdr[i]>=sdr[i-1]);
        for(int i=0;i<32;++i)plz_row(frame,0,0)[i]=300;
        color.input[0]=color.input[3]=color.input[6]=1;
        color.linear[0]=color.linear[4]=color.linear[8]=1;
        color.write(frame,p010.data(),true);
        require(abs(int(p010[0]>>6)-321)<=2&&p010.back()==(512<<6));
        // Run real bytecode on Microsoft's software D3D11 device, including
        // row padding, a nonuniform source and both enhancement scales.
        Compute warp;warp.init(32,32,D3D_DRIVER_TYPE_WARP);
        Compute sdrWarp;sdrWarp.init(32,32,D3D_DRIVER_TYPE_WARP,true);
        auto maps=std::make_unique<plz_curve[]>(3);
        auto curves=std::make_unique<AVDOVIReshapingCurve[]>(3);
        for(int c=0;c<3;c++) {
            auto &m=maps[c];m.curve=&curves[c];curves[c].num_pivots=2;curves[c].pivots[1]=1023;
            m.plain=1;
            for(int k=0;k<3;k++)m.high[k]=1023;
            for(int i=0;i<1024;i++) {
                m.mapped[i]=float(i)/1024.f;m.mmr[i]=-1;
                m.residual[i]=float(i-512)/4096.f;
            }
        }
        for(int y=0;y<32;y++)for(int x=0;x<32;x++)plz_row(frame,0,y)[x]=200+7*x+9*y;
        // The HDR10 base conversion bypasses both RPU matrices.
        for(int y=0;y<16;++y)for(int x=0;x<16;++x) {
            plz_row(frame,1,y)[x]=uint16_t(400+x*13);
            plz_row(frame,2,y)[x]=uint16_t(410+y*11);
        }
        color.write(frame,sdr.data(),false,true);
        sdrWarp.write(frame,nullptr,nullptr,color,sdrGpu.data());
        for(size_t i=0;i<sdr.size();++i)require(abs(int(sdrGpu[i])-int(sdr[i]))<=1);
        for(int y=0;y<16;++y)for(int x=0;x<16;++x)
            plz_row(frame,1,y)[x]=plz_row(frame,2,y)[x]=512;
        puts("D3D11 WARP HDR10 to SDR conversion matched CPU");
        std::vector<uint16_t> gpu(p010.size());
        for(int side:{0,16,32}) {
            AVFrame *el=nullptr;
            if(side) {
                el=av_frame_alloc();require(el!=nullptr);
                el->width=el->height=side;el->format=AV_PIX_FMT_YUV420P10LE;
                require(av_frame_get_buffer(el,32)==0);
                for(int c=0;c<3;c++)for(int y=0;y<(c?side/2:side);y++)
                    for(int x=0;x<(c?side/2:side);x++)plz_row(el,c,y)[x]=uint16_t(450+x*3+y*2);
            }
            if(!side)for(int c=0;c<3;c++)maps[c].residual[0]=0;
            warp.write(frame,el,maps.get(),color,gpu.data());
            auto ref=av_frame_clone(frame);require(ref&&av_frame_make_writable(ref)>=0);
            if(side){
                std::vector<uint16_t> row(32);
                for(int y=0;y<32;y++) {
                    if(side==16)plz_expand_row(row.data(),el,0,y,frame->chroma_location);
                    for(int x=0;x<32;x++){
                        auto &v=plz_row(ref,0,y)[x];
                        v=plz_sample(maps.get(),v,side==16?row[x]:plz_row(el,0,y)[x],v,512,512);
                    }
                }
            }
            color.write(ref,p010.data(),true);
            for(size_t i=0;i<gpu.size();i++)require(!(gpu[i]&63)&&abs(int(gpu[i]>>6)-int(p010[i]>>6))<=2);
            // Non-neutral light checks the gamut matrix and interleaved Cb/Cr.
            auto warm=color;warm.linear[4]=.75f;warm.linear[8]=.45f;
            warm.write(ref,sdr.data(),true,true);
            sdrWarp.write(frame,el,maps.get(),warm,sdrGpu.data());
            for(size_t i=0;i<sdr.size();++i)require(abs(int(sdrGpu[i])-int(sdr[i]))<=1);
            require(sdr[1024]<128&&sdr[1025]>128);
            av_frame_free(&el);av_frame_free(&ref);
        }
        puts("D3D11 WARP single-layer, half and full FEL P010 and SDR NV12 output matched CPU");
        av_frame_free(&frame);
        puts("Xbox demux, neural playback, audio, seek, cancellation and P010 conversion passed");
        return 0;
    }catch(hresult_error const& err) {
        fprintf(stderr,"Xbox playback test failed: %08x %ls\n",unsigned(err.code().value),err.message().c_str());
        return 1;
    }
}
