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
    assert(zip.localFile("OPS/two.xhtml","../p/1.jpg")=="p/1.jpg");
    assert(zip.localFile("OPS/two.xhtml","../p/%31.jpg#page")=="p/1.jpg");
    assert(zip.localFile("OPS/two.xhtml","../../p/1.jpg").empty());
    assert(zip.localFile("OPS/two.xhtml","https://example.org/p/1.jpg").empty());
    std::map<int,string> images;
    auto mixed=zip.chapterRows("OPS/two.xhtml",R"(<html xmlns:xlink="http://www.w3.org/1999/xlink">
        <head><title>Hide</title></head><body>First<img src="../p/1.jpg" alt="Chart"/>
        <img src="../p/2.png"/>Middle<svg><image xlink:href="../p/10.jpg"/></svg>
        <script><img src="../p/1.jpg"/></script><img src="https://example.org/evil.jpg" alt="Last"/>
        </body></html>)",90,images);
    assert(mixed==vector<string>({"First","Chart","Illustration 2","Middle","Illustration 3","Last"}));
    assert(images.size()==3 && images.at(1)=="p/1.jpg" && images.at(2)=="p/2.png" && images.at(4)=="p/10.jpg");
    auto text=lines(zip.read(chapters.front()),true,90);
    assert(text==vector<string>({"Hello & welcome","Read more"}));
    assert(zip.open(argv[2]) && zip.read("OPS/two.xhtml").empty());
    assert(episodes("<!DOCTYPE rss [<!ENTITY token 'bad'>]><rss/>").empty());
    auto imported=podcastImport("<opml><body><outline text='Group'>"
        "<outline text='Show &amp; host' xmlUrl='https://feed.example/show'/>"
        "<outline xmlUrl='https://feed.example/show'/><outline xmlUrl='https://feed.example/show?pass=1'/>"
        "<outline xmlUrl='https://feed.example/old'/><outline xmlUrl='file:///tmp/secret'/>"
        "</outline></body></opml>",{"https://feed.example/old"});
    assert(imported.valid && imported.feeds.size()==1 && imported.skipped==4 && imported.feeds[0].second=="Show & host");
    auto exported=podcastExport({"https://feed.example/show","https://feed.example/show?secret=x"},
        {{"https://feed.example/show","Quotes \" & <angle>"}});
    assert(exported.find("secret")==string::npos && podcastImport(exported,{}).feeds[0].second=="Quotes \" & <angle>");
    assert(!podcastImport("<rss/>",{}).valid);
    std::string show;
    auto named=episodes("<rss><channel><title>My show</title><item><title>A</title><description>Notes</description>"
        "<duration>47:20</duration><enclosure url='https://rss.example/a.mp3'/></item></channel></rss>",&show);
    assert(show=="My show" && named.size()==1 && named[0].notes=="Notes" && named[0].duration=="47:20");
    auto list=episodes("<rss><channel><item><title>Episode 1</title><enclosure url='https://rss.example/media?x=3&amp;y=4'/></item><item><title>Bad</title><enclosure url='file:///abc'/></item></channel></rss>");
    assert(list.size()==1 && list[0].url=="https://rss.example/media?x=3&y=4");
    assert(episodes("<feed><entry><title>Name</title><link rel='enclosure' href='https://example.org/show.mp3'/></entry></feed>").size()==1);
    for(auto s:{"https://", "http:///evil","https://user:pass@host/a","ftp://host/movie","https://bad\nfoo"})assert(!web(s));
    assert(encode("one & two")=="one%20%26%20two");
    assert(natural("disc2","disc10") && !natural("ep02","ep2"));
}
