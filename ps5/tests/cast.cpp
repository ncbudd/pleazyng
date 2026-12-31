/* SPDX-License-Identifier: GPL-3.0-or-later */
#define PLZ_CAST_LOOPBACK_TEST
#include "../native/cast.hpp"
#include "../native/cast_discovery.hpp"
#include "../native/cast_text.hpp"
#include <cassert>
#include <thread>

int main(int argc,char **argv){
    using namespace plz;
    using namespace std::chrono;
    assert(argc==2 || argc==3);
    bool video=argc==3,hls=video && std::string(argv[2])=="hls";
    struct TextSource {
        int cues(){return 1;}
        double scale(){return 2.;}
        int subtitle(){return 500;}
        plztv::DialogueCue cue(int){return {2,4,"<test> & text"};}
    } track;
    auto captions=plztv::castText(track);
    assert(captions=="WEBVTT\n\n00:00:01.250 --> 00:00:02.250\n&lt;test&gt; &amp; text\n\n");
    const std::string prefix="https://media.example/Videos/1/";
    CastSender::Adaptive stream{prefix+"master.m3u8",prefix,
        [&](const std::string& url,CastRelay::Reply done){
            if(url==prefix+"master.m3u8")done("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\nmain.m3u8?Token=private\n");
            else if(url==prefix+"main.m3u8?Token=private")done("#EXTM3U\n#EXTINF:4,\nhls/0.ts?key=secret\n#EXT-X-ENDLIST\n");
            else if(url==prefix+"hls/0.ts?key=secret")done("synthetic-segment");
            else return false;
            return true;
        }};
    {
        CastHls test;
        assert(test.open("127.0.0.1","127.0.0.1",stream.root,stream.scope,stream.fetch));
        for(auto value:{"../1.ts","//other/1.ts","https://other/path.ts","/Videos/2/b.ts","%2e%2e/1.ts",
                        "#EXT-X-KEY:METHOD=AES-128,URI=abc","file.bin","foo.ts\rBad"})
            assert(test.rewrite(0,std::string("#EXTM3U\n")+value+"\n").empty());
    }
    CastMessage frame{"a","b","media",R"({"type":"PLAY"})"},parsed;
    auto bytes=frame.packet().substr(4);
    assert(parsed.decode(bytes) && parsed.data==frame.data && parsed.channel=="media");
    assert(!parsed.decode(bytes.substr(1)) && !parsed.decode(bytes+bytes));
    const char response[]="\0\0\x84\0\0\0\0\x02\0\0\0\0"
        "\x0b_googlecast\x04_tcp\x05local\0\0\x0c\0\x01\0\0\0\x78\0\x07\x04Room\xc0\x0c"
        "\xc0\x2e\0\x10\0\x01\0\0\0\x78\0\x08\x07" "fn=Hall";
    CastDiscovery::Device endpoint;
    auto packet=std::string(response,sizeof(response)-1);
    assert(CastDiscovery::parse(packet,endpoint) && endpoint.name=="Hall" && endpoint.port==8009);
    assert(!CastDiscovery::parse(packet.substr(0,packet.size()-1),endpoint));
    CastSender sender;
    assert(!sender.start("8.8.8.8"));
    assert(sender.start("127.0.0.1",uint16_t(std::atoi(argv[1]))));
    auto deadline=steady_clock::now()+seconds(18);
    int step=0;
    while(steady_clock::now()<deadline){
        sender.pump();
        assert(sender.phase!=CastSender::Failed);
        if(sender.phase==CastSender::Confirm){
            assert(!sender.approve("wrong") && sender.fingerprint.size()==64);
            assert(sender.approve(sender.fingerprint));
        }else if(sender.phase==CastSender::Ready){
            assert(sender.load(video?"Episode 1":"Song \"one\"",video?"video/mp4":"audio/mpeg",1100000,video?314.5:1.25,
                [](int64_t begin,int64_t end,CastRelay::Reply reply){
                    assert(begin>=0 && end<1100000 && end-begin<524288);
                    std::string output;
                    for(auto i=begin;i<=end;i++)output+=char(i%251);
                    reply(output);return true;
                },!hls,video?captions:"",hls?&stream:nullptr));
        }else if(sender.phase==CastSender::Playing){
            if(hls && !step){
                assert(sender.paused && sender.textTrack(false) && sender.control("SEEK",7.25));step=2;
            }else if(!step){assert(!sender.paused && sender.control("PAUSE"));step++;}
            else if(step==1 && sender.paused){assert(sender.control("SEEK",7.25));step++;}
            else if(step==2 && !sender.awaiting && sender.position==7.25){assert(sender.control("PLAY"));step++;}
            else if(step==3 && !sender.paused){assert(sender.control("STOP"));step++;}
        }else if(sender.phase==CastSender::Idle){
            assert(step==4 && sender.relay.url.empty() && sender.captions.url.empty() && sender.hls.files.empty());return 0;
        }
        std::this_thread::sleep_for(milliseconds(2));
    }
    return 1;
}
