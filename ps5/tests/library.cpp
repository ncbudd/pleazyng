// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/library.hpp"
#include <cassert>
int main(int argc,char** argv){
    using namespace plz;
    assert(argc==3);
    Archive zip;
    assert(zip.open(argv[1]));
    assert(zip.read("../key").empty() && zip.read("OPS/two.xhtml",3).empty());
    assert(zip.comic()==vector<string>({"p/1.jpg","p/2.png","p/10.jpg"}));
    auto chapters=zip.spine();
    assert(chapters==vector<string>({"OPS/two.xhtml","OPS/one.xhtml"}));
    auto text=lines(zip.read(chapters.front()),true,90);
    assert(text==vector<string>({"Hello & welcome","Read more"}));
    assert(zip.open(argv[2]) && zip.read("OPS/two.xhtml").empty());
    assert(episodes("<!DOCTYPE rss [<!ENTITY token 'bad'>]><rss/>").empty());
    auto list=episodes("<rss><channel><item><title>Episode 1</title><enclosure url='https://rss.example/media?x=3&amp;y=4'/></item><item><title>Bad</title><enclosure url='file:///abc'/></item></channel></rss>");
    assert(list.size()==1 && list[0].url=="https://rss.example/media?x=3&y=4");
    assert(episodes("<feed><entry><title>Name</title><link rel='enclosure' href='https://example.org/show.mp3'/></entry></feed>").size()==1);
    for(auto s:{"https://", "http:///evil","https://user:pass@host/a","ftp://host/movie","https://bad\nfoo"})assert(!web(s));
    assert(encode("one & two")=="one%20%26%20two");
    assert(natural("disc2","disc10") && !natural("ep02","ep2"));
}
