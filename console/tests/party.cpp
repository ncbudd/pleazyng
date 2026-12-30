// SPDX-License-Identifier: GPL-3.0-or-later
#include "party_port.h"
#include <curl/curl.h>
#include <cassert>
#include <chrono>
#include <cstring>
#include <thread>

int main(int argc,char **argv) {
    assert(argc==2&&curl_global_init(CURL_GLOBAL_DEFAULT)==CURLE_OK);
    bool host=!strcmp(argv[1],"create"),wrong=!strcmp(argv[1],"mismatch"),cert=!strcmp(argv[1],"cert");
    assert(!plz_party_begin("Name","na","https://host/?secret",60000));
    assert(!plz_party_begin("Name","bad","Episode",60000));
    assert(plz_party_begin("Name",host?"na":"23A-456","Episode",60000));
    PlzPartyFrame f{};
    f.duration=60000;f.speed=1000;f.paused=1;
    bool ok=false,seek=false,play=false;
    using namespace std::chrono;
    auto end=steady_clock::now()+seconds(10);
    while(steady_clock::now()<end) {
        int active=plz_party_tick(&f);
        if(!active) {
            ok=(wrong&&strstr(f.note,"edition"))||(cert&&strstr(f.note,"relay"));
            break;
        }
        if(f.seek>=0){f.position=f.seek;if(f.seek>=2000)seek=true;}
        if(!f.paused&&seek)play=true;
        if(play&&f.paused&&f.position==9400&&strstr(f.note,"23A456")){ok=true;break;}
        std::this_thread::sleep_for(milliseconds(10));
    }
    plz_party_end();
    curl_global_cleanup();
    return ok?0:1;
}
