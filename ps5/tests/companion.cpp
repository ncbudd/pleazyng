// SPDX-License-Identifier: GPL-3.0-or-later
#define PLZ_COMPANION_LOOPBACK_TEST
#include "../native/companion_host.hpp"
#include <cassert>
#include <iostream>
#include <thread>

int main(int argc,char** argv){
    using P=plz::CompanionProtocol;
    using H=plz::CompanionHost;
    assert(argc==2);
    P::Identity media{P::Backend::MediaBrowser,"ServerA","UserB",{}};
    P::Identity home{P::Backend::PlexHome,"12","Owner",{"Owner","UserB"}};
    P::Identity direct{P::Backend::DirectPlex,"Office","",{}};
    auto identity=std::string(argv[1])=="home"?home:std::string(argv[1])=="direct"?direct:media;
    auto id=P::randomId(),code=P::randomId();
    assert(id!=code);
    P p;
    assert(!p.configure(identity,"invalid",id));
    assert(p.configure(identity,code,id));
    H host;
    assert(!host.start("0.0.0.0",identity,code,id));
    assert(host.start("127.0.0.1",identity,code,id,"UserB"));
    std::cout<<host.address()<<' '<<code<<' '<<id<<"\n"<<p.beacon("192.168.1.2",5151,1800000000)<<std::endl;
    auto deadline=std::chrono::steady_clock::now()+std::chrono::seconds(15);
    int received=0;
    while(std::chrono::steady_clock::now()<deadline){
        auto event=host.pump();
        if(event.action!=H::None){
            assert(host.connected());
            const H::Action expected[]={H::Up,H::Select,H::Play,H::Pause};
            assert(received<4 && expected[received]==event.action);
            if(++received==4){
                host.stop();
                assert(!host.connected() && !host.enabled());
                return 0;
            }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
    return 1;
}
