// SPDX-License-Identifier: GPL-3.0-or-later
// The fixture is one second of a white box on black, 96x64 SDR BT.709,
// 24 fps H.264 with two keyframes and a silent stereo AAC track.
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Web.Http.h>
#include <winrt/Windows.Web.Http.Headers.h>
#include <winrt/Windows.Media.Core.h>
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
        puts("M3U, HLS separation, origin downgrade and RSS enclosure checks passed");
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
        d->input.file=input;
        puts("Opening H.264 + AAC via the packaged UWP libraries");
        d->open(true,true);
        require(d->width==96&&d->height==64&&d->motion&&!d->fel&&d->audio.codec);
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
        printf("%u output pictures, %u generated, %u PCM bytes\n",count,d->generated.load(),pcm);
        require(count==47&&d->generated==23&&pcm>=48000*4);
        d->seek(5000000);
        auto first=d->next(false);
        require(first&&first.Timestamp().count()>=5000000);
        require(!d->pending);
        d->input.stopped=true;
        require(Reader::read(&d->input,fixture.data(),1)==AVERROR_EXIT);
        source.Close();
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
        color.input[0]=color.input[3]=color.input[6]=1;
        color.linear[0]=color.linear[4]=color.linear[8]=1;
        color.write(frame,p010.data(),true);
        require(abs(int(p010[0]>>6)-321)<=2&&p010.back()==(512<<6));
        av_frame_free(&frame);
        puts("Xbox demux, neural playback, audio, seek, cancellation and P010 conversion passed");
        return 0;
    }catch(hresult_error const& err) {
        fprintf(stderr,"Xbox playback test failed: %08x %ls\n",unsigned(err.code().value),err.message().c_str());
        return 1;
    }
}
