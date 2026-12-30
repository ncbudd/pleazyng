// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/recording.hpp"
#include <cassert>
#include <iostream>
static SSL_CTX *ctx;
extern "C" SSL_CTX *evo_net_get_ssl_ctx(){return ctx;}
extern "C" int evo_net_connect_list(const addrinfo *list,int){
    int fd=socket(list->ai_family,list->ai_socktype,list->ai_protocol);
    if(fd>=0 && !connect(fd,list->ai_addr,list->ai_addrlen))return fd;
    if(fd>=0)close(fd);
    return -1;
}
int main(int argc,char **argv){
    assert(argc==4);
    ctx=SSL_CTX_new(TLS_client_method());
    assert(ctx && SSL_CTX_load_verify_locations(ctx,"cert.pem",nullptr)==1);
    plz::LiveRecording recording;
    assert(!recording.begin("a","/test\r\nAuth: value","bad",60));
    assert(recording.begin(argv[1],argv[2],argv[3],60));
    for(int i=0;i<500&&recording.active();i++)std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(!recording.active());
    recording.shutdown();
    std::cout<<recording.status()<<'\n';
    SSL_CTX_free(ctx);
}
