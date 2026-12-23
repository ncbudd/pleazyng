// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the session callbacks with the same libraries as the PS5 target.
#include "../direct.cpp"
#include <cassert>
#include <sys/socket.h>
#include <fstream>

int main(){
    int udp=socket(AF_INET,SOCK_DGRAM,0);
    assert(udp>=0 && ps5_socket_close(udp)==0);
    assert(fcntl(udp,F_GETFD)<0 && errno==EBADF);
    using Pc=plz::PcStream;
    Pc session;
    Pc::Session client(session,".",2,true);
    Pc::State state;
    IHS_HostInfo info{};
    std::strcpy(info.hostname,"Office");info.clientId=14;
    client.discovered(&info);client.discovered(&info);
    assert(session.changed(0,state) && state.phase==Pc::Choose && state.choices.size()==1);
    assert(state.choices[0].second.find("Office")==0);
    char pin[5]{};
    assert(Pc::Session::newPin(pin) && std::strlen(pin)==4 && std::strspn(pin,"0123456789")==4);
    std::ifstream file("direct.h264",std::ios::binary);
    std::vector<uint8_t> encoded(std::istreambuf_iterator<char>(file),{});
    assert(!encoded.empty() && client.decode(encoded.data(),encoded.size()));
    int w=0,h=0;
    std::vector<uint32_t> pixels;
    assert(session.picture(pixels,w,h) && w==1280 && h==720 && (pixels.at(1000)&255)>235);
    assert(!session.picture(pixels,w,h));
    assert(session.changed(state.revision,state) && state.phase==Pc::Playing);
    assert(client.beginAudio());
    int error=0;
    auto *opus=opus_encoder_create(48000,2,OPUS_APPLICATION_AUDIO,&error);
    assert(opus && error==0);
    int16_t pcm[1920]{};
    for(int i=0;i<960;i++)pcm[2*i]=pcm[2*i+1]=i%100<50?8000:-8000;
    unsigned char packet[4000];
    int bytes=opus_encode(opus,pcm,960,packet,sizeof(packet));assert(bytes>0);
    opus_encoder_destroy(opus);
    plz::previewAudio.select(2);client.audio(packet,bytes);
    int16_t decoded[1920]{};
    assert(plz::previewAudio.take(decoded,1920));
    assert(std::any_of(decoded,decoded+1920,[](int v){return v>1000;}));
    plz::previewAudio.select(-1);
    assert(!session.start(".","https://invalid/",123,0,false));
    assert(session.start(".","127.0.0.1",1,0,false));
    assert(!session.start(".","127.0.0.1",1,0,false));
    for(int i=0;i<1200 && session.closing();i++)std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(!session.closing() && session.changed(state.revision,state) && state.phase==Pc::Finished);
    std::puts("Direct PC host selection, AVC decode, Opus stereo, exclusive ownership and connection cleanup passed");
}
